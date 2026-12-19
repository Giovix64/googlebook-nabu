#!/vendor/bin/sh
# gbos-linux: Debian (arm64) in un contenitore sul kernel di Android, per il Terminale Linux del Device helper.
#
# Il Terminale Linux di Googlebook usa una macchina virtuale (AVF): sul Pad 5 il bootloader avvia il kernel in EL1,
# niente KVM, quindi niente VM. Qui Debian gira in chroot sullo stesso kernel: velocità nativa, GPU vera (/dev/dri,
# Mesa freedreno), file condivisi con Android. Isolamento minore di una VM: i programmi girano come utente "droid"
# (UID 5900, intervallo riservato ai produttori), "sudo" dentro Debian = root del tablet.
#
#   gbos-linux.sh install <debian.tar.gz>   installa (o reinstalla) Debian in /data/gbos-linux/debian
#   gbos-linux.sh start                     monta e avvia il terminale (ttyd su 127.0.0.1:7681 con token)
#   gbos-linux.sh stop                      ferma i processi e smonta
#   gbos-linux.sh remove                    ferma e cancella Debian (e i file dell'utente Linux)
#   gbos-linux.sh run <comando…>            esegue un comando come root dentro Debian (contenitore avviato)
#   gbos-linux.sh status                    stato: assente / installato / avviato
#   GBOS_LINUX_R=<cartella> gbos-linux.sh build-offline <base.tar.gz> <uscita.tar.gz>
#                                           archivio completo per l'installazione senza rete (pacchetti già dentro)
#
# Stato per l'app (files/ota/ del Device helper, utente 10): linux_status (none, installing, ready, running, error:…)
# e linux_token (credenziali del terminale, lette solo dall'app).
set -u
# gbos-ota (servizio di init) ha PATH=/vendor/bin:/vendor/xbin: senza /system/bin mancavano am (launcher mai avvisato)
# e dumpsys (DNS del Wi-Fi mai letti -> apt fermo sulle reti che bloccano i DNS pubblici)
export PATH=/system/bin:/system/xbin:/vendor/bin:/vendor/xbin
umask 022   # file leggibili dall'utente droid (la shell di init usa 077)
R=${GBOS_LINUX_R:-/data/gbos-linux}   # altra cartella solo per build-offline
ROOT=$R/debian
LOG=$R/gbos-linux.log
U=droid
UID_=5900
PORT=7681
# cartella del Device helper dell'utente Android che lo usa (10 sul desktop, 0 altrimenti)
APPDIR=${GBOS_APPDIR:-$(ls -d /data/media/*/Android/data/com.gbos.devicehelper/files/ota 2>/dev/null | head -1)}   # utente che ha chiesto (gbos-ota), se no il primo
AUSER=${APPDIR#/data/media/}; AUSER=${AUSER%%/*}; [ -n "$APPDIR" ] || AUSER=10

mkdir -p $R
chmod 711 $R

log() { echo "$(date '+%F %T') $*" >> $LOG; }
# registro per l'utente (Settings for tablet > Linux, Terminale): files/ota/linux_log di ogni utente Android, righe
# brevi in inglese; azzerato all'inizio di installazione, reinstallazione e rimozione
ulog() {
  for a in /data/media/*/Android/data/com.gbos.devicehelper/files/ota; do
    [ -d "$a" ] && echo "$(date '+%T') $*" >> "$a/linux_log"
  done; log "$*"; return 0
}
# una sola installazione/reinstallazione/rimozione alla volta: due tocchi su "Sì, reinstalla" avviavano due processi
# che cancellavano ed estraevano in parallelo. Il lock contiene il PID (exec di reinstall -> install mantiene il PID)
oplock() {
  if ! mkdir $R/.op-lock 2>/dev/null; then
    p=$(cat $R/.op-lock/pid 2>/dev/null)
    if [ "$p" != "$$" ] && [ -n "$p" ] && kill -0 "$p" 2>/dev/null; then log "$1 ignorato: operazione già in corso ($p)"; exit 0; fi
    mkdir -p $R/.op-lock
  fi
  echo $$ > $R/.op-lock/pid
  trap 'rm -rf $R/.op-lock' EXIT
}
ulog_reset() {
  for a in /data/media/*/Android/data/com.gbos.devicehelper/files/ota; do
    [ -d "$a" ] && : > "$a/linux_log" && chown "$(stat -c %u:%g "$a")" "$a/linux_log" 2>/dev/null
  done; return 0
}
appstate() {   # stato per il Device helper di OGNI utente Android (Linux è unico per il tablet: niente stati vecchi altrove)
  for a in /data/media/*/Android/data/com.gbos.devicehelper/files/ota; do
    [ -d "$a" ] && echo "$1" > "$a/linux_status.tmp" && mv "$a/linux_status.tmp" "$a/linux_status"
  done; return 0
}
mounted() { grep -q " $1 " /proc/mounts; }

do_mounts() {
  # /data è montata nosuid,nodev: la radice di Debian rimontata su sé stessa con suid (sudo, ping, su)
  if ! mounted $ROOT; then mount -o bind $ROOT $ROOT && mount -o remount,bind,suid $ROOT; fi
  mounted $ROOT/proc || mount -t proc proc $ROOT/proc
  mounted $ROOT/sys || { mount -o bind /sys $ROOT/sys && mount -o remount,bind,ro $ROOT/sys; }
  if ! mounted $ROOT/dev; then
    # /dev minimo: solo i dispositivi che servono (niente blocchi, niente nodi di Android)
    mount -t tmpfs -o mode=755,nosuid tmpfs $ROOT/dev
    # nodi creati con mknod (il mount di toybox non fa bind di file di dispositivo: li prende per immagini disco)
    for d in "null 1 3" "zero 1 5" "full 1 7" "random 1 8" "urandom 1 9" "tty 5 0" "fuse 10 229"; do   # fuse: sshfs, rclone mount, AppImage
      set -- $d; rm -f $ROOT/dev/$1; mknod -m 666 $ROOT/dev/$1 c $2 $3
    done
    mkdir -p $ROOT/dev/pts $ROOT/dev/shm $ROOT/dev/dri
    mount -t devpts -o newinstance,ptmxmode=0666,mode=620,gid=5 devpts $ROOT/dev/pts
    ln -sf pts/ptmx $ROOT/dev/ptmx
    mount -t tmpfs -o mode=1777,nosuid,nodev tmpfs $ROOT/dev/shm
    [ -d /dev/dri ] && mount -o bind /dev/dri $ROOT/dev/dri
    ln -sf /proc/self/fd $ROOT/dev/fd
    ln -sf /proc/self/fd/0 $ROOT/dev/stdin
    ln -sf /proc/self/fd/1 $ROOT/dev/stdout
    ln -sf /proc/self/fd/2 $ROOT/dev/stderr
  fi
  mounted $ROOT/run || mount -t tmpfs -o mode=755,nosuid,nodev tmpfs $ROOT/run
  mounted $ROOT/tmp || mount -t tmpfs -o mode=1777,nosuid,nodev tmpfs $ROOT/tmp
  mkdir -p $ROOT/run/user/$UID_; chown $UID_:$UID_ $ROOT/run/user/$UID_; chmod 700 $ROOT/run/user/$UID_
  # app grafiche: server X del Device helper (:0); OpenGL sulla GPU con zink su Turnip (Vulkan). Il server X
  # (Termux:X11) offre DRI3 ma non accetta i buffer del driver msm: consegna dei fotogrammi in software (MIT-SHM)
  cat > $ROOT/etc/profile.d/gbos-display.sh <<'ENV'
export DISPLAY=:0
export XDG_RUNTIME_DIR=/run/user/$(id -u)
if [ "$(id -u)" = 5900 ]; then
  export DBUS_SESSION_BUS_ADDRESS=unix:path=$XDG_RUNTIME_DIR/gbos-session-bus
  export PULSE_SERVER=unix:$XDG_RUNTIME_DIR/gbos-pulse
fi
export MESA_LOADER_DRIVER_OVERRIDE=zink
# finestre separate (Xvfb, senza DRI3): zink presenta con la WSI di Vulkan; senza questa variabile OpenGL
# ripiegava su llvmpipe (CPU) o non partiva (GLX). Con: Turnip, Adreno 640.
export LIBGL_KOPPER_DRI2=1
export MOZ_USE_XINPUT2=1   # Firefox/Thunderbird: tocchi veri (XInput2) invece del mouse
export MESA_VK_WSI_DEBUG=sw
# kernel senza System V IPC (prima del kernel Flathub): memoria condivisa e semafori emulati (app Qt 5 come
# OpenBoard), MIT-SHM di Qt spento. Con il System V vero l'emulazione va tolta: i suoi segmenti esistono solo nel
# processo, il server X non li vede e le app che consegnano i fotogrammi con MIT-SHM (SuperTuxKart) restano nere.
if [ ! -d /proc/sysvipc ]; then
  [ -f /usr/local/lib/gbos/gbos-sysv.so ] && export LD_PRELOAD=/usr/local/lib/gbos/gbos-sysv.so
  export QT_X11_NO_MITSHM=1
fi
# GTK 4 (GNOME Software ecc.) disegna con cairo: con la GPU (zink) consegna i fotogrammi con MIT-SHM, che senza
# System V IPC nel server X non va (finestre nere)
export GSK_RENDERER=cairo
# tema come Android (gbos-linux theme, /etc/gbos/theme): libadwaita lo prende solo dal portale delle impostazioni
# (assente) o da questa variabile; GTK 3 da settings.ini
if [ "$(cat /etc/gbos/theme 2>/dev/null)" = dark ]; then export ADW_DEBUG_COLOR_SCHEME=prefer-dark; fi
ENV
  # app store (GNOME Software, PackageKit): l'utente droid installa senza password. droid ha già sudo senza password
  # (root del tablet), la regola non dà privilegi in più
  if [ -d $ROOT/usr/share/polkit-1 ]; then
    mkdir -p $ROOT/etc/polkit-1/rules.d
    cat > $ROOT/etc/polkit-1/rules.d/50-gbos-packagekit.rules <<'POL'
polkit.addRule(function(action, subject) {
  if (action.id.indexOf("org.freedesktop.packagekit.") == 0 && subject.user == "droid") return polkit.Result.YES;
});
POL
    chmod 644 $ROOT/etc/polkit-1/rules.d/50-gbos-packagekit.rules
  fi
  chmod 644 $ROOT/etc/profile.d/gbos-display.sh
  mkdir -p $ROOT/usr/local/lib/gbos
  [ -f /vendor/etc/gbos-linux/gbos-sysv.so ] && cp /vendor/etc/gbos-linux/gbos-sysv.so $ROOT/usr/local/lib/gbos/ && \
    chmod 644 $ROOT/usr/local/lib/gbos/gbos-sysv.so
  for f in gbos-audio.sh gbos-audio-relay pulse.pa; do
    src=/vendor/etc/gbos-linux/$f; dst=$ROOT/usr/local/lib/gbos/$f
    if [ -f "$src" ] && ! cmp -s "$src" "$dst"; then
      cp -p "$src" "$dst.new" && mv -f "$dst.new" "$dst"
    fi
  done
  # cartella Download dell'utente Android, in /mnt/shared (gruppo media_rw)
  mkdir -p $ROOT/mnt/shared
  [ -d /data/media/$AUSER/Download ] && ! mounted $ROOT/mnt/shared && mount -o bind /data/media/$AUSER/Download $ROOT/mnt/shared
  # la stessa cartella come ~/Downloads (cartella dei download di Linux: Firefox, Nautilus, Flatpak): i file scaricati
  # da Linux si vedono in Android e viceversa. Bind e non link: le sandbox di Flatpak non seguono i link fuori dalla home
  if [ -d /data/media/$AUSER/Download ] && [ -d $ROOT/home/$U ] && ! mounted $ROOT/home/$U/Downloads; then
    [ -L $ROOT/home/$U/Downloads ] && rm -f $ROOT/home/$U/Downloads
    mkdir -p $ROOT/home/$U/Downloads && chown $UID_:$UID_ $ROOT/home/$U/Downloads
    mount -o bind /data/media/$AUSER/Download $ROOT/home/$U/Downloads
    D=$ROOT/home/$U/.config/user-dirs.dirs
    grep -q XDG_DOWNLOAD_DIR $D 2>/dev/null || { mkdir -p ${D%/*}; echo 'XDG_DOWNLOAD_DIR="$HOME/Downloads"' >> $D; chown -R $UID_:$UID_ ${D%/*}; }
  fi
  # DNS: Android non ha un resolv.conf; DNS pubblici (il resolver di netd non è raggiungibile dal chroot)
  [ -L $ROOT/etc/resolv.conf ] && rm -f $ROOT/etc/resolv.conf   # nell'immagine LXC è un link a systemd-resolved
  write_dns
  # dopo ogni apt install/remove: segnale per gbos-ota, che rifà il catalogo delle app per il launcher
  mkdir -p $ROOT/var/lib/gbos
  echo 'DPkg::Post-Invoke { "touch /var/lib/gbos/catalog-dirty || true"; };' > $ROOT/etc/apt/apt.conf.d/99gbos-catalog
  chmod 644 $ROOT/etc/apt/apt.conf.d/99gbos-catalog
  ensure_nsroot
}

# DNS: quelli che Android riceve dalla rete attiva (Wi-Fi), poi i pubblici; alcune reti (università) bloccano i DNS
# pubblici. Il resolver di netd non è raggiungibile dal chroot.
write_dns() {
  T=$ROOT/etc/resolv.conf.new
  {
    dumpsys connectivity 2>/dev/null | grep -o "DnsAddresses: \[[^]]*\]" | head -1 | tr ',[]' '\n\n\n' | \
      sed -n 's|^ */\([0-9a-fA-F.:]*\) *$|nameserver \1|p'
    printf 'nameserver 1.1.1.1\nnameserver 8.8.8.8\n'
  } | awk '!seen[$0]++' | head -3 > $T
  # riscritto solo se cambia (gbos-ota lo richiama ogni 30 s: rete cambiata, Wi-Fi arrivato dopo l'avvio)
  if cmp -s $T $ROOT/etc/resolv.conf; then rm -f $T; else chmod 644 $T; mv $T $ROOT/etc/resolv.conf; fi
}

do_umounts() {
  # dal più interno; lazy: un processo rimasto non blocca lo smontaggio
  grep " $ROOT" /proc/mounts | awk '{print $2}' | sort -r | while read m; do umount -l "$m" 2>/dev/null; done
}

# Radice di Debian in un namespace di mount proprio (gbos-nsroot, pivot_root) invece che in chroot: il kernel non
# permette i namespace utente ai processi in chroot, e senza quelli Bubblewrap (sandbox di Flatpak) non parte.
# Il namespace resta finché c'è il processo gbos-nsroot ($R/nsroot.pid); senza, si ripiega su chroot.
nsroot_pid() {
  P=$(cat $R/nsroot.pid 2>/dev/null)
  [ -n "$P" ] && [ -d /proc/$P ] && grep -q gbos-nsroot /proc/$P/cmdline 2>/dev/null && echo "$P"
}
ensure_nsroot() {
  [ -n "$(nsroot_pid)" ] && return 0
  NS=/vendor/etc/gbos-linux/gbos-nsroot
  [ -x $NS ] || return 0
  rm -f $R/nsroot.pid
  (setsid $NS $ROOT > $R/nsroot.pid 2>> $LOG < /dev/null &)
  i=0; while [ -z "$(nsroot_pid)" ] && [ $i -lt 20 ]; do sleep 0.2; i=$((i + 1)); done
  [ -n "$(nsroot_pid)" ] && log "radice di Debian nel suo namespace (pid $(nsroot_pid))" || log "gbos-nsroot non partito: chroot"
}

kill_inside() {   # processi con la radice nel contenitore (chroot) o nel suo namespace di mount
  pkill -f "gbos-touchdev $ROOT/run/gbos-touch" 2>/dev/null   # touchscreen virtuale (lato Android)
  NSP=$(nsroot_pid); MNT=""; [ -n "$NSP" ] && MNT=$(readlink /proc/$NSP/ns/mnt)
  for p in /proc/[0-9]*; do
    if [ "$(readlink $p/root 2>/dev/null)" = "$ROOT" ] || { [ -n "$MNT" ] && [ "$(readlink $p/ns/mnt 2>/dev/null)" = "$MNT" ]; }; then
      kill -9 ${p#/proc/} 2>/dev/null
    fi
  done
  rm -f $R/nsroot.pid
}

# env -i toglie l'ambiente di chi chiama: DEBIAN_FRONTEND va messo qui, altrimenti con TERM impostato debconf usa
# dialog e un pacchetto che fa domande (keyboard-configuration) blocca apt per sempre (issue GitHub, 80% fermo)
inside() {
  NSP=$(nsroot_pid)
  if [ -n "$NSP" ]; then
    nsenter -t "$NSP" -m -- /usr/bin/env -i HOME=/root DEBIAN_FRONTEND=noninteractive DEBCONF_NONINTERACTIVE_SEEN=true TERM=xterm-256color LANG=C.UTF-8 \
      PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin "$@"
  else
    chroot $ROOT /usr/bin/env -i HOME=/root DEBIAN_FRONTEND=noninteractive DEBCONF_NONINTERACTIVE_SEEN=true TERM=xterm-256color LANG=C.UTF-8 \
      PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin "$@"
  fi
}

# avanzamento per il Device helper (barra nel Terminale e notifica): files/ota/linux_progress = "<pct> <fase>"
progress() {
  [ -d "$APPDIR" ] || return 0
  echo "$1 $2" > "$APPDIR/linux_progress.tmp" && mv "$APPDIR/linux_progress.tmp" "$APPDIR/linux_progress"
}
# apt con avanzamento: apt_p <da%> <a%> <fase> <argomenti di apt-get...>; l'avanzamento di apt (Status-Fd, 0-100) è
# riportato tra da% e a%; esito = quello di apt
apt_p() {
  lo=$1; hi=$2; ph=$3; shift 3
  ( DEBIAN_FRONTEND=noninteractive inside apt-get -o DPkg::Lock::Timeout=600 -o Acquire::Retries=5 -o APT::Status-Fd=3 "$@" 3>&1 >> $LOG 2>&1
    echo $? > $R/.aptrc ) | while IFS=: read -r kind pkg pct rest; do
      case $kind in dlstatus|pmstatus) p=${pct%%.*}; case $p in ''|*[!0-9]*) continue ;; esac
        progress $(( lo + (hi - lo) * p / 100 )) $ph
        # una riga per pacchetto nel registro dell'utente ("Installing sudo", "Configuring locales"...)
        if [ "$kind" = pmstatus ] && [ "$pkg:$rest" != "${lastp:-}" ]; then lastp="$pkg:$rest"; ulog "$rest"; fi ;;
        pmerror) ulog "Error: $pkg ${rest:-}" ;; esac
    done
  return $(cat $R/.aptrc 2>/dev/null || echo 1)
}

