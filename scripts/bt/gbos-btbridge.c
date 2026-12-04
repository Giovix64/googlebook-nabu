// gbos-btbridge: espone un controller Bluetooth del kernel (hciN, canale HCI "user") come porta
// seriale H4 su un pty, per l'HAL Bluetooth di Cuttlefish (android.hardware.bluetooth-service.cuttlefish
// --serial <path>). Il kernel (btqca/hci_uart) accende il chip e carica il firmware; da lì in poi
// Android parla HCI direttamente con il controller.
//
// Uso: gbos-btbridge <indice hci> <percorso del symlink al pty> [modulo hci_uart da caricare]
//      es.: gbos-btbridge 0 /dev/gbos_bt /system/lib/modules/hci_uart.ko
//
// Il core Bluetooth del WCN3991 non si riaccende dopo uno spegnimento (resta bloccato fino al riavvio:
// "Reading QCA version information failed"). Quindi il chip va acceso UNA volta sola:
//  - hci_uart non viene caricato all'avvio del kernel ma da qui, quando il pty è già pronto;
//  - il canale "user" si apre appena finita l'inizializzazione, mentre il kernel lo tiene acceso in
//    attesa di spegnerlo (HCI_AUTO_OFF, 2 s): in quel caso il kernel NON lo spegne e riaccende;
//  - il socket non si chiude mai: spegnere/accendere il Bluetooth in Android non tocca il chip.
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/syscall.h>
#include <termios.h>
#include <unistd.h>

#ifndef AF_BLUETOOTH
#define AF_BLUETOOTH 31
#endif
#define BTPROTO_HCI 1
#define HCI_CHANNEL_USER 1
#define HCIDEVDOWN _IOW('H', 202, int)

struct sockaddr_hci { sa_family_t hci_family; unsigned short hci_dev, hci_channel; };

static int try_bind(int dev) {
    int s = socket(AF_BLUETOOTH, SOCK_RAW | SOCK_CLOEXEC, BTPROTO_HCI);
    if (s < 0) return -1;
    struct sockaddr_hci a = { AF_BLUETOOTH, (unsigned short)dev, HCI_CHANNEL_USER };
    if (bind(s, (struct sockaddr *)&a, sizeof(a)) == 0) return s;
    int e = errno; close(s); errno = e;
    return -1;
}

static int open_user_channel(int dev) {
    // 1. aggancio "al volo": EBUSY/ENODEV finché il chip si inizializza, poi riesce senza riaccenderlo
    for (int i = 0; i < 1500; i++) {                     // fino a 30 s
        int s = try_bind(dev);
        if (s >= 0) return s;
        usleep(20000);
    }
    // 2. ripiego (vecchio comportamento): spegne e riapre, il chip potrebbe non rispondere
    fprintf(stderr, "aggancio al volo non riuscito (%s): spengo e riapro hci%d\n", strerror(errno), dev);
    for (;;) {
        int ctl = socket(AF_BLUETOOTH, SOCK_RAW | SOCK_CLOEXEC, BTPROTO_HCI);
        if (ctl >= 0) { ioctl(ctl, HCIDEVDOWN, dev); close(ctl); }
        int s = try_bind(dev);
        if (s >= 0) return s;
        fprintf(stderr, "bind hci%d: %s, riprovo\n", dev, strerror(errno));
        sleep(2);
    }
}

// Il WCN3991 non riesce a risvegliare il tablet dalla sospensione (niente wakeup sulla UART): a schermo spento
// il sistema dorme, i pacchetti si perdono e cuffie/penna si scollegano. Finché c'è almeno un collegamento
// Bluetooth il ponte tiene un wakelock, come fa in pratica un telefono con l'audio Bluetooth.
static int links;
static void wake(int on) {
    int fd = open(on ? "/sys/power/wake_lock" : "/sys/power/wake_unlock", O_WRONLY | O_CLOEXEC);
    if (fd >= 0) { write(fd, "gbos_bt_link", 12); close(fd); }
}
// eventi HCI dal controller: conta i collegamenti aperti e chiusi
static void track_event(const uint8_t *p, size_t n) {
    if (n < 4 || p[0] != 4) return;
    uint8_t ev = p[1];
    int before = links;
    if (ev == 0x03 && n >= 4 && p[3] == 0) links++;                       // Connection Complete, ok
    else if (ev == 0x05 && n >= 4 && p[3] == 0) links--;                  // Disconnection Complete
    else if (ev == 0x3e && n >= 5 && (p[3] == 0x01 || p[3] == 0x0a) && p[4] == 0) links++;   // LE (Enhanced) Connection Complete
    if (links < 0) links = 0;
    if (before == 0 && links > 0) wake(1);
    if (before > 0 && links == 0) wake(0);
}

