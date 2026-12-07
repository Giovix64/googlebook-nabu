#!/usr/bin/env bash
# v1.0.14 (7/12):
#   - Device helper 2.6.7: se un incrementale si ferma per la rete, il tentativo dopo resta incrementale (prima ogni
#     errore faceva scaricare il pacchetto completo da 2,9 GB); completo solo se l'installazione fallisce davvero.
#   - gbos-ota: con il root attivo, durante l'OTA rimette il boot originale (altrimenti ogni incrementale falliva per
#     "source hash mismatch"), poi lo riapplica (slot nuovo con root_boot_check, o subito se l'OTA fallisce).
# Base 1.0.13NT (boot/vendor_boot invariati; boot-root.img nel vendor già della stessa versione):
#   GBOS_VER=1.0.14NT PARTS="vendor system_ext product" bash scripts/release/patch_release.sh \
#     release/googlebook-nabu-v1.0.13NT googlebook-nabu-v1.0.14NT scripts/release/hooks/v1.0.14.sh
set -euo pipefail
D=$1
H=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$H/../../.." && pwd)
export GBOS_VER=${GBOS_VER:-1.0.14NT}
bash "$H/version.sh" "$@"
case $2 in
  vendor)
    install -m 755 "$ROOT/scripts/update/gbos-ota.sh" "$D/bin/gbos-ota.sh"
    grep -q 'root_was' "$D/bin/gbos-ota.sh" || { echo "gbos-ota senza boot originale durante l'OTA"; exit 1; }
    grep -q '^cm_check()' "$D/bin/gbos-ota.sh" || { echo "gbos-ota senza cm_check"; exit 1; }
    [ -s "$D/etc/gbos-root/boot-root.img" ] || { echo "manca boot-root.img"; exit 1; } ;;
  system_ext)
    install -m 644 "$ROOT/apps/penstatus/GbosPenStatus.apk" "$D/priv-app/GbosPenStatus/GbosPenStatus.apk" ;;
esac
