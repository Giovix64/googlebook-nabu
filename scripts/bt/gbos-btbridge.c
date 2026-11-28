// gbos-btbridge: espone un controller Bluetooth del kernel (hciN, canale HCI "user") come porta
// seriale H4 su un pty, per l'HAL Bluetooth di Cuttlefish (android.hardware.bluetooth-service.cuttlefish
// --serial <path>). Il kernel (btqca/hci_uart) accende il chip e carica il firmware; da lì in poi
// Android parla HCI direttamente con il controller.
//
// Uso: gbos-btbridge <indice hci> <percorso del symlink al pty>   es.: gbos-btbridge 0 /dev/gbos_bt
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
#include <termios.h>
#include <unistd.h>

#ifndef AF_BLUETOOTH
#define AF_BLUETOOTH 31
#endif
#define BTPROTO_HCI 1
#define HCI_CHANNEL_USER 1
#define HCIDEVDOWN _IOW('H', 202, int)

struct sockaddr_hci { sa_family_t hci_family; unsigned short hci_dev, hci_channel; };

static int open_user_channel(int dev) {
    for (;;) {
        int ctl = socket(AF_BLUETOOTH, SOCK_RAW | SOCK_CLOEXEC, BTPROTO_HCI);
        if (ctl >= 0) {
            ioctl(ctl, HCIDEVDOWN, dev);   // il canale user richiede il dispositivo spento
            close(ctl);
        }
        int s = socket(AF_BLUETOOTH, SOCK_RAW | SOCK_CLOEXEC, BTPROTO_HCI);
        if (s >= 0) {
            struct sockaddr_hci a = { AF_BLUETOOTH, (unsigned short)dev, HCI_CHANNEL_USER };
            if (bind(s, (struct sockaddr *)&a, sizeof(a)) == 0) return s;
            fprintf(stderr, "bind hci%d: %s, riprovo\n", dev, strerror(errno));
            close(s);
        }
        sleep(2);
    }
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
    if (argc != 3) { fprintf(stderr, "uso: %s <hci> <symlink>\n", argv[0]); return 2; }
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
            if (r > 0) write(m, pkt, r);
        }
        if (p[1].revents & POLLIN) {                      // Android -> controller, un pacchetto per write
            ssize_t r = read(m, in + n, sizeof(in) - n);
            if (r <= 0) continue;
            n += r;
            for (;;) {
                size_t l = h4_len(in, n);
                if (l == (size_t)-1) { fprintf(stderr, "tipo H4 sconosciuto %02x, scarto\n", in[0]); n = 0; break; }
                if (l == 0 || l > n) break;
                if (write(s, in, l) < 0) fprintf(stderr, "write hci: %s\n", strerror(errno));
                memmove(in, in + l, n - l);
                n -= l;
            }
        }
    }
}
