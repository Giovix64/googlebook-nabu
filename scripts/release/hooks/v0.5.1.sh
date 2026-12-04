#!/usr/bin/env bash
# v0.5.1NT: finestre separate per le app Linux (Xvfb + gbos-wm in Debian, LinuxWm/LinuxWindowActivity nel Device
# helper), posti stabili del launcher, Device helper 2.5.3.
# gbos-wm: binario per Debian 13 arm64 (librerie X di Debian), compilato nel contenitore Debian del tablet:
#   gcc -O2 -Wall -o gbos-wm scripts/linux/gbos-wm/gbos-wm.c -lX11 -lXtst -lXdamage -lXfixes
#   copiato in work/linux/gbos-wm/gbos-wm
# Uso: GBOS_DEVICE_HELPER_APK=apps/penstatus/GbosPenStatus.apk GBOS_REPACK_DIR=$(mktemp -d work/build-0.5.1NT.XXXX) \
#      PARTS="vendor system_ext product" bash scripts/release/patch_release.sh release/googlebook-nabu-v0.5NT \
#      googlebook-nabu-v0.5.1NT scripts/release/hooks/v0.5.1.sh
set -euo pipefail
D=$1
H=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$H/../../.." && pwd)
export GBOS_VER=0.5.1NT
bash "$H/version.sh" "$@"
case $2 in
  vendor)
    install -m 755 "$ROOT/scripts/linux/gbos-linux.sh" "$D/bin/gbos-linux.sh"
    W=$ROOT/work/linux/gbos-wm/gbos-wm
    file "$W" | grep -q "ARM aarch64" || { echo "manca $W (aarch64)"; exit 1; }
    install -m 755 "$W" "$D/etc/gbos-linux/gbos-wm" ;;
  system_ext)
    install -m 644 "${GBOS_DEVICE_HELPER_APK:?}" "$D/priv-app/GbosPenStatus/GbosPenStatus.apk" ;;
esac
