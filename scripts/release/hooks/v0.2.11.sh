#!/usr/bin/env bash
# v0.2.11: Wi-Fi veloce. La causa era la PMF facoltativa (pmf=1): con pmf=0 il Pad 5 torna a ~190+ Mbit/s.
# Uso: PARTS=vendor scripts/release/patch_release.sh <release v0.2.10> googlebook-nabu-v0.2.11 $0
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../../.." && pwd); D=$1
case $2 in
  vendor)
    sed -i '/^ro.vendor.gbos.version=/d' "$D/build.prop"; echo "ro.vendor.gbos.version=0.2.11" >> "$D/build.prop"
    bash "$ROOT/scripts/wifi/install_wifi_pmf.sh" "$D"
    bash "$ROOT/scripts/update/install_ota.sh" "$D" ;;
esac
