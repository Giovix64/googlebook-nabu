#!/usr/bin/env bash
# v0.1.2: numero di versione per il controllo aggiornamenti, torcia anche per il nuovo pacchetto,
# app Device helper 1.2 (com.gbos.devicehelper) con il controllo aggiornamenti dalla Storage Box.
# Uso: PARTS="vendor system_ext" scripts/release/patch_release.sh <release v0.1.1> googlebook-nabu-v0.1.2 $0
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../../.." && pwd); D=$1
case $2 in
  vendor)
    sed -i '/^ro.vendor.gbos.version=/d' "$D/build.prop"; echo "ro.vendor.gbos.version=0.1.2" >> "$D/build.prop"
    install -m 755 "$ROOT/scripts/pen/gbos-torch.sh" "$D/bin/gbos-torch.sh" ;;
  system_ext)
    install -m 644 "$ROOT/apps/penstatus/GbosPenStatus.apk" "$D/app/GbosPenStatus/GbosPenStatus.apk" ;;
esac
