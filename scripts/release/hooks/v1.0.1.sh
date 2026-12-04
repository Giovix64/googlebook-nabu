#!/usr/bin/env bash
# v1.0.1 (stabile): la 1.0 + app store Linux dopo il setup (gbos-linux "store", gbos-ota lo inoltra e lo dichiara
# in files/ota/linux_features; Bentornato e Settings for tablet > Linux lo propongono), Device helper 2.6.2.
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
    install -m 755 "$ROOT/scripts/update/gbos-ota.sh" "$D/bin/gbos-ota.sh" ;;
  system_ext)
    install -m 644 "$ROOT/apps/penstatus/GbosPenStatus.apk" "$D/priv-app/GbosPenStatus/GbosPenStatus.apk" ;;
esac
