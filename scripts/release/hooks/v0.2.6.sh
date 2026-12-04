#!/usr/bin/env bash
# v0.2.6: Wi-Fi 5 GHz, seconda parte. cfg80211 cerca regulatory.db a 1,7 s, quando /vendor non è montato: senza
# database la richiesta "IT" del driver (a ~45 s) fallisce e il chip resta sulle regole di riserva di ath
# (5 GHz in solo ascolto, canali 100-140 spenti). Il database va nel ramdisk di vendor_boot (lib/firmware),
# dove il kernel lo trova subito (VB_DROP con le voci "+").
# Uso: VB_DROP="+lib/firmware/regulatory.db=work/regdb/regulatory.db +lib/firmware/regulatory.db.p7s=work/regdb/regulatory.db.p7s" \
#      PARTS=vendor scripts/release/patch_release.sh <release v0.2.5> googlebook-nabu-v0.2.6 $0
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../../.." && pwd); D=$1
case $2 in
  vendor)
    sed -i '/^ro.vendor.gbos.version=/d' "$D/build.prop"; echo "ro.vendor.gbos.version=0.2.6" >> "$D/build.prop"
    bash "$ROOT/scripts/update/install_ota.sh" "$D" ;;
esac
