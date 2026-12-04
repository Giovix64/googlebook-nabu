#!/usr/bin/env bash
# v0.2.7: Wi-Fi 5 GHz, terza parte. gbos-wifi-country impostava il paese a ~31 s (alla lingua salvata), prima
# della registrazione del driver Wi-Fi (~43 s): il kernel univa le regole e i 5 GHz restavano in solo ascolto.
# Ora aspetta la scheda Wi-Fi e, se la lingua è italiana, non fa niente (il chip chiede già IT).
# Uso: PARTS=vendor scripts/release/patch_release.sh <release v0.2.6> googlebook-nabu-v0.2.7 $0
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../../.." && pwd); D=$1
case $2 in
  vendor)
    sed -i '/^ro.vendor.gbos.version=/d' "$D/build.prop"; echo "ro.vendor.gbos.version=0.2.7" >> "$D/build.prop"
    bash "$ROOT/scripts/wifi/install_wifi_country.sh" "$D"
    bash "$ROOT/scripts/update/install_ota.sh" "$D" ;;
esac
