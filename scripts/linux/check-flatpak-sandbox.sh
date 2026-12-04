#!/bin/sh
# Non installa pacchetti, non usa rete e non modifica il sistema.
set -eu

if [ "$(id -u)" -eq 0 ]; then
    printf '%s\n' 'Eseguire come utente normale (droid sul tablet), senza sudo.' >&2
    exit 1
fi
printf 'Kernel: %s | UID: %s\n' "$(uname -r)" "$(id -u)"
if ! unshare --user --map-root-user -- true; then
    printf '%s\n' 'BLOCCATO: il kernel o l’attuale ambiente Debian non consente namespace utente.' >&2
    exit 1
fi
if ! BR=$(command -v bwrap) || [ -u "$BR" ]; then
    printf '%s\n' 'Serve Bubblewrap installato senza setuid.' >&2
    exit 1
fi

# Espone soltanto strumenti di sistema in lettura. Niente sessione, dati o rete host.
"$BR" --unshare-all --unshare-user --disable-userns --as-pid-1 --die-with-parent --new-session \
    --ro-bind /usr /usr --ro-bind-try /lib /lib --ro-bind-try /lib64 /lib64 \
    --proc /proc --dev /dev --tmpfs /tmp --clearenv -- /usr/bin/sh -eu -c '
        test "$$" = 1
        for p in /data /home /mnt /run /storage; do test ! -e "$p"; done
        printf "%s\n" "OK: processo isolato, senza dati o socket del sistema ospite."
    '
