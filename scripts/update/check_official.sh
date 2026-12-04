#!/usr/bin/env bash
# Controlla se Google ha pubblicato una nuova versione di Googlebook OS per il Dell XPS (mica),
# la base del port. Fonte: catalogo pubblico delle immagini di recovery di Google.
# Uso: check_official.sh [build attuale]   (default: quella della release corrente)
set -euo pipefail
CURRENT=${1:-16833189_CL3B.260622.286.R2}   # base attuale (novembre)
CATALOG=https://dl.google.com/dl/edgedl/device/recovery/production_recovery.json
curl -sfL "$CATALOG" | python3 -I -c '
import json, sys
current = sys.argv[1]
items = [e for e in json.load(sys.stdin) if e.get("device") == "mica"]
if not items:
    sys.exit("mica non trovato nel catalogo")
for e in items:
    new = e["buildidentifier"] != current
    print(("NUOVA VERSIONE: " if new else "Già aggiornato: ") + e["buildidentifier"],
          "(" + e.get("channel", "?") + ")")
    if new:
        print("  url:", e["url"]); print("  md5:", e["md5"], " dimensione:", e["filesize"])
' "$CURRENT"
