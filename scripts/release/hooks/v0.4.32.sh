#!/usr/bin/env bash
# v0.4.32: RITIRO della 0.4.31 (MDSS GDSC senza HW_CTRL rompeva la riaccensione del pannello: dcs -22, schermo nero).
#  Torna il dispcc-sm8250.ko originale (quello della 0.4.30, estratto dalla sua vendor_boot). Il panico SError ai
#  registri del display resta aperto. Resto come la 0.4.30 (cpu-cfg nel DT, registro del kernel, standby leggero).
# Uso: VB_DROP="+lib/modules/dispcc-sm8250.ko=work/display-fix/0.4.32/dispcc-sm8250.ko" PARTS="vendor system_ext product" \
#        scripts/release/patch_release.sh release/googlebook-nabu-v0.4.31NT googlebook-nabu-v0.4.32NT $0
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../../.." && pwd); D=$1
VER=${GBOS_VER:-0.4.32NT}
G=CL3B.260622.286.R2
case $2 in
  vendor)
    sed -i '/^ro.vendor.gbos.version=/d' "$D/build.prop"; echo "ro.vendor.gbos.version=$VER" >> "$D/build.prop"
    true ;;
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
