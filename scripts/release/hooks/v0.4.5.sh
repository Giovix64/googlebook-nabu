#!/usr/bin/env bash
# v0.4.5: tutti e 4 gli speaker davvero (snd-soc-sm8150.ko con DSP_A su tutti gli ampli, sinistra slot 6, destra
# slot 2: patches/kernel/0045, verificato a orecchio), app 2.0.7.
# Uso: VB_DROP="+lib/modules/snd-soc-sm8150.ko=work/audio-fix/snd-soc-sm8150.ko" PARTS="vendor system_ext product" \
#        scripts/release/patch_release.sh release/googlebook-nabu-v0.4.4 googlebook-nabu-v0.4.5 $0
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../../.." && pwd); D=$1
VER=0.4.5
G=CL3B.260622.286.R2
case $2 in
  vendor)
    sed -i '/^ro.vendor.gbos.version=/d' "$D/build.prop"; echo "ro.vendor.gbos.version=$VER" >> "$D/build.prop" ;;
  system_ext)
    install -m 644 "$ROOT/apps/penstatus/GbosPenStatus.apk" "$D/priv-app/GbosPenStatus/GbosPenStatus.apk"
    sed -i '/^ro.build.display.id=/d' "$D/etc/build.prop"
    echo "ro.build.display.id=Googlebook OS $VER · Xiaomi Pad 5 ($G)" >> "$D/etc/build.prop" ;;
  product)
    sed -i '/^ro.build.display.id=/d' "$D/etc/build.prop"
    echo "ro.build.display.id=Googlebook OS $VER · Xiaomi Pad 5 ($G)" >> "$D/etc/build.prop" ;;
esac
