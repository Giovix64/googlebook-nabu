#!/usr/bin/env bash
# v0.4.15 (SPERIMENTALE): rotazione automatica, passo 2. Con la 0.4.14 hexagonrpcd si agganciava in tempo, ma all'attach
# il sensors PD di SLPI crashava per un context fault della SMMU (iova 0x1fffff000): fastrpc.ko con patches/kernel/0047
# (buffer dei messaggi del sensors PD dal remote heap, come il fix proposto per SM8150 da Robin Snyders /
# Piyush Raj Chouhan) in vendor_boot. Ancora nessun HAL dei sensori: si verifica che il DSP resti acceso e pubblichi
# il servizio dei sensori (QMI 400). App 2.2.4.
# Uso: VB_DROP="+lib/modules/fastrpc.ko=work/sensors/fastrpc.ko" PARTS="vendor system_ext product" \
#        scripts/release/patch_release.sh release/googlebook-nabu-v0.4.14 googlebook-nabu-v0.4.15 $0
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../../.." && pwd); D=$1
VER=0.4.15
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