# pacchetti della configurazione iniziale (anche nell'archivio completo per l'installazione senza rete)
BASE_PKGS="sudo locales bash-completion ca-certificates less nano procps curl socat xkb-data \
  openbox mesa-vulkan-drivers libgl1-mesa-dri librsvg2-bin dbus pulseaudio libasound2-plugins \
  xvfb libxtst6 libxdamage1 libxfixes3 xserver-xorg-core xserver-xorg-video-dummy xserver-xorg-input-evdev"
base_ok() {
  for b in usr/bin/sudo usr/bin/socat usr/share/X11/xkb/rules/evdev usr/bin/openbox usr/bin/rsvg-convert; do
    [ -e $ROOT/$b ] || return 1
  done
}

first_setup() {   # una sola volta dopo l'installazione: utente, gruppi di Android, sudo, ttyd
  log "configurazione iniziale"
  # gruppi Android che servono: rete (inet 3003, net_raw 3004), grafica (graphics 1003), file condivisi (media_rw 1023)
  for g in "aid_inet:3003" "aid_net_raw:3004" "aid_graphics:1003" "aid_media_rw:1023"; do
    grep -q "^${g%%:*}:" $ROOT/etc/group || echo "${g%%:*}:x:${g##*:}:" >> $ROOT/etc/group
  done
  # apt e root dentro Debian devono poter usare la rete: root nel gruppo inet; apt scarica come root (l'utente _apt
  # non riesce ad aprire socket nemmeno nel gruppo inet: paranoid network di Android)
  inside usermod -a -G aid_inet,aid_net_raw root 2>/dev/null
  echo 'APT::Sandbox::User "root";' > $ROOT/etc/apt/apt.conf.d/99gbos-sandbox
  if ! inside id -u $U >/dev/null 2>&1; then
    inside useradd -m -u $UID_ -U -s /bin/bash -G sudo,video,render,aid_inet,aid_net_raw,aid_graphics,aid_media_rw $U \
      || inside useradd -m -u $UID_ -U -s /bin/bash -G sudo,aid_inet,aid_net_raw,aid_graphics,aid_media_rw $U
  fi
  echo "$U ALL=(ALL) NOPASSWD:ALL" > $ROOT/etc/sudoers.d/droid
  chmod 440 $ROOT/etc/sudoers.d/droid
  echo "nabu-linux" > $ROOT/etc/hostname
  grep -q nabu-linux $ROOT/etc/hosts || echo "127.0.1.1 nabu-linux" >> $ROOT/etc/hosts
  write_dns   # DNS del Wi-Fi di adesso (all'installazione la rete può essere arrivata dopo i montaggi)
  progress 15 update
  # tastiera senza domande; e pacchetti lasciati a metà da un tentativo bloccato (apt rifiuta finché non sono configurati)
  printf 'keyboard-configuration keyboard-configuration/layoutcode string us\nkeyboard-configuration keyboard-configuration/modelcode string pc105\n' | \
    inside debconf-set-selections >> $LOG 2>&1
  inside dpkg --configure -a >> $LOG 2>&1
  if [ -f $ROOT/etc/gbos-linux-offline ] && base_ok; then
    # archivio completo (installazione senza rete): pacchetti già dentro, niente download
    log "archivio completo: pacchetti già presenti"; ulog "All packages are already included"; progress 90 base
  else
    ulog "Updating the package lists"
    # shellcheck disable=SC2086
    inside apt-get -o Acquire::Retries=5 update >> $LOG 2>&1 &&
    apt_p 20 90 base install -y --no-install-recommends $BASE_PKGS || return 1
  fi
  # app grafiche: Xvfb + gbos-wm (finestre separate), openbox (ripiego Termux:X11), GPU con zink su Turnip,
  # rsvg-convert per le icone del launcher
  # apt può finire "bene" anche senza rete (indici mancanti): configurazione completa solo con i programmi presenti
  # (altrimenti start la rifà; il 2/12 senza DNS mancavano socat e xkb-data -> app grafiche senza display)
  base_ok || { log "pacchetti di base mancanti (rete?)"; return 1; }
  # ttyd non è in Debian 13: binario statico ufficiale (tsl0922/ttyd 1.7.7) già nell'archivio, /usr/local/bin
  [ -x $ROOT/usr/local/bin/ttyd ] || { log "manca /usr/local/bin/ttyd nell'archivio"; return 1; }
  touch $R/.configured
}

