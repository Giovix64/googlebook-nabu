#!/usr/bin/env bash
# v1.0.1 (stabile): la 1.0 + app store Linux dopo il setup (gbos-linux "store", gbos-ota lo inoltra e lo dichiara
# in files/ota/linux_features; Bentornato e Settings for tablet > Linux lo propongono), Device helper 2.6.2;
# GPU nelle app Linux (LIBGL_KOPPER_DRI2: zink/Turnip), touch vero (Xorg + gbos-touchdev, app finestre 1.1),
# Terminale di Google disattivato.
# Uso: GBOS_REPACK_DIR=work/build-1.0.1.r1 PARTS="vendor system_ext product" bash scripts/release/patch_release.sh \
#        release/googlebook-nabu-v1.0 googlebook-nabu-v1.0.1 scripts/release/hooks/v1.0.1.sh
set -euo pipefail
D=$1
H=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$H/../../.." && pwd)
export GBOS_VER=${GBOS_VER:-1.0.1}   # 1.0.1NT per il canale Non testato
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
    install -m 644 "$ROOT/apps/linuxwin/GbosLinuxWindows.apk" "$D/priv-app/GbosLinuxWindows/GbosLinuxWindows.apk" ;;
esac
