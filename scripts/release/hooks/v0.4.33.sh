#!/usr/bin/env bash
# v0.4.33: display IDENTICO alla 0.4.25. Dalla 0.4.28 (msm.ko con il voto MMCX mantenuto/ripristinato, patch 0060) e
#  dalla 0.4.30 (cpu-cfg nel DT, 0061) i riavvii a schermo spento/acceso sono diventati frequenti, mentre sulla 0.4.25
#  erano rari: entrambe annullate (revert nel sorgente). msm.ko estratto dalla vendor_boot della 0.4.25, DTB =
#  work/camera/sm8150-xiaomi-nabu.dtb (quello della 0.4.23-0.4.29). Restano: standby leggero, registro del kernel,
#  CCI, camss, gbos-slot, canali, app 2.4.2. Anche slimbus/soundwire-qcom della 0.4.25: vendor_boot IDENTICA alla 0.4.25.
# Uso: VB_DROP="+lib/modules/msm.ko=work/display-fix/0.4.33/msm.ko +lib/modules/slimbus.ko=work/display-fix/0.4.33/slimbus.ko +lib/modules/soundwire-qcom.ko=work/display-fix/0.4.33/soundwire-qcom.ko" VB_DTB=work/camera/sm8150-xiaomi-nabu.dtb \
#      PARTS="vendor system_ext product" scripts/release/patch_release.sh \
#        release/googlebook-nabu-v0.4.32NT googlebook-nabu-v0.4.33NT $0
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../../.." && pwd); D=$1
VER=${GBOS_VER:-0.4.33NT}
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
