#!/usr/bin/env bash
# v1.0.14 stabile (7/12): la 1.0.14NT con la versione 1.0.14 e il Device helper 2.6.8 (schermata di benvenuto una
# volta per versione: "seen" salvato all'apertura, prima solo arrivando in fondo, quindi tornava a ogni riavvio).
#   GBOS_VER=1.0.14 PARTS="vendor system_ext product" bash scripts/release/patch_release.sh \
#     release/googlebook-nabu-v1.0.14NT googlebook-nabu-v1.0.14 scripts/release/hooks/v1.0.14-stable.sh
set -euo pipefail
D=$1
H=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$H/../../.." && pwd)
export GBOS_VER=${GBOS_VER:-1.0.14}
bash "$H/version.sh" "$@"
case $2 in
  system_ext)
    install -m 644 "$ROOT/apps/penstatus/GbosPenStatus.apk" "$D/priv-app/GbosPenStatus/GbosPenStatus.apk" ;;
esac
