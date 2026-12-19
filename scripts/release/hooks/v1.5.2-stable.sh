#!/usr/bin/env bash
# v1.5.2 stabile (19/12): la 1.5.2NT con la versione 1.5.2 (Gio: "va abbastanza bene"), boot e vendor_boot identici.
#   GBOS_VER=1.5.2 PARTS="vendor system_ext product" bash scripts/release/patch_release.sh \
#     release/googlebook-nabu-v1.5.2NT googlebook-nabu-v1.5.2 scripts/release/hooks/v1.5.2-stable.sh
set -euo pipefail
H=$(cd "$(dirname "$0")" && pwd)
export GBOS_VER=${GBOS_VER:-1.5.2}
bash "$H/version.sh" "$@"
