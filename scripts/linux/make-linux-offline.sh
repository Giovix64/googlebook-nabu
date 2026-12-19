#!/usr/bin/env bash
# File di Linux per l'installazione senza rete (Device helper > Terminale > "Installa da file"):
#   googlebook-linux-offline-<data>.tar = linux.json + linux.json.sig (firmati con la chiave degli aggiornamenti, come
#   il download dal server) + debian.tar.gz (archivio completo: pacchetti della configurazione iniziale già dentro).
# L'archivio completo si costruisce sul tablet (arm64, apt nativo) in una cartella di prova, senza toccare il Linux
# installato:
#   adb push work/linux/debian-trixie-arm64-<ver>.tar.gz /data/local/tmp/gbl-base.tar.gz
#   (root) GBOS_LINUX_R=/data/local/tmp/gbl-build sh gbos-linux.sh build-offline /data/local/tmp/gbl-base.tar.gz \
#          /data/local/tmp/gbl-offline.tar.gz
#   adb pull /data/local/tmp/gbl-offline.tar.gz work/linux/
# Poi:
#   scripts/linux/make-linux-offline.sh work/linux/gbl-offline.tar.gz
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
KEY=$HOME/.config/googlebook-nabu/update_key.pem
F=$(cd "$(dirname "$1")" && pwd)/$(basename "$1")
[ -f "$F" ] || { echo "manca $F"; exit 1; }
gzip -t "$F"
D=$(date -u +%Y%m%d)
OUT=$ROOT/release/googlebook-linux-offline-$D.tar
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
ln -s "$F" "$T/debian.tar.gz"
python3 -I - "$F" "$T/linux.json" "$D" <<'PY'
import hashlib, json, os, sys
f, out, d = sys.argv[1:]
h = hashlib.sha256()
with open(f, "rb") as fp:
    for b in iter(lambda: fp.read(1 << 20), b""): h.update(b)
json.dump({"format": 1, "name": "Debian 13 (trixie), complete", "file": "debian.tar.gz", "offline": True,
           "date": d, "size": os.path.getsize(f), "sha256": h.hexdigest()}, open(out, "w"), indent=1)
PY
openssl pkeyutl -sign -inkey "$KEY" -rawin -in "$T/linux.json" -out "$T/linux.json.sig"
openssl pkeyutl -verify -pubin -inkey "$ROOT/scripts/update/update_pub.pem" -rawin \
  -in "$T/linux.json" -sigfile "$T/linux.json.sig" >/dev/null && echo "firma ok"
# ordine fisso: l'app legge e verifica linux.json e la firma prima di copiare l'archivio
tar --format=ustar --dereference --owner=0 --group=0 -cf "$OUT" -C "$T" linux.json linux.json.sig debian.tar.gz
cat "$T/linux.json"; echo
ls -l "$OUT"
