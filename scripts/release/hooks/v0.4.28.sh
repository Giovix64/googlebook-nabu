#!/usr/bin/env bash
# v0.4.28: CAUSA VERA dei riavvii allo spegnimento dello schermo (pstore: panico SError nel driver display msm).
#  dpu_core_perf, senza CRTC attivi, toglieva il voto di tensione MMCX (dev_pm_opp_set_rate 0) a metà commit lasciando
#  il clock MDP alla frequenza di prima: le scritture successive (dpu_plane_sspp_update_pipe -> clk_force_ctrl)
#  andavano su un display sotto-alimentato -> SError -> panico -> riavvio. patches/kernel/0060, msm.ko in vendor_boot.
# Uso: VB_DROP="+lib/modules/msm.ko=work/display-fix/0.4.28/msm.ko" PARTS="vendor system_ext product" \
#        scripts/release/patch_release.sh release/googlebook-nabu-v0.4.27NT googlebook-nabu-v0.4.28NT $0
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../../.." && pwd); D=$1
VER=${GBOS_VER:-0.4.28NT}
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
