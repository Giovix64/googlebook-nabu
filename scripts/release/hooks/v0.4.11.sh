#!/usr/bin/env bash
# v0.4.11: aggiornamenti dal tablet affidabili. gbos-ota segue update_engine dal suo log (fine/esito) e dai byte
# scaricati, non più da prefs/update-state-next-operation (resta sempre, anche "-1": app bloccata su "downloading");
# download fermo 2 minuti o caduto -> ripreso fino a 8 volte dal punto raggiunto; cmd con timeout. App 2.2.0:
# incrementale fallito solo per quella versione (prima: sempre il pacchetto completo), attesa del servizio 60 s,
# più pacchetti incrementali in latest.json ("incrementals"). Include la 0.4.10 (Wi-Fi band steering).
# Uso: PARTS="vendor system_ext product" scripts/release/patch_release.sh release/googlebook-nabu-v0.4.10 googlebook-nabu-v0.4.11 $0
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../../.." && pwd); D=$1
VER=0.4.11
G=CL3B.260622.286.R2
case $2 in
  vendor)
    sed -i '/^ro.vendor.gbos.version=/d' "$D/build.prop"; echo "ro.vendor.gbos.version=$VER" >> "$D/build.prop"
    install -m 755 "$ROOT/scripts/update/gbos-ota.sh" "$D/bin/gbos-ota.sh" ;;
  system_ext)
    install -m 644 "$ROOT/apps/penstatus/GbosPenStatus.apk" "$D/priv-app/GbosPenStatus/GbosPenStatus.apk"
    sed -i '/^ro.build.display.id=/d' "$D/etc/build.prop"
    echo "ro.build.display.id=Googlebook OS $VER · Xiaomi Pad 5 ($G)" >> "$D/etc/build.prop" ;;
  product)
    sed -i '/^ro.build.display.id=/d' "$D/etc/build.prop"
    echo "ro.build.display.id=Googlebook OS $VER · Xiaomi Pad 5 ($G)" >> "$D/etc/build.prop" ;;
esac
