#!/usr/bin/env bash
# v0.4.23: reset casuali corretti nel device tree della fotocamera (sm8150-xiaomi-nabu-camera.dtsi):
#  - camcc con il solo dominio MMCX: con MMCX + MX il GKI 6.12 non collegava i GDSC della camera a MMCX
#    (gdsc_register lo fa solo con dev->pm_domain); TITAN_TOP orfano, acceso con MMCX giù -> reset del SoC;
#  - camera_vdig_1p2 senza regulator-always-on (ripiego di diagnostica del progetto originale): la DVDD dei sensori
#    restava accesa da sola con il resto della camera spento.
# Provato: 0.4.22 + questo DTB, 1 h 30 di uso con sospensioni profonde senza reset (prima si resettava a ogni standby).
# Resto della 0.4.22 (gbos-uvcd che chiude libcamera a riposo, SLIMbus corretto, setup, Bentornato). App 2.3.3.
# Riserva senza fotocamera: release/googlebook-nabu-v0.4.23-nocam (DTB 0.4.17, niente gbos-camera.rc).
# Uso: VB_DTB=work/camera/sm8150-xiaomi-nabu.dtb PARTS="vendor system_ext product" \
#        scripts/release/patch_release.sh release/googlebook-nabu-v0.4.22 googlebook-nabu-v0.4.23 $0
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../../.." && pwd); D=$1
VER=0.4.23
G=CL3B.260622.286.R2
case $2 in
  vendor)
    sed -i '/^ro.vendor.gbos.version=/d' "$D/build.prop"; echo "ro.vendor.gbos.version=$VER" >> "$D/build.prop" ;;
  system_ext)
    install -m 644 "$ROOT/apps/penstatus/GbosPenStatus.apk" "$D/priv-app/GbosPenStatus/GbosPenStatus.apk"
    sed -i '/^ro.build.display.id=/d' "$D/etc/build.prop"
    echo "ro.build.display.id=Googlebook OS $VER · Xiaomi Pad 5 ($G)" >> "$D/etc/build.prop"
    sed -i -E "s|^(ro.system_ext.build.fingerprint=[^:]+:[^/]+/[^/]+/[0-9]+)[^:]*:|\\1.gbos$VER:|" "$D/etc/build.prop"
    grep -q "^ro.system_ext.build.fingerprint=.*\.gbos$VER:" "$D/etc/build.prop" || { echo "impronta non cambiata"; exit 1; } ;;
  product)
    sed -i '/^ro.build.display.id=/d' "$D/etc/build.prop"
    echo "ro.build.display.id=Googlebook OS $VER · Xiaomi Pad 5 ($G)" >> "$D/etc/build.prop" ;;
esac
