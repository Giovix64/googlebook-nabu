#!/usr/bin/env bash
# v0.4.21: audio e stabilità. SLIMbus corretto nel kernel (patches/kernel/0051, modulo slim-qcom-ngd-ctrl.ko nel
# ramdisk di vendor_boot, nei due percorsi lib/modules e lib/modules/<versione>):
#  - il controller aspetta il servizio QMI dell'ADSP fino a 30 s (era 1 s: all'avvio rinunciava e la scheda audio
#    non arrivava, da qui i riavvii dell'ADSP dallo spazio utente);
#  - niente deadlock durante un riavvio dell'ADSP (tx_lock non più tenuto mentre si spegne il codec: con il lock
#    globale dei clock preso da SoundWire il sistema si bloccava, /data compresa);
#  - con il controller giù le trasmissioni rinunciano subito.
# Sospetto anche per il reset in sospensione della 0.4.20 (riavvii dell'ADSP a metà accensione del codec).
# gbos-audio-route.sh: riavvio di riserva solo dopo 3 minuti senza scheda, al massimo 2 volte.
# Uso: VB_DROP="+lib/modules/slim-qcom-ngd-ctrl.ko=work/camera/slim-qcom-ngd-ctrl.ko \
#        +lib/modules/6.12.81-android16-6-g2bc1fb49dca3-ab16594713-4k/slim-qcom-ngd-ctrl.ko=work/camera/slim-qcom-ngd-ctrl.ko" \
#        PARTS="vendor system_ext product" scripts/release/patch_release.sh \
#        release/googlebook-nabu-v0.4.20 googlebook-nabu-v0.4.21 $0
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../../.." && pwd); D=$1
VER=0.4.21
G=CL3B.260622.286.R2
case $2 in
  vendor)
    sed -i '/^ro.vendor.gbos.version=/d' "$D/build.prop"; echo "ro.vendor.gbos.version=$VER" >> "$D/build.prop"
    install -m 755 "$ROOT/scripts/audio/gbos-audio-route.sh" "$D/bin/gbos-audio-route.sh"
    grep -q 'restarted -lt 2' "$D/bin/gbos-audio-route.sh" || { echo "script audio vecchio"; exit 1; } ;;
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