start_desktop_services() {
  if [ -x $ROOT/usr/bin/dbus-daemon ]; then
    if [ ! -s $ROOT/etc/machine-id ] && [ ! -s $ROOT/var/lib/dbus/machine-id ]; then
      inside dbus-uuidgen --ensure || log "D-Bus: machine-id mancante"
    fi
    # D-Bus di sistema interno a Debian, via socket Unix; polkit conserva le regole Debian.
    if [ -x $ROOT/usr/libexec/packagekitd ] && [ ! -S $ROOT/run/dbus/system_bus_socket ]; then
      mkdir -p $ROOT/run/dbus
      inside dbus-daemon --system --fork >> $LOG 2>&1 || log "D-Bus di sistema non avviato"
    fi
    if [ ! -S $ROOT/run/user/$UID_/gbos-session-bus ]; then
      inside /usr/sbin/runuser -u $U -- env HOME=/home/$U XDG_RUNTIME_DIR=/run/user/$UID_ \
        dbus-daemon --session --address=unix:path=/run/user/$UID_/gbos-session-bus --fork --nopidfile \
        >> $LOG 2>&1 || log "D-Bus utente non avviato"
    fi
  fi
  [ -x $ROOT/usr/bin/pulseaudio ] && [ -x $ROOT/usr/local/lib/gbos/gbos-audio-relay ] || return 0
  pgrep -f '^/bin/sh /usr/local/lib/gbos/gbos-audio.sh ' >/dev/null && return 0
  AUID=$(cmd package list packages -U --user "$AUSER" com.gbos.devicehelper 2>/dev/null | \
    sed -n 's/^package:com\.gbos\.devicehelper uid:\([0-9][0-9]*\)$/\1/p')
  [ -n "$AUID" ] || { log "audio: UID Device helper non disponibile"; return 0; }
  inside /usr/sbin/runuser -u $U -- env HOME=/home/$U /bin/sh /usr/local/lib/gbos/gbos-audio.sh "$AUID" >> $LOG 2>&1 &
}

