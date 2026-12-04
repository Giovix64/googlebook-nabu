#!/usr/bin/env bash
# v1.0 (stabile): la 0.99.9 provata, con il numero di versione 1.0 e il Device helper con il setup che parte in
# orizzontale (prima della configurazione il pannello era in verticale).
# Uso: GBOS_REPACK_DIR=work/build-1.0.r1 PARTS="vendor system_ext product" bash scripts/release/patch_release.sh \
#        release/googlebook-nabu-v0.99.9 googlebook-nabu-v1.0 scripts/release/hooks/v1.0.sh
set -euo pipefail
D=$1
H=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$H/../../.." && pwd)
export GBOS_VER=1.0
bash "$H/version.sh" "$@"
case $2 in
  system_ext)
    install -m 644 "$ROOT/apps/penstatus/GbosPenStatus.apk" "$D/priv-app/GbosPenStatus/GbosPenStatus.apk" ;;
esac
