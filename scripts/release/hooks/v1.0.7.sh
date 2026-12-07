#!/usr/bin/env bash
# v1.0.7: la 1.0.6 su Googlebook OS di dicembre (CL3B.260622.301.R2, patch del 1/12/2026), ricostruita dall'OTA
# incrementale ufficiale (apply_incremental.py) e rebase con rebase_carry.sh; Device helper 2.6.4 (changelog).
# Uso: bash scripts/release/rebase_carry.sh release/googlebook-nabu-v1.0.6 work/google-ota/nov-286/img \
#        work/google-ota/dec-301/img googlebook-nabu-v1.0.6-dec
#      GBOS_REPACK_DIR=work/build-1.0.7.r1 PARTS="vendor system_ext product" bash scripts/release/patch_release.sh \
#        release/googlebook-nabu-v1.0.6-dec googlebook-nabu-v1.0.7 scripts/release/hooks/v1.0.7.sh
set -euo pipefail
D=$1
H=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$H/../../.." && pwd)
export GBOS_VER=${GBOS_VER:-1.0.7}
# rebase: le righe delle impronte erano nostre (suffisso .gbos), quindi carry_changes ha tenuto la build di novembre
case $2 in system_ext|product)
  sed -i 's|CL3B\.260622\.286\.R2/16833189|CL3B.260622.301.R2/17068098|g' "$D/etc/build.prop"
esac
bash "$H/version.sh" "$@"
case $2 in system_ext|product)
  ! grep -q "286\.R2\|16833189" "$D/etc/build.prop" || { echo "build di novembre ancora in $2"; grep "286\.R2\|16833189" "$D/etc/build.prop"; exit 1; } ;;
esac
case $2 in
  system_ext)
    install -m 644 "$ROOT/apps/penstatus/GbosPenStatus.apk" "$D/priv-app/GbosPenStatus/GbosPenStatus.apk" ;;
esac
