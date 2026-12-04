#!/usr/bin/env bash
# v0.4.4: tutti e 4 gli speaker (snd-soc-sm8150.ko: I2S su tutti gli ampli, slot 2/6, patches/kernel/0044, via
# VB_DROP), volume impostato dopo il DSP, aggiornamenti interrotti annullati all'avvio, chiave adb del PC di
# sviluppo in /product/etc/security/adb_keys (/adb_keys del ramdisk non è visibile dopo l'avvio), app 2.0.6.
# Uso: VB_DROP="+lib/modules/snd-soc-sm8150.ko=work/audio-fix/snd-soc-sm8150.ko" PARTS="vendor system_ext product" \
#        scripts/release/patch_release.sh release/googlebook-nabu-v0.4.3 googlebook-nabu-v0.4.4 $0
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../../.." && pwd); D=$1
VER=0.4.4
G=CL3B.260622.286.R2
case $2 in
  vendor)
    sed -i '/^ro.vendor.gbos.version=/d' "$D/build.prop"; echo "ro.vendor.gbos.version=$VER" >> "$D/build.prop"
    install -m 755 "$ROOT/scripts/update/gbos-ota.sh" "$D/bin/gbos-ota.sh"
    install -m 755 "$ROOT/scripts/audio/gbos-audio-route.sh" "$D/bin/gbos-audio-route.sh" ;;
  system_ext)
    install -m 644 "$ROOT/apps/penstatus/GbosPenStatus.apk" "$D/priv-app/GbosPenStatus/GbosPenStatus.apk"
    sed -i '/^ro.build.display.id=/d' "$D/etc/build.prop"
    echo "ro.build.display.id=Googlebook OS $VER · Xiaomi Pad 5 ($G)" >> "$D/etc/build.prop" ;;
  product)
    mkdir -p "$D/etc/security"
    install -m 644 "$HOME/.android/adbkey.pub" "$D/etc/security/adb_keys"
    sed -i '/^ro.build.display.id=/d' "$D/etc/build.prop"
    echo "ro.build.display.id=Googlebook OS $VER · Xiaomi Pad 5 ($G)" >> "$D/etc/build.prop" ;;
esac