# Finestre separate: Xvfb su :0 (schermo virtuale 6144x3840: griglia di celle, una per finestra) e gbos-wm in un
# ciclo (ripartono da soli). Il ponte verso Termux:X11 e openbox non servono (gbos-wm è il gestore finestre).
# touchscreen virtuale per Xorg: gbos-touchdev (lato Android, root) crea il dispositivo uinput e legge i tocchi di
# gbos-wm dal FIFO /run/gbos-touch; il suo nodo evdev si ricrea dentro Debian come /dev/input/gbos-touch
start_touchdev() {
  if ! pgrep -f "gbos-touchdev $ROOT/run/gbos-touch" >/dev/null 2>&1; then
    rm -f $ROOT/run/gbos-touch.dev
    /vendor/etc/gbos-linux/gbos-touchdev $ROOT/run/gbos-touch 6144 3840 $ROOT/run/gbos-touch.dev >> $LOG 2>&1 &
    i=0; while [ ! -s $ROOT/run/gbos-touch.dev ] && [ $i -lt 20 ]; do sleep 0.25; i=$((i + 1)); done
  fi
  [ -s $ROOT/run/gbos-touch.dev ] || { log "touchscreen virtuale non creato"; return 1; }
  set -- $(cat $ROOT/run/gbos-touch.dev)
  mkdir -p $ROOT/dev/input && chmod 755 $ROOT/dev/input
  rm -f $ROOT/dev/input/gbos-touch && mknod -m 666 $ROOT/dev/input/gbos-touch c "$1" "$2"
}

xorg_conf() {
  mkdir -p $ROOT/etc/X11
  cat > $ROOT/etc/X11/xorg.conf <<'XORG'
# gbos-linux: Xorg per le finestre separate delle app Linux. Schermo virtuale come Xvfb (3x3 celle da 2048x1280),
# solo il touchscreen virtuale di gbos-touchdev (multitouch vero), preso in esclusiva. Riscritto a ogni avvio.
Section "ServerFlags"
    Option "AutoAddDevices" "false"
    Option "AutoEnableDevices" "false"
    Option "DontVTSwitch" "true"
    Option "AllowMouseOpenFail" "true"
    Option "BlankTime" "0"
    Option "StandbyTime" "0"
    Option "SuspendTime" "0"
    Option "OffTime" "0"
EndSection
Section "Device"
    Identifier "dummy"
    Driver "dummy"
    VideoRam 262144
EndSection
Section "Monitor"
    Identifier "monitor"
    HorizSync 5.0-1000.0
    VertRefresh 5.0-200.0
    Modeline "6144x3840" 240.00 6144 6150 6160 6200 3840 3841 3842 3860 +hsync +vsync
EndSection
Section "Screen"
    Identifier "screen"
    Device "dummy"
    Monitor "monitor"
    DefaultDepth 24
    SubSection "Display"
        Depth 24
        Virtual 6144 3840
        Modes "6144x3840"
    EndSubSection
EndSection
Section "InputDevice"
    Identifier "touch"
    Driver "evdev"
    Option "Device" "/dev/input/gbos-touch"
    Option "GrabDevice" "on"
EndSection
Section "ServerLayout"
    Identifier "layout"
    Screen "screen"
    InputDevice "touch"
EndSection
# niente DRI2: il driver dummy non lo supporta e Mesa (zink con LIBGL_KOPPER_DRI2) ripiegava su llvmpipe
Section "Extensions"
    Option "DRI2" "Disable"
EndSection
XORG
  chmod 644 $ROOT/etc/X11/xorg.conf
}

