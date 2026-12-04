#!/usr/bin/env bash
# v0.1.7: solo il numero di versione. Prima prova dell'aggiornamento dal tablet con il nuovo gbos-slot
# (pacchetto incrementale dalla 0.1.6).
# Uso: PARTS="vendor" scripts/release/patch_release.sh <release v0.1.6> googlebook-nabu-v0.1.7 $0
set -euo pipefail
case $2 in
  vendor) sed -i '/^ro.vendor.gbos.version=/d' "$1/build.prop"; echo "ro.vendor.gbos.version=0.1.7" >> "$1/build.prop" ;;
esac
