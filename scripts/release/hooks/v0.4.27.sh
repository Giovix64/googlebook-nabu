#!/usr/bin/env bash
# v0.4.27: reset allo spegnimento/riaccensione dello schermo con l'audio attivo (patches/kernel/0059).
#  Il SoundWire del WCD934x (registri e clock via SLIMbus) non aveva callback di sospensione di sistema: restava attivo
#  con l'autosuspend di 3 s pendente mentre il controller SLIMbus veniva sospeso (l'ADSP spegne il bus); l'autosuspend
#  tardivo o l'interrupt di risveglio parlavano all'hardware spento, perché slim_do_transfer ignorava l'errore del
#  runtime PM. Ora soundwire-qcom ha pm_runtime_force_suspend/resume (+ upstream 6c067677192f) e slimbus rifiuta i
#  trasferimenti con -EACCES. Moduli in vendor_boot (lib/modules/; quelli nella cartella della versione sono link).
#  Device helper 2.4.1 (ritorno a un canale più stabile con versione più vecchia).
# Uso: VB_DROP="+lib/modules/slimbus.ko=work/audio-fix/0.4.27/slimbus.ko \
#        +lib/modules/soundwire-qcom.ko=work/audio-fix/0.4.27/soundwire-qcom.ko" \
#      PARTS="vendor system_ext product" scripts/release/patch_release.sh \
#        release/googlebook-nabu-v0.4.26NT googlebook-nabu-v0.4.27NT $0
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../../.." && pwd); D=$1
VER=${GBOS_VER:-0.4.27NT}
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