display_windows() {
  # app delle finestre Linux (com.gbos.linuxwindows, separata dal Device helper: vedi apps/linuxwin)
  AUID=$(cmd package list packages -U --user "$AUSER" com.gbos.linuxwindows 2>/dev/null | \
    sed -n 's/^package:com\.gbos\.linuxwindows uid:\([0-9][0-9]*\)$/\1/p')
  [ -n "$AUID" ] || { log "finestre: app com.gbos.linuxwindows non installata"; return 1; }
  mkdir -p $ROOT/usr/local/lib/gbos
  cmp -s /vendor/etc/gbos-linux/gbos-wm $ROOT/usr/local/lib/gbos/gbos-wm || {
    pkill -f "^/usr/local/lib/gbos/gbos-wm " 2>/dev/null
    cp /vendor/etc/gbos-linux/gbos-wm $ROOT/usr/local/lib/gbos/gbos-wm; chmod 755 $ROOT/usr/local/lib/gbos/gbos-wm
  }
  pkill -f "socat UNIX-LISTEN:/tmp/.X11-unix/X0" 2>/dev/null
  pkill -f "gbos-openbox-loop" 2>/dev/null; pkill -f "/usr/bin/openbox" 2>/dev/null
  # touch vero: Xorg (driver dummy, schermo virtuale come Xvfb) + touchscreen virtuale gbos-touchdev (uinput, preso in
  # esclusiva da Xorg: Android non lo vede). Senza Xorg in Debian: Xvfb, dito = mouse; Xorg si installa per il prossimo avvio.
  XS=Xvfb
  [ -x $ROOT/usr/lib/xorg/Xorg ] && [ -f $ROOT/usr/lib/xorg/modules/drivers/dummy_drv.so ] && \
    [ -f $ROOT/usr/lib/xorg/modules/input/evdev_drv.so ] && [ -x /vendor/etc/gbos-linux/gbos-touchdev ] && XS=Xorg
  if ! pgrep -f "^Xvfb :0 |^/usr/lib/xorg/Xorg :0 " >/dev/null 2>&1; then
    inside sh -c 'mkdir -p /tmp/.X11-unix && chmod 1777 /tmp/.X11-unix && rm -f /tmp/.X11-unix/X0 /tmp/.X0-lock'
    if [ $XS = Xorg ]; then
      start_touchdev && xorg_conf || XS=Xvfb
    fi
    if [ $XS = Xorg ]; then
      # senza MIT-SHM: con la memoria condivisa le app in software (llvmpipe) restavano nere
      inside /usr/sbin/runuser -u $U -- /usr/lib/xorg/Xorg :0 -nolisten tcp -nolisten local -extension MIT-SHM \
        -noreset -novtswitch -keeptty -logfile /tmp/Xorg.0.log >> $LOG 2>&1 &
    else
      inside /usr/sbin/runuser -u $U -- Xvfb :0 -screen 0 6144x3840x24 -nolisten tcp -nolisten local -extension MIT-SHM >> $LOG 2>&1 &
      if [ ! -f $R/.xorg-tried ] && [ -x $ROOT/usr/bin/apt-get ]; then
        touch $R/.xorg-tried
        ( DEBIAN_FRONTEND=noninteractive inside apt-get -o DPkg::Lock::Timeout=600 -o Acquire::Retries=5 install -y --no-install-recommends \
            xserver-xorg-core xserver-xorg-video-dummy xserver-xorg-input-evdev >> $LOG 2>&1 && log "Xorg installato (touch dal prossimo avvio)" ) &
      fi
    fi
    i=0; while [ ! -S $ROOT/tmp/.X11-unix/X0 ] && [ $i -lt 30 ]; do sleep 0.5; i=$((i + 1)); done
    [ -S $ROOT/tmp/.X11-unix/X0 ] || { log "$XS non partito"; return 1; }
  fi
  if ! pgrep -f "gbos-wm-loop" >/dev/null 2>&1; then
    inside /usr/sbin/runuser -u $U -- env DISPLAY=:0 sh -c \
      ": gbos-wm-loop; while :; do /usr/local/lib/gbos/gbos-wm $AUID; sleep 1; done" >> $LOG 2>&1 &
  fi
  log "finestre separate: $XS :0 + gbos-wm (app $AUID)"
}

# Tema scuro/chiaro delle app Linux come quello di Android ($R/theme = dark|light, dal Device helper via gbos-ota):
# GTK 4/libadwaita seguono color-scheme di GNOME (subito, anche le app aperte); GTK 3 il tema Adwaita-dark e
# settings.ini (alla prossima apertura dell'app)
apply_theme() {
  T=$(cat $R/theme 2>/dev/null); [ "$T" = dark ] || T=light
  if [ $T = dark ]; then CS=prefer-dark; GT=Adwaita-dark; DK=1; else CS=default; GT=Adwaita; DK=0; fi
  mkdir -p $ROOT/etc/gbos; echo $T > $ROOT/etc/gbos/theme; chmod 644 $ROOT/etc/gbos/theme
  H=$ROOT/home/$U/.config
  [ -d $ROOT/home/$U ] || return 0
  for g in gtk-3.0 gtk-4.0; do
    mkdir -p $H/$g
    printf '[Settings]\ngtk-application-prefer-dark-theme=%s\n' $DK > $H/$g/settings.ini
  done
  chown -R $UID_:$UID_ $H/gtk-3.0 $H/gtk-4.0 2>/dev/null; chown $UID_:$UID_ $H 2>/dev/null
  if [ -x $ROOT/usr/bin/gsettings ] && [ -S $ROOT/run/user/$UID_/gbos-session-bus ]; then
    inside /usr/sbin/runuser -u $U -- env HOME=/home/$U DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/$UID_/gbos-session-bus \
      sh -c "gsettings set org.gnome.desktop.interface color-scheme $CS; gsettings set org.gnome.desktop.interface gtk-theme $GT" \
      >> $LOG 2>&1
  fi
}

# Flathub per l'utente droid (installazioni per utente: niente root; firme verificate da Flatpak con la chiave del
# file .flatpakrepo ufficiale). Serve il kernel con i namespace utente e la radice di Debian nel suo namespace.
setup_flathub() {
  [ -x $ROOT/usr/bin/flatpak ] || return 0
  grep -q '\[remote "flathub"\]' $ROOT/home/$U/.local/share/flatpak/repo/config 2>/dev/null && return 0
  inside /usr/sbin/runuser -u $U -- env HOME=/home/$U flatpak remote-add --user --if-not-exists flathub \
    https://dl.flathub.org/repo/flathub.flatpakrepo >> $LOG 2>&1 && log "Flathub aggiunto" || log "Flathub non aggiunto (rete?)"
}

