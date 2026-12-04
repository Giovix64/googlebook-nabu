#!/usr/bin/env bash
# v0.2.5: Wi-Fi 5 GHz. I dati di calibrazione generici di ath10k (board-2.bin, voce qmi-board-id=ff) hanno
# il dominio "mondiale" 0x406C: il driver ath tiene tutti i 5 GHz in solo ascolto e ignora il paese, quindi
# niente ricerca attiva (reti nascoste/unificate 2,4+5 GHz). Voce in più per il nostro chip
# (qmi-board-id=ff,qmi-chip-id=4320) con dominio "paese Italia" (scripts/wifi/board_country.py).
# Uso: PARTS=vendor scripts/release/patch_release.sh <release v0.2.4> googlebook-nabu-v0.2.5 $0
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../../.." && pwd); D=$1
case $2 in
  vendor)
    sed -i '/^ro.vendor.gbos.version=/d' "$D/build.prop"; echo "ro.vendor.gbos.version=0.2.5" >> "$D/build.prop"
    B=$D/firmware/ath10k/WCN3990/hw1.0/board-2.bin
    python3 -I "$ROOT/scripts/wifi/board_country.py" "$B" "$B.new" && mv "$B.new" "$B"; chmod 644 "$B"
    bash "$ROOT/scripts/update/install_ota.sh" "$D" ;;
esac
