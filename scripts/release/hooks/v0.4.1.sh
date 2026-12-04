#!/usr/bin/env bash
# v0.4.1: speaker più forti (digitale 0 dB, analogico 10 dB) e riavvio dell'HAL audio/audioserver quando la scheda
# arriva (~3 minuti dopo l'avvio: prima le app restavano mute), app 2.0.3 con il changelog.
# Uso: PARTS="vendor system_ext product" scripts/release/patch_release.sh release/googlebook-nabu-v0.4.0 googlebook-nabu-v0.4.1 $0
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../../.." && pwd); D=$1
VER=0.4.1
G=CL3B.260622.286.R2
case $2 in
  vendor)
    sed -i '/^ro.vendor.gbos.version=/d' "$D/build.prop"; echo "ro.vendor.gbos.version=$VER" >> "$D/build.prop"
    install -m 755 "$ROOT/scripts/audio/gbos-audio-route.sh" "$D/bin/gbos-audio-route.sh" ;;
  system_ext)
    install -m 644 "$ROOT/apps/penstatus/GbosPenStatus.apk" "$D/priv-app/GbosPenStatus/GbosPenStatus.apk"
    sed -i '/^ro.build.display.id=/d' "$D/etc/build.prop"
    echo "ro.build.display.id=Googlebook OS $VER · Xiaomi Pad 5 ($G)" >> "$D/etc/build.prop" ;;
  product)
    sed -i '/^ro.build.display.id=/d' "$D/etc/build.prop"
    echo "ro.build.display.id=Googlebook OS $VER · Xiaomi Pad 5 ($G)" >> "$D/etc/build.prop" ;;
esac