static void load_module(const char *path) {
    int fd = open(path, O_RDONLY | O_CLOEXEC);
    if (fd < 0) { fprintf(stderr, "%s: %s\n", path, strerror(errno)); return; }
    if (syscall(SYS_finit_module, fd, "", 0) != 0 && errno != EEXIST)
        fprintf(stderr, "caricamento di %s: %s\n", path, strerror(errno));
    close(fd);
}

// lunghezza totale di un pacchetto H4 (tipo incluso) se il buffer ne contiene l'intestazione, altrimenti 0
static size_t h4_len(const uint8_t *b, size_t n) {
    if (n < 1) return 0;
    switch (b[0]) {
    case 1: return n >= 4 ? 4 + b[3] : 0;                                   // comando
    case 2: return n >= 5 ? 5 + (b[3] | b[4] << 8) : 0;                     // ACL
    case 3: return n >= 4 ? 4 + b[3] : 0;                                   // SCO
    case 4: return n >= 3 ? 3 + b[2] : 0;                                   // evento
    case 5: return n >= 5 ? 5 + ((b[3] | b[4] << 8) & 0x3fff) : 0;          // ISO
    default: return (size_t)-1;
    }
}

int main(int argc, char **argv) {
    if (argc != 3 && argc != 4) { fprintf(stderr, "uso: %s <hci> <symlink> [hci_uart.ko]\n", argv[0]); return 2; }
    int dev = atoi(argv[1]);
    const char *link = argv[2];

    int m = posix_openpt(O_RDWR | O_NOCTTY | O_CLOEXEC);
    if (m < 0 || grantpt(m) || unlockpt(m)) { perror("pty"); return 1; }
    const char *sname = ptsname(m);
    int sl = open(sname, O_RDWR | O_NOCTTY | O_CLOEXEC);   // tenuto aperto: niente EIO se l'HAL chiude
    struct termios t;
    tcgetattr(sl, &t); cfmakeraw(&t); tcsetattr(sl, TCSANOW, &t);
    chown(sname, 1002, 1002);                               // AID_BLUETOOTH
    chmod(sname, 0660);
    unlink(link);
    if (symlink(sname, link)) { perror("symlink"); return 1; }
    fprintf(stderr, "%s -> %s\n", link, sname);

    if (argc == 4) load_module(argv[3]);               // il chip si accende adesso, una volta sola
    int s = open_user_channel(dev);
    fprintf(stderr, "hci%d aperto in user channel\n", dev);

    static uint8_t in[65536 + 8], pkt[65536 + 8];
    size_t n = 0;
    struct pollfd p[2] = { { s, POLLIN, 0 }, { m, POLLIN, 0 } };
    for (;;) {
        if (poll(p, 2, -1) < 0) { if (errno == EINTR) continue; perror("poll"); return 1; }
        if (p[0].revents & (POLLERR | POLLHUP)) { fprintf(stderr, "socket HCI chiuso\n"); return 1; }
        if (p[0].revents & POLLIN) {                      // controller -> Android
            ssize_t r = read(s, pkt, sizeof(pkt));
            if (r > 0) { track_event(pkt, (size_t)r); write(m, pkt, r); }
        }
        if (p[1].revents & POLLIN) {                      // Android -> controller, un pacchetto per write
            ssize_t r = read(m, in + n, sizeof(in) - n);
            if (r <= 0) continue;
            n += r;
            for (;;) {
                size_t l = h4_len(in, n);
                if (l == (size_t)-1) { fprintf(stderr, "tipo H4 sconosciuto %02x, scarto\n", in[0]); n = 0; break; }
                if (l == 0 || l > n) break;
                if (l >= 4 && in[0] == 1 && in[1] == 0x03 && in[2] == 0x0c && links) { links = 0; wake(0); }   // HCI_Reset
                if (write(s, in, l) < 0) fprintf(stderr, "write hci: %s\n", strerror(errno));
                memmove(in, in + l, n - l);
                n -= l;
            }
        }
    }
}
