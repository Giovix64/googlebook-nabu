#!/usr/bin/env bash
# v0.4.22: reset/schermo nero al risveglio corretto. gbos-uvcd teneva sempre aperta libcamera: la pipeline teneva aperti
# il nodo video di CAMSS e i sottodispositivi, CAMSS teneva accesi VFE/CSID, i clock e TITAN_TOP anche senza stream;
# in sospensione profonda il bus multimediale si spegneva sotto un blocco alimentato e al risveglio
# dpu_encoder_frame_done_timeout (schermo nero) o reset del SoC. Trovato per esclusione: solo camcc ok, camcc+camss
# reset. Ora libcamera (CameraManager) è aperta solo mentre una fotocamera è in uso: a riposo CAMSS suspended, GDSC off.
# Base 0.4.21 (SLIMbus corretto in vendor_boot). App 2.3.2 (novità per il Bentornato).
# Uso: PARTS="vendor system_ext product" scripts/release/patch_release.sh \
#        release/googlebook-nabu-v0.4.21 googlebook-nabu-v0.4.22 $0
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../../.." && pwd); D=$1
VER=0.4.22
G=CL3B.260622.286.R2
case $2 in
  vendor)
    sed -i '/^ro.vendor.gbos.version=/d' "$D/build.prop"; echo "ro.vendor.gbos.version=$VER" >> "$D/build.prop"
    install -m 755 "$ROOT/work/camera/libcamera/gbos-uvcd" "$D/bin/gbos-uvcd"
    grep -q "libcamera chiusa" "$D/bin/gbos-uvcd" || { echo "gbos-uvcd vecchio"; exit 1; } ;;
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
