#!/usr/bin/env bash
# v1.0.16 stabile (8/12): la 1.0.16NT con la versione 1.0.16 (sospensione profonda senza riavvii, provata da Gio).
#   GBOS_VER=1.0.16 PARTS="vendor system_ext product" bash scripts/release/patch_release.sh \
#     release/googlebook-nabu-v1.0.16NT googlebook-nabu-v1.0.16 scripts/release/hooks/v1.0.16-stable.sh
set -euo pipefail
H=$(cd "$(dirname "$0")" && pwd)
export GBOS_VER=${GBOS_VER:-1.0.16}
bash "$H/version.sh" "$@"
