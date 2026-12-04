#!/usr/bin/env bash
# v0.1.5: come la 0.1.4 ma SENZA aggiornamento dal tablet. gbos-slot cambiava solo le flag GPT dello slot e
# non i tipi delle partizioni (come fa invece il bootloader con set_active): slot sfasati, tablet fermo in
# fastboot fino al ripristino delle GPT originali. Servizio gbos-ota e gbos-slot tolti finché non sono rifatti.
# Uso: PARTS="vendor" scripts/release/patch_release.sh <release v0.1.4> googlebook-nabu-v0.1.5 $0
set -euo pipefail
D=$1
case $2 in
  vendor)
    sed -i '/^ro.vendor.gbos.version=/d' "$D/build.prop"; echo "ro.vendor.gbos.version=0.1.5" >> "$D/build.prop"
    rm -f "$D/etc/init/gbos-ota.rc" "$D/bin/gbos-ota.sh" "$D/bin/gbos-slot" ;;
esac
