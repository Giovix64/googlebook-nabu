#!/usr/bin/env bash
# v1.0.6 (la 1.0.5 non è uscita): la 1.0.1 + GPU nelle app Linux (LIBGL_KOPPER_DRI2: zink/Turnip), touch vero (Xorg + gbos-touchdev,
# gbos-wm con M_TOUCH, app finestre 1.1), Terminale di Google tolto (sysconfig) e
# disattivato (gbos-ota), Termux:X11 tolto, /dev/fuse in Debian, Device helper 2.6.3.
# Uso: GBOS_REPACK_DIR=work/build-1.0.6.r1 GBOS_VER=1.0.6 PARTS="vendor system_ext product" bash scripts/release/patch_release.sh \
#        release/googlebook-nabu-v1.0.1 googlebook-nabu-v1.0.6 scripts/release/hooks/v1.0.6.sh
set -euo pipefail
D=$1
H=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$H/../../.." && pwd)
export GBOS_VER=${GBOS_VER:-1.0.6}   # 1.0.6 per il canale Non testato
bash "$H/version.sh" "$@"
case $2 in
  vendor)
    install -m 755 "$ROOT/scripts/linux/gbos-linux.sh" "$D/bin/gbos-linux.sh"
    install -m 755 "$ROOT/scripts/update/gbos-ota.sh" "$D/bin/gbos-ota.sh"
    # touch vero nelle finestre Linux: Xorg + touchscreen virtuale (gbos-touchdev, statico) + gbos-wm con M_TOUCH
    for b in "$ROOT/work/linux/gbos-touchdev" "$ROOT/work/linux/gbos-wm/gbos-wm"; do
      file "$b" | grep -q "ARM aarch64" || { echo "manca $b (aarch64)"; exit 1; }
      install -m 755 "$b" "$D/etc/gbos-linux/$(basename "$b")"
    done
    strings "$D/etc/gbos-linux/gbos-wm" | grep -q gbos-touch || { echo "gbos-wm senza touch"; exit 1; } ;;
  system_ext)
    install -m 644 "$ROOT/apps/penstatus/GbosPenStatus.apk" "$D/priv-app/GbosPenStatus/GbosPenStatus.apk"
    install -m 644 "$ROOT/apps/linuxwin/GbosLinuxWindows.apk" "$D/priv-app/GbosLinuxWindows/GbosLinuxWindows.apk"
    # Terminale verde di Google (nell'APEX com.android.virt, firmato: non si toglie da lì): non installato per nessun
    # utente (do-not-install-in vince su install-in dell'APEX); gbos-ota lo disattiva comunque come ripiego
    install -D -m 644 "$ROOT/scripts/update/etc/gbos-no-google-terminal.xml" "$D/etc/sysconfig/gbos-no-google-terminal.xml"
    # Termux:X11 non serve più: le app Linux usano le finestre separate (app com.gbos.linuxwindows, sempre nella ROM)
    rm -rf "$D/app/TermuxX11"
    ! grep -rl "com.termux.x11" "$D/etc" 2>/dev/null | grep -q . || { echo "riferimenti a Termux:X11 in etc"; grep -rl com.termux.x11 "$D/etc"; exit 1; } ;;
esac
