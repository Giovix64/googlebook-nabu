#!/usr/bin/env bash
# v0.4.25: altoparlanti di nuovo funzionanti (muti dalla 0.4.21).
#  - SLIMbus (patches/kernel/0057, modulo in vendor_boot): la 0051 bloccava il primo messaggio dell'accensione del
#    controller (capability, con lo stato ancora DOWN) -> codec WCD934x senza indirizzo, scheda audio mai creata,
#    nemmeno dopo il riavvio di riserva dell'ADSP. Ora blocco solo durante il riavvio dell'ADSP; se il servizio QMI
#    arriva dopo 30 s l'accensione riparte da sola.
#  - gbos-dsp-start.sh: tqftpserv e rmtfs avviati PRIMA dei DSP. L'ADSP partito prima di tqftpserv non pubblicava
#    mai il servizio SLIMbus (e non rispondeva a sysmon).
# Uso: VB_DROP="+lib/modules/slim-qcom-ngd-ctrl.ko=work/camera/slim-qcom-ngd-ctrl.ko \
#        +lib/modules/6.12.81-android16-6-g2bc1fb49dca3-ab16594713-4k/slim-qcom-ngd-ctrl.ko=work/camera/slim-qcom-ngd-ctrl.ko" \
#      PARTS="vendor system_ext product" scripts/release/patch_release.sh \
#        release/googlebook-nabu-v0.4.24 googlebook-nabu-v0.4.25 $0
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../../.." && pwd); D=$1
VER=0.4.25
G=CL3B.260622.286.R2
case $2 in
  vendor)
    sed -i '/^ro.vendor.gbos.version=/d' "$D/build.prop"; echo "ro.vendor.gbos.version=$VER" >> "$D/build.prop"
    install -m 755 "$ROOT/scripts/dsp/gbos-dsp-start.sh" "$D/bin/gbos-dsp-start.sh"
    install -m 755 "$ROOT/scripts/audio/gbos-audio-route.sh" "$D/bin/gbos-audio-route.sh" ;;
  system_ext)
    sed -i '/^ro.build.display.id=/d' "$D/etc/build.prop"
    echo "ro.build.display.id=Googlebook OS $VER · Xiaomi Pad 5 ($G)" >> "$D/etc/build.prop"
    sed -i -E "s|^(ro.system_ext.build.fingerprint=[^:]+:[^/]+/[^/]+/[0-9]+)[^:]*:|\\1.gbos$VER:|" "$D/etc/build.prop"
    grep -q "^ro.system_ext.build.fingerprint=.*\.gbos$VER:" "$D/etc/build.prop" || { echo "impronta non cambiata"; exit 1; } ;;
  product)
    sed -i '/^ro.build.display.id=/d' "$D/etc/build.prop"
    echo "ro.build.display.id=Googlebook OS $VER · Xiaomi Pad 5 ($G)" >> "$D/etc/build.prop" ;;
esac
