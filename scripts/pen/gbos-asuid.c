// gbos-asuid: esegue un comando con uid/gid dati (da root). Uso: gbos-asuid <uid> <cmd> [arg...]
// Serve per pubblicare notifiche come "shell" dell'utente del desktop (uid 10*100000+2000).
#include <grp.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>
int main(int argc, char **argv) {
    if (argc < 3) { fprintf(stderr, "uso: %s <uid> <cmd> [arg...]\n", argv[0]); return 2; }
    uid_t u = (uid_t)atoi(argv[1]);
    if (setgroups(0, NULL) || setgid(u) || setuid(u)) { perror("setuid"); return 1; }
    execv(argv[2], argv + 2);
    perror("execv");
    return 1;
}
