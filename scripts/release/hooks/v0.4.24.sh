#!/usr/bin/env bash
# v0.4.24: driver camss corretto (patches/kernel/0053-0056), causa probabile dei reset con la fotocamera.
#  - 0056 "Power pipeline only when streaming" (upstream 164202f68203, perso nell'import camss di nabu): ogni
#    apertura di un nodo /dev/video* di CAMSS accendeva VFE+CSID (GDSC, clock al massimo, reset della CSID).
#    Il provider USB di Google sorveglia /dev con inotify e apre OGNI nodo video (v4l2r querycap) all'avvio e a
#    ogni nodo nuovo (le webcam virtuali): pipeline accesa e spenta di continuo, anche durante la sospensione.
#  - 0053 pad di tutte le linee VFE prima di registrare i nodi video: un'apertura durante la registrazione
#    (inotify del provider) dava un oops in camss_find_sensor col lock di alimentazione del VFE tenuto per sempre.
#  - 0054 camss_find_sensor senza pad -> nessun sensore (difesa).
#  - 0055 CSID che non si accende restituisce il VFE (prima restava acceso per sempre a ogni errore).
# 0053-0055 da pulpoff/linux-nabu (VibeOS), stessi sintomi sullo stesso tablet.
# Uso: PARTS="vendor system_ext product" scripts/release/patch_release.sh \
#        release/googlebook-nabu-v0.4.23 googlebook-nabu-v0.4.24 $0
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../../.." && pwd); D=$1
VER=0.4.24
G=CL3B.260622.286.R2
case $2 in
  vendor)
    sed -i '/^ro.vendor.gbos.version=/d' "$D/build.prop"; echo "ro.vendor.gbos.version=$VER" >> "$D/build.prop"
    M=$D/lib64/gbos-camera/modules/qcom-camss.ko
    [ -f "$M" ] || { echo "qcom-camss.ko assente nel vendor di partenza"; exit 1; }
    install -m 644 "$ROOT/work/camera/qcom-camss.ko" "$M"
    strings "$M" | grep -q video_unprepare_streaming || "$ROOT/work/toolchain/clang-r536225/bin/llvm-nm" "$M" | grep -q video_unprepare_streaming \
      || { echo "qcom-camss.ko senza la correzione"; exit 1; } ;;
  system_ext)
    sed -i '/^ro.build.display.id=/d' "$D/etc/build.prop"
    echo "ro.build.display.id=Googlebook OS $VER · Xiaomi Pad 5 ($G)" >> "$D/etc/build.prop"
    sed -i -E "s|^(ro.system_ext.build.fingerprint=[^:]+:[^/]+/[^/]+/[0-9]+)[^:]*:|\\1.gbos$VER:|" "$D/etc/build.prop"
    grep -q "^ro.system_ext.build.fingerprint=.*\.gbos$VER:" "$D/etc/build.prop" || { echo "impronta non cambiata"; exit 1; } ;;
  product)
    sed -i '/^ro.build.display.id=/d' "$D/etc/build.prop"
    echo "ro.build.display.id=Googlebook OS $VER · Xiaomi Pad 5 ($G)" >> "$D/etc/build.prop" ;;
esac
