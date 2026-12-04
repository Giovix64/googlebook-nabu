#!/usr/bin/env bash
# v0.1.3: aggiornamento dal tablet (OTA firmato con la chiave del progetto) + tutto della v0.1.2.
# Uso: PARTS="vendor system system_ext" scripts/release/patch_release.sh <release v0.1.1> googlebook-nabu-v0.1.3 $0
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../../.." && pwd); D=$1
case $2 in
  vendor)
    sed -i '/^ro.vendor.gbos.version=/d' "$D/build.prop"; echo "ro.vendor.gbos.version=0.1.3" >> "$D/build.prop"
    install -m 755 "$ROOT/scripts/pen/gbos-torch.sh" "$D/bin/gbos-torch.sh"
    bash "$ROOT/scripts/update/install_ota.sh" "$D" ;;
  system)
    C=$D/system/etc/security/otacerts.zip; [ -f "$C" ] || C=$D/etc/security/otacerts.zip
    bash "$ROOT/scripts/update/otacerts.sh" "$C"; chmod 644 "$C" ;;
  system_ext)
    install -m 644 "$ROOT/apps/penstatus/GbosPenStatus.apk" "$D/app/GbosPenStatus/GbosPenStatus.apk" ;;
esac
