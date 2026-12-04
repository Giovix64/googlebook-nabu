#!/usr/bin/env bash
# v0.2.4: Bluetooth, seconda parte. gki.modprobe (system_dlkm_modprobe.sh di Qualcomm) carica tutti i moduli
# di system_dlkm tranne quelli in /vendor_dlkm/lib/modules/system_dlkm.modules.blocklist: hci_uart va lì,
# così lo carica solo gbos-btbridge (che si aggancia al chip senza farlo spegnere).
# Uso: PARTS="vendor vendor_dlkm" scripts/release/patch_release.sh <release v0.2.3> googlebook-nabu-v0.2.4 $0
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../../.." && pwd); D=$1
case $2 in
  vendor)
    sed -i '/^ro.vendor.gbos.version=/d' "$D/build.prop"; echo "ro.vendor.gbos.version=0.2.4" >> "$D/build.prop"
    bash "$ROOT/scripts/update/install_ota.sh" "$D" ;;
  vendor_dlkm)
    B=$D/lib/modules/system_dlkm.modules.blocklist
    grep -qx "blocklist hci_uart" "$B" 2>/dev/null || echo "blocklist hci_uart" >> "$B"
    chmod 644 "$B" ;;
esac
