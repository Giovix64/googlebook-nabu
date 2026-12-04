#!/usr/bin/env bash
# Pacchetto OTA completo di una release, per l'installazione dal tablet.
#   make_ota.sh <cartella release> <cartella di uscita> [<release installata>]  ->  payload.bin + payload_properties.txt
#   con la terza cartella il pacchetto è incrementale: contiene solo i blocchi che la release installata non ha
# Firma con ~/.config/googlebook-nabu/ota_key.pem (RSA 4096, mai nel repository); il tablet la verifica con
# scripts/update/ota_cert.x509.pem, messo in /system/etc/security/otacerts.zip dalla v0.1.3.
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
REL=$(cd "$1" && pwd); OUT=$2; FROM=${3:+$(cd "$3" && pwd)}; KEY=$HOME/.config/googlebook-nabu/ota_key.pem
[ -f "$KEY" ] || { echo "manca la chiave OTA $KEY"; exit 1; }
I=$REL; [ -d "$REL/images" ] && I=$REL/images
T=$ROOT/work/ota/tmp; rm -rf "$T"; mkdir -p "$T/parts"
echo "== partizioni dalla release"
simg2img "$I"/super.img.[0-9][0-9][0-9] "$T/super.raw"
lpunpack "$T/super.raw" "$T/parts/" >/dev/null; rm "$T/super.raw"
truncate -s 32M "$T/dtbo.img"
SIZE=$((0x220000000)); GRP=$((SIZE - 4*1024*1024))
args=(boot="$I/boot.img" vendor_boot="$I/vendor_boot.img" dtbo="$T/dtbo.img"
      vbmeta="$ROOT/scripts/update/base/vbmeta.img" vbmeta_system="$ROOT/scripts/update/base/vbmeta_system.img")
for p in system system_ext product vendor system_dlkm vendor_dlkm; do args+=("super:$p=$T/parts/${p}_b.img"); done
if [ -n "$FROM" ]; then
  echo "== partizioni della release installata ($(basename "$FROM"))"
  F=$FROM; [ -d "$FROM/images" ] && F=$FROM/images
  mkdir -p "$T/from"; simg2img "$F"/super.img.[0-9][0-9][0-9] "$T/from.raw"
  lpunpack "$T/from.raw" "$T/from/" >/dev/null; rm "$T/from.raw"
  args+=(--source boot="$F/boot.img" --source vendor_boot="$F/vendor_boot.img" --source dtbo="$T/dtbo.img"
         --source vbmeta="$ROOT/scripts/update/base/vbmeta.img" --source vbmeta_system="$ROOT/scripts/update/base/vbmeta_system.img")
  for p in system system_ext product vendor system_dlkm vendor_dlkm; do args+=(--source "$p=$T/from/${p}_b.img"); done
fi
echo "== payload"
python3 -I "$ROOT/scripts/update/make_ota.py" --key "$KEY" --out "$OUT" --group-size "$GRP" "${args[@]}"
rm -rf "$T"
