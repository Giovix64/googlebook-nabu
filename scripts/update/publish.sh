#!/usr/bin/env bash
# Pubblica una release sulla Hetzner Storage Box per gli aggiornamenti.
#
#   publish.sh <cartella release> <versione, es. 0.1.1> [note brevi]
#
# Crea latest.json (versione, build Google di base, file con dimensione e SHA-256), lo firma con la chiave
# Ed25519 privata (~/.config/googlebook-nabu/update_key.pem, mai nel repository) e carica via rsync/SSH:
#   /updates/<versione>/...        file della release (installer.html, manifest.json, *.img, super.img.NNN)
#   /updates/latest.json(.sig)     puntatore all'ultima versione + firma (scritti per ultimi)
# L'app sul tablet scarica latest.json con un sotto-account in sola lettura e lo accetta solo se la firma
# corrisponde alla chiave pubblica (scripts/update/update_pub.pem) incorporata nell'app.
#
# Configurazione in ~/.config/googlebook-nabu/storagebox.conf (niente password: solo chiave SSH):
#   SB_HOST=u123456.your-storagebox.de      # account principale (porta SSH 23)
#   SB_USER=u123456
#   SB_DIR=updates                          # cartella base sulla Storage Box
#   SB_READ_URL=https://u123456-sub1.your-storagebox.de   # indirizzo del sotto-account in sola lettura
set -euo pipefail
CONF=$HOME/.config/googlebook-nabu
REL=$(cd "$1" && pwd); VER=$2; NOTES=${3:-}
KEY=$CONF/update_key.pem
# shellcheck disable=SC1091
. "$CONF/storagebox.conf"
[ -f "$KEY" ] || { echo "manca la chiave di firma $KEY"; exit 1; }
[ -f "$REL/manifest.json" ] || { echo "$REL non è una release (manca manifest.json)"; exit 1; }
I=$REL; [ -d "$REL/images" ] && I=$REL/images
OUT=$(mktemp -d); trap 'rm -rf "$OUT"' EXIT

python3 -I - "$REL" "$I" "$VER" "$NOTES" "$OUT/latest.json" <<'PY'
import hashlib, json, os, sys, time
rel, img, ver, notes, out = sys.argv[1:6]
m = json.load(open(os.path.join(img, "manifest.json")))
files = {}
for name in ["installer.html"] + sorted(m["files"]):
    p = os.path.join(rel if name == "installer.html" else img, name)
    h = hashlib.sha256()
    with open(p, "rb") as f:
        for b in iter(lambda: f.read(1 << 22), b""): h.update(b)
    files[name] = {"size": os.path.getsize(p), "sha256": h.hexdigest()}
files["manifest.json"] = {"size": os.path.getsize(os.path.join(img, "manifest.json")),
                          "sha256": hashlib.sha256(open(os.path.join(img, "manifest.json"), "rb").read()).hexdigest()}
json.dump({"format": 1, "version": ver, "release": m["name"], "notes": notes,
           "published": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
           "path": ver + "/", "files": files}, open(out, "w"), indent=1)
PY
openssl pkeyutl -sign -inkey "$KEY" -rawin -in "$OUT/latest.json" -out "$OUT/latest.json.sig"
openssl pkeyutl -verify -pubin -inkey "$(dirname "$0")/update_pub.pem" -rawin \
  -in "$OUT/latest.json" -sigfile "$OUT/latest.json.sig" >/dev/null && echo "firma ok"

SSH=(ssh -p 23)   # la passphrase della chiave SSH la chiede ssh (o usa ssh-agent)
R="$SB_USER@$SB_HOST"
echo "== carico $VER su $SB_HOST:$SB_DIR/$VER/"
"${SSH[@]}" "$R" mkdir -p "$SB_DIR/$VER" 2>/dev/null || true
rsync -e "${SSH[*]}" --progress -t "$REL/installer.html" "$I/manifest.json" "$I"/*.img "$I"/super.img.[0-9][0-9][0-9] \
  "$R:$SB_DIR/$VER/"
# il puntatore va per ultimo: i tablet vedono la versione solo quando tutti i file sono già al loro posto
rsync -e "${SSH[*]}" -t "$OUT/latest.json" "$OUT/latest.json.sig" "$R:$SB_DIR/"
echo "== pubblicato: $SB_READ_URL/latest.json -> $VER   (il sotto-account ha come base la cartella $SB_DIR)"
