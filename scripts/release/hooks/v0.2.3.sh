#!/usr/bin/env bash
# v0.2.3: Bluetooth. Il WCN3991 non si riaccende dopo uno spegnimento: hci_uart esce dal primo stadio
# (VB_DROP) e lo carica gbos-btbridge, che si aggancia al chip appena inizializzato senza farlo spegnere.
# Uso: VB_DROP=hci_uart.ko PARTS=vendor scripts/release/patch_release.sh <release v0.2.2> googlebook-nabu-v0.2.3 $0
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../../.." && pwd); D=$1
case $2 in
  vendor)
    sed -i '/^ro.vendor.gbos.version=/d' "$D/build.prop"; echo "ro.vendor.gbos.version=0.2.3" >> "$D/build.prop"
    aarch64-linux-gnu-gcc -static -O2 -o "$D/bin/gbos-btbridge" "$ROOT/scripts/bt/gbos-btbridge.c" 2>&1 | grep -v "warning: Using" || true
    chmod 755 "$D/bin/gbos-btbridge"
    sed -i 's|^service gbos_btbridge /vendor/bin/gbos-btbridge 0 /dev/gbos_bt$|service gbos_btbridge /vendor/bin/gbos-btbridge 0 /dev/gbos_bt /system/lib/modules/hci_uart.ko|' "$D/etc/init/gbos-bt.rc"
    grep -q "hci_uart.ko" "$D/etc/init/gbos-bt.rc" || { echo "gbos-bt.rc non aggiornato"; exit 1; }
    bash "$ROOT/scripts/update/install_ota.sh" "$D" ;;
esac
