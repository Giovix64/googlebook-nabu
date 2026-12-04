#!/usr/bin/env bash
# Pubblica l'archivio Debian per il Terminale Linux sul server degli aggiornamenti (Storage Box):
#   linux/<file>.tar.gz + linux/linux.json(.sig) firmato con la chiave degli aggiornamenti (Ed25519).
# L'app (LinuxActivity) scarica linux.json, verifica la firma, scarica l'archivio e ne controlla lo SHA-256.
#   scripts/linux/publish-linux.sh work/linux/debian-trixie-arm64.tar.gz "Debian 13 (trixie)"   [DRY_RUN=1]
set -euo pipefail
CONF=$HOME/.config/googlebook-nabu
F=$(cd "$(dirname "$1")" && pwd)/$(basename "$1"); NAME=${2:-Debian}
KEY=$CONF/update_key.pem
[ -f "$F" ] || { echo "manca $F"; exit 1; }
# shellcheck disable=SC1091
. "$CONF/storagebox.conf"
OUT=$(mktemp -d); trap 'rm -rf "$OUT"' EXIT
BASE=$(basename "$F" .tar.gz)-$(date -u +%Y%m%d).tar.gz
python3 -I - "$F" "$BASE" "$NAME" "$OUT/linux.json" <<'PY'
import hashlib, json, os, sys
f, base, name, out = sys.argv[1:]
h = hashlib.sha256()
with open(f, "rb") as fp:
    for b in iter(lambda: fp.read(1 << 20), b""): h.update(b)
json.dump({"format": 1, "name": name, "file": "linux/" + base, "size": os.path.getsize(f),
           "sha256": h.hexdigest()}, open(out, "w"), indent=1)
PY
openssl pkeyutl -sign -inkey "$KEY" -rawin -in "$OUT/linux.json" -out "$OUT/linux.json.sig"
openssl pkeyutl -verify -pubin -inkey "$(dirname "$0")/../update/update_pub.pem" -rawin \
  -in "$OUT/linux.json" -sigfile "$OUT/linux.json.sig" >/dev/null && echo "firma ok"
cat "$OUT/linux.json"; echo
[ "${DRY_RUN:-0}" = 1 ] && { echo "== DRY_RUN: niente caricato"; exit 0; }
SSH=(ssh -p 23); R="$SB_USER@$SB_HOST"
"${SSH[@]}" "$R" mkdir -p "$SB_DIR/linux" 2>/dev/null || true
rsync -e "${SSH[*]}" --progress -t "$F" "$R:$SB_DIR/linux/$BASE"
rsync -e "${SSH[*]}" -t "$OUT/linux.json" "$OUT/linux.json.sig" "$R:$SB_DIR/linux/"   # per ultimo
echo "== pubblicato: linux/$BASE"
