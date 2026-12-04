#!/usr/bin/env bash
# v0.4.8 (diagnostica: Turnip che registra il handle minigbm dei buffer YUV): Turnip con patches/mesa/0002 (disposizione dei piani YUV letta dal handle di minigbm: SurfaceFlinger non va
# più in abort con i buffer YV12 dei decoder software, es. YouTube Music), gbos-ota con errore se il download non
# parte entro 60 s, app 2.0.8.
# Uso: PARTS="vendor system_ext product" scripts/release/patch_release.sh release/googlebook-nabu-v0.4.7 googlebook-nabu-v0.4.8 $0
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../../.." && pwd); D=$1
VER=0.4.8
G=CL3B.260622.286.R2
case $2 in
  vendor)
    sed -i '/^ro.vendor.gbos.version=/d' "$D/build.prop"; echo "ro.vendor.gbos.version=$VER" >> "$D/build.prop"
    install -m 644 "$ROOT/work/mesa-build-android/src/freedreno/vulkan/libvulkan_freedreno.so" "$D/lib64/hw/vulkan.turnip.so"
    install -m 755 "$ROOT/scripts/update/gbos-ota.sh" "$D/bin/gbos-ota.sh" ;;
  system_ext)
    install -m 644 "$ROOT/apps/penstatus/GbosPenStatus.apk" "$D/priv-app/GbosPenStatus/GbosPenStatus.apk"
    sed -i '/^ro.build.display.id=/d' "$D/etc/build.prop"
    echo "ro.build.display.id=Googlebook OS $VER · Xiaomi Pad 5 ($G)" >> "$D/etc/build.prop" ;;
  product)
    sed -i '/^ro.build.display.id=/d' "$D/etc/build.prop"
    echo "ro.build.display.id=Googlebook OS $VER · Xiaomi Pad 5 ($G)" >> "$D/etc/build.prop" ;;
esac
