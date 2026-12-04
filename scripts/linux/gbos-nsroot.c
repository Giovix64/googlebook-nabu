/*
 * gbos-nsroot: radice di Debian in un namespace di mount proprio (pivot_root), al posto di chroot.
 *
 * Il kernel non permette i namespace utente (Bubblewrap, quindi Flatpak) ai processi "in chroot" (la loro radice
 * non è quella del loro namespace di mount). Qui si crea un namespace di mount, la cartella di Debian diventa la sua
 * radice con pivot_root e il processo resta in attesa: gbos-linux entra con "nsenter -t <pid> -m" e si trova nella
 * radice di Debian senza chroot. I montaggi fatti dopo fuori (es. /data/media) arrivano anche qui (rslave).
 *
 * Uso: gbos-nsroot <cartella radice>     (stampa il pid e resta attivo finché non viene terminato)
 * Compilato statico: aarch64-linux-gnu-gcc -static -O2 (come gbos-audio-relay).
 */
#define _GNU_SOURCE
#include <errno.h>
#include <sched.h>
#include <signal.h>
#include <stdio.h>
#include <string.h>
#include <sys/mount.h>
#include <sys/stat.h>
#include <sys/syscall.h>
#include <unistd.h>

static int die(const char *what) {
    fprintf(stderr, "gbos-nsroot: %s: %s\n", what, strerror(errno));
    return 1;
}

int main(int argc, char **argv) {
    if (argc != 2 || argv[1][0] != '/') { fprintf(stderr, "uso: gbos-nsroot <cartella radice>\n"); return 2; }
    const char *root = argv[1];
    if (unshare(CLONE_NEWNS)) return die("unshare");
    /* i montaggi successivi del sistema arrivano qui, i nostri non escono */
    if (mount(NULL, "/", NULL, MS_REC | MS_SLAVE, NULL)) return die("rslave");
    /* pivot_root vuole un punto di montaggio come nuova radice */
    if (mount(root, root, NULL, MS_BIND | MS_REC, NULL)) return die("bind");
    if (chdir(root)) return die("chdir");
    mkdir(".gbos-old", 0700);
    if (syscall(SYS_pivot_root, ".", ".gbos-old")) return die("pivot_root");
    if (chdir("/")) return die("chdir /");
    if (umount2("/.gbos-old", MNT_DETACH)) return die("umount old");
    rmdir("/.gbos-old");
    printf("%d\n", (int)getpid());
    fflush(stdout);
    /* tiene vivo il namespace; SIGTERM lo chiude */
    signal(SIGTERM, SIG_DFL);
    for (;;) pause();
}