# Pacchetti .deb: aperti con GNOME Software (Nautilus, Firefox: "Apri con"), installati da PackageKit (apt). Regola polkit:
# l'utente droid installa senza password (ha già sudo senza password, quindi nessun privilegio in più)
deb_handler() {
  [ -x $ROOT/usr/bin/gnome-software ] || return 0
  A=$ROOT/usr/local/share/applications/gbos-deb-install.desktop
  [ -f $A ] && return 0
  mkdir -p ${A%/*} $ROOT/etc/polkit-1/rules.d $ROOT/etc/xdg
  printf '%s\n' '[Desktop Entry]' 'Type=Application' 'Name=Software Install' 'Icon=org.gnome.Software' \
    'Exec=gnome-software --local-filename=%f' 'MimeType=application/vnd.debian.binary-package;application/x-deb;' \
    'NoDisplay=true' > $A
  printf '%s\n' 'polkit.addRule(function(action, subject) {' \
    '  if (action.id.indexOf("org.freedesktop.packagekit.") == 0 && subject.user == "droid") return polkit.Result.YES;' \
    '});' > $ROOT/etc/polkit-1/rules.d/49-gbos-packagekit.rules
  M=$ROOT/etc/xdg/mimeapps.list
  grep -q "^\[Default Applications\]" $M 2>/dev/null || echo "[Default Applications]" >> $M
  grep -q "vnd.debian.binary-package" $M || \
    sed -i '/^\[Default Applications\]/a application/vnd.debian.binary-package=gbos-deb-install.desktop\napplication/x-deb=gbos-deb-install.desktop' $M
  chmod 644 $A $M $ROOT/etc/polkit-1/rules.d/49-gbos-packagekit.rules
  inside update-desktop-database /usr/local/share/applications >/dev/null 2>&1
  log ".deb: si aprono con GNOME Software"
}

start_terminal() {
  # un ttyd rimasto (avvio precedente) terrebbe la porta con il token vecchio: l'app userebbe quello nuovo -> 401
  pkill -f "^/usr/local/bin/ttyd -i 127.0.0.1" 2>/dev/null; sleep 1
  # token nuovo a ogni avvio, letto dall'app (cartella dell'app, utente 10)
  T=$(head -c 18 /dev/urandom | od -An -tx1 | tr -d ' \n')
  echo "$T" > $R/token; chmod 600 $R/token
  if [ -d "$APPDIR" ]; then echo "$T" > "$APPDIR/linux_token.tmp" && mv "$APPDIR/linux_token.tmp" "$APPDIR/linux_token"; fi
  # -s 9: alla chiusura di una scheda (WebSocket chiuso) ttyd manda SIGKILL a runuser; con SIGHUP (predefinito)
  # runuser -l lo ignorava e runuser + bash restavano vivi per sempre (una shell in più a ogni scheda o riapertura)
  inside /usr/local/bin/ttyd -i 127.0.0.1 -p $PORT -c "$U:$T" -W -s 9 -t fontSize=15 -t 'fontFamily="Roboto Mono, monospace"' \
    -t 'theme={"background":"#1f1f1f","foreground":"#e3e3e3","cursor":"#a8c7fa"}' \
    /usr/sbin/runuser -l $U >> $LOG 2>&1 &
  sleep 1
  pgrep -f "^/usr/local/bin/ttyd -i 127.0.0.1" | head -1 > $R/ttyd.pid
}

case "${1:-}" in
  install)
    [ -f "${2:-}" ] || { echo "uso: $0 install <debian.tar.gz>"; exit 2; }
    oplock install
    [ "${3:-}" = keep-log ] || ulog_reset
    appstate installing
    kill_inside; do_umounts
    rm -rf $ROOT $R/.configured
    mkdir -p $ROOT
    log "installazione da $2"
    ulog "Installing Linux (Debian 13)"
    progress 2 extract
    ulog "Unpacking Debian"
    if ! tar -xzf "$2" -C $ROOT >> $LOG 2>&1; then appstate "error:extract"; ulog "Error: the Debian archive could not be unpacked"; exit 1; fi
    progress 12 extract
    do_mounts
    ulog "Setting up the system (user, network, packages)"
    if ! first_setup; then appstate "error:setup"; log "configurazione fallita"; ulog "Error: setup failed (check the internet connection)"; exit 1; fi
    # pacchetti scelti nel setup/Bentornato (files/ota/linux_extra, es. "gnome-software packagekit polkitd"): solo nomi di pacchetto validi
    if [ -n "$APPDIR" ] && [ -f "$APPDIR/linux_extra" ]; then
      X=$(tr -c 'a-z0-9.+\n -' ' ' < "$APPDIR/linux_extra" | head -c 300); rm -f "$APPDIR/linux_extra"
      appstate installing; log "pacchetti extra: $X"
      # shellcheck disable=SC2086
      apt_p 90 99 extra install -y $X || log "pacchetti extra non installati"
      setup_flathub
    fi
    progress 100 done
    ulog "Linux is ready"
    appstate ready; log "installato"
    "$0" apps </dev/null >/dev/null 2>&1 ;;
  store)
    # app store dopo il setup (Settings for tablet > Linux): GNOME Software con Flathub. Stato per l'app in
    # files/ota/linux_store_status: installing | done | error
    [ -x $ROOT/usr/bin/bash ] || exit 1
    st() { [ -d "$APPDIR" ] && echo "$1" > "$APPDIR/linux_store_status.tmp" && mv -f "$APPDIR/linux_store_status.tmp" "$APPDIR/linux_store_status"; }
    st installing; log "app store: installazione"
    for i in $(seq 120); do mkdir $R/.start-lock 2>/dev/null && break; sleep 1; done
    trap 'rmdir $R/.start-lock 2>/dev/null' EXIT
    do_mounts
    if DEBIAN_FRONTEND=noninteractive inside apt-get -o DPkg::Lock::Timeout=600 -o Acquire::Retries=5 install -y gnome-software \
        gnome-software-plugin-flatpak flatpak bubblewrap packagekit polkitd >> $LOG 2>&1; then
      setup_flathub; deb_handler; st done; log "app store installato"
    else st error; log "app store non installato"; fi
    rmdir $R/.start-lock 2>/dev/null
    "$0" apps </dev/null >/dev/null 2>&1 ;;
  start)
    [ -x $ROOT/usr/bin/bash ] || { appstate none; exit 1; }
    # mai due start insieme (installazione e app li chiedono quasi nello stesso istante): lock con mkdir, 2 min max
    for i in $(seq 120); do mkdir $R/.start-lock 2>/dev/null && break; sleep 1; done
    trap 'rmdir $R/.start-lock 2>/dev/null' EXIT
    do_mounts
    { [ -f $R/.configured ] && base_ok; } || first_setup || { appstate "error:setup"; exit 1; }
    start_desktop_services
    apply_theme
    setup_flathub
    deb_handler
    if [ -f $R/ttyd.pid ] && kill -0 $(cat $R/ttyd.pid) 2>/dev/null; then appstate running; exit 0; fi
    start_terminal
    if [ -s $R/ttyd.pid ] && kill -0 $(cat $R/ttyd.pid) 2>/dev/null; then appstate running; log "avviato"; else appstate "error:ttyd"; exit 1; fi
    [ -f $ROOT/var/lib/gbos/catalog-dirty ] || [ ! -f ${APPDIR%/ota}/linux/catalog/apps.tsv ] && \
      (setsid "$0" apps </dev/null >/dev/null 2>&1 &)
    exit 0 ;;
  stop)
    kill_inside; do_umounts; rm -f $R/ttyd.pid
    [ -x $ROOT/usr/bin/bash ] && appstate ready || appstate none
    log "fermato" ;;
  boot)   # all'avvio del tablet (gbos-ota): niente è montato né avviato, lo stato per l'app torna coerente
    rm -f $R/ttyd.pid; rmdir $R/.start-lock 2>/dev/null; rm -rf $R/.op-lock
    [ -x $ROOT/usr/bin/bash ] && appstate ready || appstate none ;;
  display)   # app grafiche: dati xkb per il server X del Device helper e ponte del socket in /tmp/.X11-unix/X0
    [ -x $ROOT/usr/bin/bash ] || exit 1
    do_mounts
    # Finestre separate (dalla 0.5.1): ogni finestra di un'app Linux è una finestra Android con nome e icona propri.
    # Server X invisibile (Xvfb, :0) + gbos-wm (ponte verso il Device helper, LinuxWm). Ripiego: Termux:X11 (sotto).
    WM=/vendor/etc/gbos-linux/gbos-wm
    if [ -x $WM ]; then
      [ -x $ROOT/usr/bin/Xvfb ] || DEBIAN_FRONTEND=noninteractive inside apt-get -o DPkg::Lock::Timeout=600 -o Acquire::Retries=5 install -y \
        --no-install-recommends xvfb libxtst6 libxdamage1 libxfixes3 xkb-data >> $LOG 2>&1
      if [ -x $ROOT/usr/bin/Xvfb ] && display_windows; then exit 0; fi
      log "finestre separate non disponibili: ripiego Termux:X11"
    fi
    [ -x $ROOT/usr/bin/socat ] && [ -d $ROOT/usr/share/X11/xkb/rules ] || \
      DEBIAN_FRONTEND=noninteractive inside apt-get -o DPkg::Lock::Timeout=600 -o Acquire::Retries=5 install -y --no-install-recommends socat xkb-data >> $LOG 2>&1
    if [ -n "$APPDIR" ]; then
      X=${APPDIR%/ota}/x11; mkdir -p $X
      [ -d $X/xkb/rules ] || cp -r $ROOT/usr/share/X11/xkb $X/xkb
      # leggibili dall'app: proprietario come la cartella dell'app
      AOWN=$(stat -c %u:%g ${APPDIR%/ota}); chown -R $AOWN $X; chmod -R u+rwX,go+rX $X
    fi
    # socket astratto del server X (cartella privata del Device helper dell'utente Android)
    SOCK=/data/user/$AUSER/com.gbos.devicehelper/files/x11/.X11-unix/X0
    # ponte creato una volta sola: ricrearlo a ogni app (pkill) scollegava le app già aperte
    if ! pgrep -f "socat UNIX-LISTEN:/tmp/.X11-unix/X0" >/dev/null 2>&1 || [ ! -S $ROOT/tmp/.X11-unix/X0 ]; then
      pkill -f "socat UNIX-LISTEN:/tmp/.X11-unix/X0" 2>/dev/null
      inside sh -c 'mkdir -p /tmp/.X11-unix && chmod 1777 /tmp/.X11-unix && rm -f /tmp/.X11-unix/X0'
      inside /usr/sbin/runuser -u $U -- /usr/bin/socat UNIX-LISTEN:/tmp/.X11-unix/X0,fork,mode=700 \
        ABSTRACT-CONNECT:$SOCK >> $LOG 2>&1 &
    fi
    # gestore finestre: openbox, ogni finestra normale ingrandita (dialoghi no), una sola scrivania. Prende anche
    # le finestre già aperte e le ridimensiona quando cambia la finestra di Termux:X11 (matchbox non lo faceva)
    [ -x $ROOT/usr/bin/openbox ] || \
      DEBIAN_FRONTEND=noninteractive inside apt-get -o DPkg::Lock::Timeout=600 -o Acquire::Retries=5 install -y --no-install-recommends openbox >> $LOG 2>&1
    mkdir -p $ROOT/etc/gbos
    # giochi con finestra a dimensione fissa (non ingrandibili): a schermo intero
    sed -e 's|</applications>|<application class="*" type="normal"><maximized>true</maximized></application><application class="supertuxkart"><fullscreen>yes</fullscreen></application></applications>|' \
        -e 's|<number>4</number>|<number>1</number>|' $ROOT/etc/xdg/openbox/rc.xml > $ROOT/etc/gbos/openbox-rc.xml
    chmod 644 $ROOT/etc/gbos/openbox-rc.xml
    pkill -f "matchbox-window-manager" 2>/dev/null
    # openbox sempre attivo: il server X del Device helper può partire dopo (dati xkb copiati qui sopra), morire
    # (app aggiornata) e ripartire; il ciclo lo riavvia ogni 2 s finché Linux è avviato (stop lo chiude)
    if ! pgrep -f "gbos-openbox-loop" >/dev/null 2>&1; then
      inside /usr/sbin/runuser -u $U -- env DISPLAY=:0 sh -c \
        ': gbos-openbox-loop; while :; do /usr/bin/openbox --config-file /etc/gbos/openbox-rc.xml 2>/dev/null; sleep 2; done' \
        >> $LOG 2>&1 &
    fi
    # finestra di Termux:X11: niente barra dei tasti extra (tastiera di Android con il tasto Indietro, lo scorrimento
    # con tre dita verso l'alto o il pulsante della notifica); app a 1,5x come la densità di Android (displayScale
    # divide la risoluzione: 150 -> 1704x928 nella finestra a tutto schermo); tocco diretto (touchMode 3) al posto
    # del cursore da touchpad
    am broadcast --user $AUSER -a com.termux.x11.CHANGE_PREFERENCE -p com.termux.x11 \
      --es showAdditionalKbd false --es additionalKbdVisible false \
      --es displayResolutionMode scaled --es displayScale 150 --es touchMode 3 \
      --es backButtonAction "toggle soft keyboard" --es swipeUpAction "toggle soft keyboard" \
      --es notificationButton0Action "toggle soft keyboard" >/dev/null 2>&1
    log "ponte X11 verso @$SOCK" ;;
  apps)   # catalogo delle app grafiche per il launcher (files/linux/catalog del Device helper)
    [ -x $ROOT/usr/bin/bash ] && [ -n "$APPDIR" ] || { rm -f $ROOT/var/lib/gbos/catalog-dirty; exit 1; }
    do_mounts
    mkdir -p $ROOT/usr/local/lib/gbos
    # Synaptic (app store): la sua icona usa pkexec (polkit, assente nel contenitore) -> sudo (droid senza password)
    if [ -f $ROOT/usr/share/applications/synaptic.desktop ]; then
      mkdir -p $ROOT/usr/local/share/applications
      sed 's|^Exec=.*|Exec=sudo -E /usr/sbin/synaptic|' $ROOT/usr/share/applications/synaptic.desktop \
        > $ROOT/usr/local/share/applications/synaptic.desktop
      chmod 644 $ROOT/usr/local/share/applications/synaptic.desktop
    fi
    cp "$(dirname "$0")/gbos-catalog.sh" $ROOT/usr/local/lib/gbos/catalog.sh
    inside /bin/sh /usr/local/lib/gbos/catalog.sh /tmp/gbos-catalog
    C=${APPDIR%/ota}/linux/catalog
    rm -rf $C.new; mkdir -p ${APPDIR%/ota}/linux; cp -r $ROOT/tmp/gbos-catalog $C.new && rm -rf $C && mv $C.new $C
    AOWN=$(stat -c %u:%g ${APPDIR%/ota}); chown -R $AOWN ${APPDIR%/ota}/linux; chmod -R u+rwX,go+rX $C
    # icone per il launcher: il Device helper le passa a idmap2d (overlay con nome e icona dei posti LinuxAppNN), che
    # legge solo file con l'etichetta degli APK
    I=$R/icons; rm -rf $I; mkdir -p $I
    cp $C/icons/*.png $I/ 2>/dev/null; chmod 755 $I; chmod 644 $I/*.png 2>/dev/null
    chcon -R u:object_r:apk_data_file:s0 $I
    rm -f $ROOT/var/lib/gbos/catalog-dirty; mkdir -p $ROOT/var/lib/gbos; touch $ROOT/var/lib/gbos/catalog-stamp
    # il Device helper aggiorna le scorciatoie del launcher
    am broadcast --user $AUSER -n com.gbos.devicehelper/com.gbos.penstatus.LinuxApps\$Changed >/dev/null 2>&1
    log "catalogo: $(wc -l < $C/apps.tsv) app" ;;
  app)    # avvia un'app grafica (id = nome del file .desktop) come utente droid
    case "${2:-}" in ""|*[!A-Za-z0-9._-]*) echo "id non valido"; exit 2 ;; esac
    do_mounts
    F=""
    for d in /usr/share/applications /var/lib/flatpak/exports/share/applications /usr/local/share/applications \
             /home/$U/.local/share/flatpak/exports/share/applications /home/$U/.local/share/applications; do
      [ -f $ROOT$d/$2.desktop ] && F=$ROOT$d/$2.desktop
    done
    [ -n "$F" ] || { log "app $2 non trovata"; exit 1; }
    EX=$(sed -n '/^\[Desktop Entry\]/,/^\[/p' "$F" | sed -n 's/^Exec=//p' | head -1 | sed 's/ *%[fFuUdDnNickvm]//g')
    log "avvio app $2"
    if [ "$2" = org.kde.discover ]; then
      # Log privato e limitato, leggibile dal Terminale Debian senza sudo.
      inside /usr/sbin/runuser -l $U -c 'umask 077; ulimit -f 256; setsid /usr/bin/plasma-discover >"$XDG_RUNTIME_DIR/discover.log" 2>&1 </dev/null &'
    else
      inside /usr/sbin/runuser -l $U -c "setsid $EX >/dev/null 2>&1 &"
    fi ;;
  remove|reinstall)
    # reinstall <archivio>: rimozione e poi installazione dallo stesso archivio già scaricato e verificato dall'app
    if [ "$1" = reinstall ]; then [ -f "${2:-}" ] || { echo "uso: $0 reinstall <debian.tar.gz>"; exit 2; }; fi
    oplock "$1"
    ulog_reset; appstate removing; progress 0 remove
    ulog "Removing Linux"
    ulog "Stopping Linux programs"; kill_inside
    ulog "Unmounting the Linux file systems"; do_umounts
    sz=$(du -sm $ROOT 2>/dev/null | cut -f1)
    ulog "Deleting Debian (${sz:-0} MB)"
    rm -rf $ROOT $R/.configured $R/token $R/ttyd.pid $R/icons
    [ -n "$APPDIR" ] && rm -rf "$APPDIR/linux_token" "${APPDIR%/ota}/linux/catalog"
    # le app Linux spariscono dal launcher
    am broadcast --user $AUSER -n com.gbos.devicehelper/com.gbos.penstatus.LinuxApps\$Changed >/dev/null 2>&1
    ulog "Linux removed"
    if [ "$1" = reinstall ]; then exec "$0" install "$2" keep-log; fi
    appstate none; log "rimosso" ;;
  theme)  # tema delle app Linux come Android (Device helper: files/ota/linux_theme = dark | light)
    case "${2:-}" in dark|light) ;; *) echo "uso: $0 theme dark|light"; exit 2 ;; esac
    echo "$2" > $R/theme
    [ -x $ROOT/usr/bin/bash ] || exit 0
    do_mounts; apply_theme; log "tema $2" ;;
  dns)    # DNS di Android aggiornati (gbos-ota, ogni 30 s mentre Linux è avviato)
    [ -d $ROOT/etc ] && write_dns ;;
  run)
    shift; do_mounts; inside "$@" ;;
  build-offline)
    # archivio completo per l'installazione senza rete: base + pacchetti della configurazione iniziale, senza
    # utente, cache di apt, indici e machine-id (li crea il tablet che lo installa). Solo in una cartella di prova.
    [ -f "${2:-}" ] && [ -n "${3:-}" ] || { echo "uso: GBOS_LINUX_R=<cartella> $0 build-offline <base.tar.gz> <uscita.tar.gz>"; exit 2; }
    [ "$R" != /data/gbos-linux ] || { echo "serve GBOS_LINUX_R=<cartella di prova>: il Linux installato non va toccato"; exit 2; }
    oplock build-offline
    do_umounts; grep -q " $ROOT" /proc/mounts && { echo "qualcosa è ancora montato in $ROOT: non cancello"; exit 1; }; rm -rf $ROOT; mkdir -p $ROOT
    echo "== estraggo $2"; tar -xzf "$2" -C $ROOT || exit 1
    do_mounts; write_dns
    for g in "aid_inet:3003" "aid_net_raw:3004"; do grep -q "^${g%%:*}:" $ROOT/etc/group || echo "${g%%:*}:x:${g##*:}:" >> $ROOT/etc/group; done
    inside usermod -a -G aid_inet,aid_net_raw root 2>/dev/null
    echo 'APT::Sandbox::User "root";' > $ROOT/etc/apt/apt.conf.d/99gbos-sandbox
    printf 'keyboard-configuration keyboard-configuration/layoutcode string us\nkeyboard-configuration keyboard-configuration/modelcode string pc105\n' | inside debconf-set-selections
    echo "== apt: pacchetti di base"
    # shellcheck disable=SC2086
    inside apt-get -o Acquire::Retries=5 update && inside apt-get -o Acquire::Retries=5 install -y --no-install-recommends $BASE_PKGS \
      || { kill_inside; do_umounts; echo "apt non riuscito"; exit 1; }
    base_ok || { kill_inside; do_umounts; echo "pacchetti di base mancanti"; exit 1; }
    inside apt-get clean
    kill_inside; do_umounts
    grep -q " $ROOT" /proc/mounts && { echo "qualcosa è ancora montato in $ROOT"; exit 1; }
    rm -rf $ROOT/var/lib/apt/lists/* $ROOT/var/cache/apt/*.bin $ROOT/root/.bash_history $ROOT/var/log/apt/* $ROOT/etc/resolv.conf
    : > $ROOT/etc/machine-id; rm -f $ROOT/var/lib/dbus/machine-id
    date -u +%Y%m%d > $ROOT/etc/gbos-linux-offline
    echo "== comprimo in $3"
    # tar di Debian (proprietari numerici, link e permessi esatti) e gzip di Android (la base LXC non ha gzip)
    rm -f "$3"
    { chroot $ROOT /usr/bin/tar --numeric-owner --one-file-system -cf - -C / . || echo fail > "$3.err"; } | gzip -6 > "$3"
    [ ! -f "$3.err" ] && gzip -t "$3" || { rm -f "$3" "$3.err"; echo "tar non riuscito"; exit 1; }
    grep -q " $ROOT" /proc/mounts && { echo "qualcosa è ancora montato in $ROOT: non cancello"; exit 1; }; rm -rf $ROOT; ls -l "$3" ;;
  status)
    if [ -f $R/ttyd.pid ] && kill -0 $(cat $R/ttyd.pid) 2>/dev/null; then echo running
    elif [ -x $ROOT/usr/bin/bash ]; then echo ready; else echo none; fi ;;
  *) echo "uso: $0 install <tar.gz> | start | stop | remove | theme dark|light | run <cmd> | status"; exit 2 ;;
esac
