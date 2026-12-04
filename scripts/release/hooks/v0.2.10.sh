#!/usr/bin/env bash
# v0.2.10: Wi-Fi veloce, overlay anche con config_wifiSaeUpgradeOffloadEnabled=false (con l offload il supplicant sceglieva SAE).
# overlay statico del modulo Wi-Fi (apps/wifioverlay): config_wifiSaeUpgradeEnabled=false, il tablet usa WPA2.
# Uso: PARTS=vendor scripts/release/patch_release.sh <release v0.2.9> googlebook-nabu-v0.2.10 $0
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../../.." && pwd); D=$1
case $2 in
  vendor)
    sed -i '/^ro.vendor.gbos.version=/d' "$D/build.prop"; echo "ro.vendor.gbos.version=0.2.10" >> "$D/build.prop"
    install -m 644 "$ROOT/apps/wifioverlay/GbosWifiOverlay.apk" "$D/overlay/GbosWifiOverlay.apk"
    bash "$ROOT/scripts/update/install_ota.sh" "$D" ;;
esac
