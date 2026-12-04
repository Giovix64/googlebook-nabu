#!/usr/bin/env bash
# v0.4.14 (SPERIMENTALE): primo passo verso la rotazione automatica. Il DSP dei sensori (SLPI) andava in crash
# ~40 s dopo l'avvio perché nessuno gli serviva il registry via FastRPC; ora il servizio gbos-sensors avvia
# hexagonrpcd (linux-msm, scripts/sensors/build_hexagonrpcd.sh) appena compare /dev/fastrpc-sdsp, con il registry
# Xiaomi da persist. L'HAL dei sensori resta tolto (quello di mica bloccava SensorService): nessuna rotazione
# visibile ancora, si verifica solo che SLPI resti acceso e pubblichi il servizio dei sensori (QMI 400).
# Inoltre: Balanced con spinta all'app in primo piano (top-app uclamp.min 20) e scelta 120/60 Hz in Settings for
# tablet (gbos-ota imposta peak_refresh_rate). App 2.2.3.
# Uso: PARTS="vendor system_ext product" scripts/release/patch_release.sh \
#        release/googlebook-nabu-v0.4.13 googlebook-nabu-v0.4.14 $0
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../../.." && pwd); D=$1
VER=0.4.14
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
    chmod 644 "$D/etc/init/gbos-sensors.rc" ;;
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
