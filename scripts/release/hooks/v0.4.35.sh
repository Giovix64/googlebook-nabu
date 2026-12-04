#!/usr/bin/env bash
# v0.4.35: CAUSA DEI RIAVVII ALLO SCHERMO TROVATA E CORRETTA (patches/kernel/0065, dispcc-sm8250.ko in vendor_boot).
#  MDSS_GDSC è sottodominio di MMCX senza voto proprio: con dispcc sospeso (schermo spento) MMCX restava a 0 e
#  all'accensione il GDSC non si accendeva ("mdss_gdsc status stuck at 'off'") -> SError/reset (in HW_CTRL) o schermo
#  nero (in SW). Ora dispcc resta attivo (voto low_svs su MMCX) e il GDSC è in controllo software. Provato sul tablet.
#  msm.ko originale della 0.4.25 (diagnostica 0063/0064 annullata). Base 0.4.33NT. Registro del kernel con boot_id.
# Uso: VB_DROP="+lib/modules/dispcc-sm8250.ko=work/display-fix/0.4.35/dispcc-sm8250.ko" PARTS="vendor system_ext product" \
#        scripts/release/patch_release.sh release/googlebook-nabu-v0.4.33NT googlebook-nabu-v0.4.35NT $0
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../../.." && pwd); D=$1
VER=${GBOS_VER:-0.4.35NT}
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
