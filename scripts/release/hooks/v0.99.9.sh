#!/usr/bin/env bash
# v0.99.9: tutto della 0.99 (hooks/v0.99.sh) + quanto segue.
#  - Batteria veritiera: l'HAL health di Googlebook (fatto per i Chromebook) riscala la percentuale con
#    vendor.cros_ec.display_soc.min_real_pct / max_real_pct; senza valori usa quelli dei Chromebook e il 99% reale
#    diventava 100%. Il fuel gauge del PM8150B ha il profilo della batteria caricato dal bootloader
#    (androidboot.batt_verified_result=1111): la sua percentuale è già quella vera -> 0 / 100 (provato il 04/12).
#  - redesign di setup, Bentornato, aggiornamenti e Settings for tablet (Device helper), scorciatoie della penna
#    (Cerchia e cerca: permesso privilegiato qui sotto), trailer in /system_ext/media/gbos-trailer.mp4
# Uso: come v0.99.sh, con googlebook-nabu-v0.99.9 e questo hook.
set -euo pipefail
D=$1
H=$(cd "$(dirname "$0")" && pwd)
bash "$H/v0.99.sh" "$@"
export GBOS_VER=0.99.9
bash "$H/version.sh" "$@"
case $2 in
  vendor)
    sed -i '/^vendor.cros_ec.display_soc\./d' "$D/build.prop"
    printf 'vendor.cros_ec.display_soc.min_real_pct=0\nvendor.cros_ec.display_soc.max_real_pct=100\n' >> "$D/build.prop" ;;
  system_ext)
    # Cerchia e cerca dai pulsanti della penna (Device helper): permesso privilegiato, senza la riga qui non si avvia
    P=$D/etc/permissions/privapp-permissions-gbos.xml
    grep -q 'ACCESS_CONTEXTUAL_SEARCH' "$P" || sed -i 's|\(<privapp-permissions package="com.gbos.devicehelper">\)|\1\n        <permission name="android.permission.ACCESS_CONTEXTUAL_SEARCH" />|' "$P"
    grep -q 'ACCESS_CONTEXTUAL_SEARCH' "$P" || { echo "permesso Cerchia e cerca non scritto"; exit 1; }
    # trailer muto alla fine del setup e nel Bentornato (scripts/trailer/render.py -> work/trailer/gbos-trailer.mp4)
    T=$(cd "$H/../../.." && pwd)/work/trailer/gbos-trailer.mp4
    [ -s "$T" ] || { echo "manca $T"; exit 1; }
    mkdir -p "$D/media" && install -m 644 "$T" "$D/media/gbos-trailer.mp4" ;;
esac
