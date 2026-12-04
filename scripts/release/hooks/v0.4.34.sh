#!/usr/bin/env bash
# v0.4.34: diagnostica + correzione del GDSC del display (patches/kernel/0063). Il GDSC resta in HW_CTRL (serve
#  all'accensione del pannello) ma con HW_CTRL_TRIGGER: msm legge lo stato reale (DISP_CC_MDSS_GDSCR bit 31) a ogni
#  commit e, se collassato, lo forza in controllo software per quel commit. msm.gbos_gdsc_mode (0 log, 1 forza se
#  collassato, 2 sempre software) modificabile al volo in /sys/module/msm/parameters/, contatori gbos_gdsc_collapsed
#  e gbos_gdsc_commits. Registro del kernel con nome unico per avvio (prima si sovrascriveva). Base 0.4.33NT
#  (vendor_boot 0.4.25 + questi due moduli).
# Uso: VB_DROP="+lib/modules/msm.ko=work/display-fix/0.4.34/msm.ko +lib/modules/dispcc-sm8250.ko=work/display-fix/0.4.34/dispcc-sm8250.ko" \
#      PARTS="vendor system_ext product" scripts/release/patch_release.sh \
#        release/googlebook-nabu-v0.4.33NT googlebook-nabu-v0.4.34NT $0
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../../.." && pwd); D=$1
VER=${GBOS_VER:-0.4.34NT}
G=CL3B.260622.286.R2
case $2 in
  vendor)
    sed -i '/^ro.vendor.gbos.version=/d' "$D/build.prop"; echo "ro.vendor.gbos.version=$VER" >> "$D/build.prop"
    install -m 755 "$ROOT/scripts/debug/gbos-kmsglog.sh" "$D/bin/gbos-kmsglog.sh"
    grep -q boot_id "$D/bin/gbos-kmsglog.sh" || { echo "registro senza boot_id"; exit 1; } ;;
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
