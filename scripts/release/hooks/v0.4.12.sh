#!/usr/bin/env bash
# v0.4.12: luminosità con curva x^0.6 nel driver KTZ8866 (patches/kernel/0046): la barra di Android usa già una
# curva gamma e con il driver lineare quasi tutta la variazione stava nell'ultimo terzo. Modulo in vendor_boot.
# Pubblicata SOLO come pacchetto completo (prova di un download pesante con l'updater della 0.4.11). App 2.2.1.
# Uso: VB_DROP="+lib/modules/ktz8866.ko=work/brightness-fix/ktz8866.ko" PARTS="vendor system_ext product" \
#        scripts/release/patch_release.sh release/googlebook-nabu-v0.4.11 googlebook-nabu-v0.4.12 $0
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../../.." && pwd); D=$1
VER=0.4.12
G=CL3B.260622.286.R2
case $2 in
  vendor)
    sed -i '/^ro.vendor.gbos.version=/d' "$D/build.prop"; echo "ro.vendor.gbos.version=$VER" >> "$D/build.prop"
    install -m 755 "$ROOT/scripts/update/gbos-ota.sh" "$D/bin/gbos-ota.sh" ;;
  system_ext)
    install -m 644 "$ROOT/apps/penstatus/GbosPenStatus.apk" "$D/priv-app/GbosPenStatus/GbosPenStatus.apk"
    sed -i '/^ro.build.display.id=/d' "$D/etc/build.prop"
    echo "ro.build.display.id=Googlebook OS $VER · Xiaomi Pad 5 ($G)" >> "$D/etc/build.prop" ;;
  product)
    sed -i '/^ro.build.display.id=/d' "$D/etc/build.prop"
    echo "ro.build.display.id=Googlebook OS $VER · Xiaomi Pad 5 ($G)" >> "$D/etc/build.prop" ;;
esac
