#!/usr/bin/env bash
# v0.4.26: reset del tablet allo spegnimento dello schermo (standby) con l'audio di nuovo attivo.
#  - CCI delle fotocamere (patches/kernel/0058, modulo i2c-qcom-cci.ko in /vendor/lib64/gbos-camera/modules):
#    cci_resume riaccendeva e resettava la CCI anche se era spenta con TITAN_TOP giù -> "camnoc_axi stuck at off"
#    al risveglio (pm_test devices) e scritture su hardware senza alimentazione. Ora pm_runtime_force_*.
#  - Resto come la 0.4.25 (SLIMbus corretto, DSP dopo tqftpserv/rmtfs).
#  - gbos-slot: GPT di riserva assente/diversa e voci spostate da Windows 24H2 (dual boot WOA/Linux) gestite.
#  - Device helper 2.4.0: canali di aggiornamento (stable / experimental E / not tested NT) e problemi noti.
# Uso: PARTS="vendor system_ext product" scripts/release/patch_release.sh \
#        release/googlebook-nabu-v0.4.25 googlebook-nabu-v0.4.26NT $0
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../../.." && pwd); D=$1
VER=${GBOS_VER:-0.4.26NT}   # canale dal suffisso: NT non provata, E sperimentale, nessuno stabile
G=CL3B.260622.286.R2
case $2 in
  vendor)
    sed -i '/^ro.vendor.gbos.version=/d' "$D/build.prop"; echo "ro.vendor.gbos.version=$VER" >> "$D/build.prop"
    install -m 755 "$ROOT/scripts/dsp/gbos-dsp-start.sh" "$D/bin/gbos-dsp-start.sh"
    install -m 755 "$ROOT/scripts/audio/gbos-audio-route.sh" "$D/bin/gbos-audio-route.sh"
    install -m 644 "$ROOT/work/camera/i2c-qcom-cci.ko" "$D/lib64/gbos-camera/modules/i2c-qcom-cci.ko"
    # gbos-slot: GPT di riserva assente o diversa non blocca più il cambio di slot (vale la primaria)
    aarch64-linux-gnu-gcc -static -O2 -o "$D/bin/gbos-slot" "$ROOT/scripts/update/gbos-slot.c" 2>&1 | grep -v "warning: Using" || true
    chmod 755 "$D/bin/gbos-slot"; grep -q "aggiornate dove sono" "$D/bin/gbos-slot" || { echo "gbos-slot vecchio"; exit 1; }
    install -m 755 "$ROOT/scripts/update/gbos-ota.sh" "$D/bin/gbos-ota.sh"
    "$ROOT/work/toolchain/clang-r536225/bin/llvm-nm" "$D/lib64/gbos-camera/modules/i2c-qcom-cci.ko" | grep -q pm_runtime_force_resume \
      || { echo "i2c-qcom-cci.ko senza la correzione"; exit 1; } ;;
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
