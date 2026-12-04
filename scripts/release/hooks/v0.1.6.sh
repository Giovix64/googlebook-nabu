#!/usr/bin/env bash
# v0.1.6: torna l'aggiornamento dal tablet con il nuovo gbos-slot, che cambia slot come il bootloader
# (tipi delle partizioni scambiati + bit attivo + LUN di avvio UFS; verificato sulle GPT reali) e conferma
# a ogni avvio lo slot nella GPT. Base: v0.1.5.
# Uso: PARTS="vendor" scripts/release/patch_release.sh <release v0.1.5> googlebook-nabu-v0.1.6 $0
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../../.." && pwd); D=$1
case $2 in
  vendor)
    sed -i '/^ro.vendor.gbos.version=/d' "$D/build.prop"; echo "ro.vendor.gbos.version=0.1.6" >> "$D/build.prop"
    bash "$ROOT/scripts/update/install_ota.sh" "$D" ;;
esac
