#!/usr/bin/env bash
# v0.4.16 (SPERIMENTALE): rotazione automatica, passo 2, corretto. La 0.4.15 (solo fastrpc.ko con patches/kernel/0047)
# andava in bootloop: il buffer del sensors PD finiva in memoria solo HLOS e la protezione XPU resettava il SoC.
# Ora anche il DTB (patches/kernel/0048): zona fastrpc_mem riservata + memory-region e qcom,vmids sul nodo FastRPC
# sdsp, come sdm845. Provato a mano sul tablet di Gio (vendor_boot flashato): SLPI resta acceso, hexagonrpcd serve
# il registry e il DSP pubblica il servizio QMI 400 "Snapdragon Sensor Core". Rotazione automatica con gbos-ssc (client SSC, niente HAL), interruttore e tile Auto-rotate. App 2.2.5.
# Uso: VB_DROP="+lib/modules/fastrpc.ko=work/sensors/fastrpc.ko" VB_DTB=work/sensors/sm8150-xiaomi-nabu.dtb \
#        PARTS="vendor system_ext product" scripts/release/patch_release.sh \
#        release/googlebook-nabu-v0.4.14 googlebook-nabu-v0.4.16 $0
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../../.." && pwd); D=$1
VER=0.4.16
G=CL3B.260622.286.R2
case $2 in
  vendor)
    sed -i '/^ro.vendor.gbos.version=/d' "$D/build.prop"; echo "ro.vendor.gbos.version=$VER" >> "$D/build.prop"
    install -m 755 "$ROOT/scripts/update/gbos-ota.sh" "$D/bin/gbos-ota.sh"
    install -m 755 "$ROOT/work/sensors/hexagonrpcd" "$D/bin/hexagonrpcd"
    install -m 755 "$ROOT/work/sensors/qrtr-lookup" "$D/bin/qrtr-lookup"
    install -m 755 "$ROOT/scripts/sensors/gbos-sensors.sh" "$D/bin/gbos-sensors.sh"
    H=$D/etc/hexagonrpcd-root; rm -rf "$H"; mkdir -p "$H/sensors/config" "$H/dsp"
    ln -s /mnt/vendor/persist/sensors/registry/registry "$H/sensors/registry"
    cp "$D/etc/sensors/sns_reg_config" "$H/sensors/sns_reg.conf"
    ln -s /sys/devices/soc0 "$H/socinfo"
    cat > "$D/etc/init/gbos-sensors.rc" <<'EOR'
# SPERIMENTALE: hexagonrpcd per il DSP dei sensori (vedi /vendor/bin/gbos-sensors.sh). class core: parte prima
# di "on boot", quando gbos-nabu.rc accende SLPI.
service gbos_sensors /vendor/bin/gbos-sensors.sh
    class core
    user root
    group root system
    seclabel u:r:vendor_qti_init_shell:s0
EOR
    chmod 644 "$D/etc/init/gbos-sensors.rc"
    # rotazione automatica: gbos-ssc legge l'accelerometro dal servizio QMI 400 e imposta user_rotation quando
    # l'utente la attiva (files/ota/autorotate = 1, da Settings for tablet o dalla tile Auto-rotate)
    install -m 755 "$ROOT/work/sensors/gbos-ssc" "$D/bin/gbos-ssc"
    cat > "$D/etc/init/gbos-ssc.rc" <<'EOR'
service gbos_ssc /vendor/bin/gbos-ssc rotate
    class late_start
    user root
    group root system
    seclabel u:r:vendor_qti_init_shell:s0
EOR
    chmod 644 "$D/etc/init/gbos-ssc.rc" ;;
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
