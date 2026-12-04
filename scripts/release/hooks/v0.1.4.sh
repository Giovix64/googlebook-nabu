#!/usr/bin/env bash
# v0.1.4: luminosità su qualunque numero del bus I2C, servizio di aggiornamento con avanzamento del download,
# Wi-Fi a 5 GHz (paese impostato all'avvio), Device helper 1.6 (stile dell'updater di sistema, barra di download). Prima prova di aggiornamento incrementale.
# Uso: PARTS="vendor system_ext" scripts/release/patch_release.sh <release v0.1.3> googlebook-nabu-v0.1.4 $0
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../../.." && pwd); D=$1
case $2 in
  vendor)
    sed -i '/^ro.vendor.gbos.version=/d' "$D/build.prop"; echo "ro.vendor.gbos.version=0.1.4" >> "$D/build.prop"
    CIL=$D/etc/selinux/vendor_sepolicy.cil
    for n in 0 1 2 3; do
      l="(genfscon sysfs \"/devices/platform/soc@0/8c0000.geniqup/880000.i2c/i2c-$n/$n-0011/backlight\" (u object_r sysfs_leds ((s0) (s0))))"
      grep -qF "$l" "$CIL" || echo "$l" >> "$CIL"
    done
    bash "$ROOT/scripts/update/install_ota.sh" "$D"
    bash "$ROOT/scripts/wifi/install_wifi_country.sh" "$D" ;;
  system_ext)
    install -m 644 "$ROOT/apps/penstatus/GbosPenStatus.apk" "$D/app/GbosPenStatus/GbosPenStatus.apk" ;;
esac
