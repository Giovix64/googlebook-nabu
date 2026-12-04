#!/usr/bin/env bash
# Pulizia del server degli aggiornamenti (Storage Box): toglie le cartelle delle versioni non più pubblicate.
# Tiene: le versioni indicate in KEEP (predefinito: quelle dei canali attuali), linux/ (modulo Linux), channels/,
# latest.json(.sig) e tutto ciò che non è una cartella di versione.
#   bash scripts/update/prune-server.sh              -> mostra cosa cancellerebbe (niente viene toccato)
#   DELETE=1 bash scripts/update/prune-server.sh     -> cancella davvero
#   KEEP="0.4.37 0.4.39NT" ...                       -> versioni da tenere (al posto di quelle lette dai canali)
set -euo pipefail
CONF=$HOME/.config/googlebook-nabu
# shellcheck disable=SC1091
. "$CONF/storagebox.conf"
SSH=(ssh -p 23 "$SB_USER@$SB_HOST")
if [ -z "${KEEP:-}" ]; then
  # versioni dei canali attuali (file JSON piccoli, letti dal server)
  KEEP=$(for c in channels/stable.json channels/experimental.json channels/untested.json latest.json; do
    "${SSH[@]}" cat "$SB_DIR/$c" 2>/dev/null | python3 -I -c 'import json,sys
try: print(json.load(sys.stdin).get("version", ""))
except Exception: pass'
  done | sort -u | tr '\n' ' ')
fi
[ -n "${KEEP// /}" ] || { echo "nessuna versione da tenere trovata: interrotto"; exit 1; }
echo "versioni da tenere: $KEEP"
DIRS=$("${SSH[@]}" ls "$SB_DIR")
DEL=""
for d in $DIRS; do
  case $d in
    [0-9]*.[0-9]*.[0-9]*) ;;          # solo cartelle di versione (es. 0.4.38NT)
    *) continue ;;
  esac
  case " $KEEP " in *" $d "*) continue ;; esac
  DEL="$DEL $d"
done
[ -n "$DEL" ] || { echo "niente da cancellare"; exit 0; }
echo "da cancellare:$DEL"
if [ "${DELETE:-0}" != 1 ]; then echo "(prova: niente cancellato; per cancellare: DELETE=1 bash $0)"; exit 0; fi
for d in $DEL; do
  echo "== $d"; "${SSH[@]}" rm -r "$SB_DIR/$d"
done
echo "fatto"
