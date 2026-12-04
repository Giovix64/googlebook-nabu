#!/usr/bin/env bash
# Pubblica una release sulla Hetzner Storage Box per gli aggiornamenti.
#
#   publish.sh <cartella release> <versione, es. 0.1.1> [note brevi]
#
# CANALI (dalla 2.4.0 dell'app): il canale viene dal suffisso della versione:
#   0.4.27     -> stable        (provata)            channels/stable.json  + latest.json (app vecchie)
#   0.4.27E    -> experimental  (provata poco)       channels/experimental.json
#   0.4.27NT   -> untested      (mai provata)        channels/untested.json
#   Una versione più stabile arriva anche ai canali meno stabili se è più nuova della loro: pubblicando 0.4.27 (stable)
#   anche experimental/untested puntano alla 0.4.27 se avevano una versione più vecchia (es. 0.4.27NT -> 0.4.27);
#   pubblicando 0.4.27E anche untested. Funziona con l'app 2.4.0, che legge solo il proprio canale.
#   LEGACY_LATEST=1: scrive anche latest.json per un canale non stable (per portare le app fino alla 2.3.x,
#   che leggono solo latest.json, a una versione con i canali).
# Problemi noti: da docs/known-issues.json (since <= versione < fixed; "fixed" = risolti in questa versione).
# INCREMENTALI AUTOMATICI: oltre a FROM, si genera un incrementale da ogni versione in cima a un canale sul server
# (anche se più nuova: ritorno indietro) e
# dalle ultime 5 pubblicate da questo PC (work/published.log), se la loro release è ancora in release/: chi è su
# una di queste aggiorna sempre in incrementale, anche cambiando canale. AUTO_FROM=0 per disattivarlo.
#   FROM="<release precedente> [altre release ...]" publish.sh ...   aggiunge un pacchetto incrementale per ognuna
#   (payload-from-<v>.bin, pochi MB): l'app usa quello della versione installata. La prima va anche in
#   "incremental" (app fino alla 0.4.10, che ne leggono uno solo), tutte in "incrementals".
#   SKIP_IMAGES=1 publish.sh ...   carica solo i pacchetti OTA, non le immagini per l'installer da PC
#   ONLY_INC=1 FROM=... publish.sh ...   carica solo gli incrementali (connessione lenta); il resto dopo, stesso comando
#                                  senza ONLY_INC
#
# Crea latest.json (versione, build Google di base, file con dimensione e SHA-256), lo firma con la chiave
# Ed25519 privata (~/.config/googlebook-nabu/update_key.pem, mai nel repository) e carica via rsync/SSH:
#   /updates/<versione>/...        file della release (installer.html, manifest.json, *.img, super.img.NNN)
#                                  + payload.bin, il pacchetto OTA per l'installazione dal tablet (make_ota.sh)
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
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
case $VER in
  *NT) CHANNEL=untested ;;
  *E) CHANNEL=experimental ;;
  *[0-9]) CHANNEL=stable ;;
  *) echo "versione non valida: $VER (x.y.z, x.y.zE o x.y.zNT)"; exit 1 ;;
esac
echo "== canale: $CHANNEL"
# shellcheck disable=SC1091
. "$CONF/storagebox.conf"
[ -f "$KEY" ] || { echo "manca la chiave di firma $KEY"; exit 1; }
[ -f "$REL/manifest.json" ] || { echo "$REL non è una release (manca manifest.json)"; exit 1; }
I=$REL; [ -d "$REL/images" ] && I=$REL/images
OUT=$(mktemp -d); trap 'rm -rf "$OUT"' EXIT
OTA=$(dirname "$0")/../../work/ota/$VER
# pacchetti già fatti riusati solo se più nuovi della release (e della release di partenza): una release ricompilata
# con lo stesso nome li rigenera (0.4.38NT era uscita con i pacchetti della build precedente)
stale() { [ ! -f "$1/payload.bin" ] || [ "$2" -nt "$1/payload.bin" ] || { [ -n "${3:-}" ] && [ "$3" -nt "$1/payload.bin" ]; }; }
if stale "$OTA" "$REL"; then rm -f "$OTA/payload.bin"; bash "$(dirname "$0")/make_ota.sh" "$REL" "$OTA"; fi
# vcmp A B: stampa -1/0/1 (stesso numero: NT < E < stable)
vcmp() { python3 -I -c '
import re,sys
def k(v): return [int(x) for x in re.sub("(E|NT)$","",v).split(".")] + [0 if v.endswith("NT") else 1 if v.endswith("E") else 2]
a,b=k(sys.argv[1]),k(sys.argv[2]); print((a>b)-(a<b))' "$1" "$2"; }
FROM_LIST=${FROM:-}
if [ "${AUTO_FROM:-1}" = 1 ]; then
  CANDS=""
  if [ -f "$CONF/storagebox-read.conf" ]; then
    # shellcheck disable=SC1091
    . "$CONF/storagebox-read.conf"
    for P in latest.json channels/stable.json channels/experimental.json channels/untested.json; do
      V=$(printf 'user = "%s:%s"\n' "$SB_READ_USER" "$SB_READ_PASS" | curl -sf --max-time 20 -K - "$SB_READ_URL/$P" \
          | python3 -I -c 'import json,sys; print(json.load(sys.stdin)["version"])' 2>/dev/null || true)
      [ -n "$V" ] && CANDS="$CANDS $V"
      [ "$P" = latest.json ] && [ -n "$V" ] && STABLE_V=$V
    done
  fi
  [ -f "$ROOT/work/published.log" ] && CANDS="$CANDS $(awk '{print $2}' "$ROOT/work/published.log" | tail -5 | tr '\n' ' ')"
  for V in $(echo $CANDS | tr ' ' '\n' | sort -u); do
    D=$ROOT/release/googlebook-nabu-v$V
    # anche dalle versioni PIÙ NUOVE (in cima ai canali meno stabili): chi torna a un canale più stabile con una
    # versione più vecchia scarica un incrementale "all'indietro" invece del pacchetto completo
    [ "$V" != "$VER" ] || continue
    if [ -f "$D/manifest.json" ] || [ -f "$D/images/manifest.json" ]; then
      case " $FROM_LIST " in *" $D "*) ;; *) FROM_LIST="$FROM_LIST $D" ;; esac
    else echo "ATTENZIONE: $V è pubblicata ma $D non c'è più: chi ha la $V scaricherà il pacchetto completo"; fi
  done
fi
echo "== incrementali da:$(for F in $FROM_LIST; do printf ' %s' "${F##*-v}"; done)"
FROM_VERS=""; INC_FILES=()
for F in $FROM_LIST; do
  FV=$(python3 -I -c 'import json,sys,os; d=sys.argv[1]; d=d+"/images" if os.path.isdir(d+"/images") else d; print(json.load(open(d+"/manifest.json"))["name"].rsplit("-v",1)[1])' "$F")
  INC=$OTA/from-$FV
  # uno alla volta: make_ota usa una cartella temporanea condivisa
  if stale "$INC" "$REL" "$F"; then rm -f "$INC/payload.bin"; bash "$(dirname "$0")/make_ota.sh" "$REL" "$INC" "$F"; fi
  cp "$INC/payload.bin" "$OUT/payload-from-$FV.bin"
  FROM_VERS="$FROM_VERS $FV"; INC_FILES+=("$OUT/payload-from-$FV.bin")
done

python3 -I - "$REL" "$I" "$VER" "$NOTES" "$OUT/latest.json" "$OTA" "$FROM_VERS" "${SKIP_IMAGES:-0}" \
  "$CHANNEL" "$ROOT/docs/known-issues.json" "${FIXED_SINCE:-${STABLE_V:-}}" <<'PY'
import hashlib, json, os, re, sys, time
rel, img, ver, notes, out, ota, from_vers, skip, channel, issues_file, fixed_since = sys.argv[1:12]
def num(v): return [int(x) for x in re.sub("(E|NT)$", "", v).split(".")]
reg = json.load(open(issues_file))["issues"] if os.path.isfile(issues_file) else []
def pub(i): return {k: i[k] for k in ("id", "severity", "area", "title", "workaround") if i.get(k)}
issues = [pub(i) for i in reg if num(i["since"]) <= num(ver) and (not i.get("fixed") or num(ver) < num(i["fixed"]))]
# risolti: dall'ultima stabile (latest.json, o FIXED_SINCE) a questa versione, solo i problemi che la stabile aveva
if fixed_since:
    fixed = [pub(i) for i in reg if i.get("fixed") and num(i["since"]) <= num(fixed_since) < num(i["fixed"]) <= num(ver)]
else:
    fixed = [pub(i) for i in reg if i.get("fixed") and num(i["fixed"]) == num(ver)]
order = {"critical": 0, "major": 1, "minor": 2}
issues.sort(key=lambda i: order.get(i["severity"], 3))
print("problemi noti:", ", ".join(i["id"] for i in issues) or "nessuno", "| risolti:", ", ".join(i["id"] for i in fixed) or "nessuno")
m = json.load(open(os.path.join(img, "manifest.json")))
files = {}
for name in ([] if skip == "1" else ["installer.html"] + sorted(m["files"])):
    p = os.path.join(rel if name == "installer.html" else img, name)
    h = hashlib.sha256()
    with open(p, "rb") as f:
        for b in iter(lambda: f.read(1 << 22), b""): h.update(b)
    files[name] = {"size": os.path.getsize(p), "sha256": h.hexdigest()}
if skip != "1": files["manifest.json"] = {"size": os.path.getsize(os.path.join(img, "manifest.json")),
                          "sha256": hashlib.sha256(open(os.path.join(img, "manifest.json"), "rb").read()).hexdigest()}
def props_of(d): return dict(l.strip().split("=", 1) for l in open(os.path.join(d, "payload_properties.txt")) if "=" in l)
props = props_of(ota)
incrementals = []
for fv in from_vers.split():
    inc = os.path.join(ota, "from-" + fv)
    incrementals.append({"from": fv, "payload": f"{ver}/payload-from-{fv}.bin",
                         "size": os.path.getsize(os.path.join(inc, "payload.bin")), "properties": props_of(inc)})
json.dump({"format": 2, "channel": channel, "version": ver, "release": m["name"], "notes": notes,
           "issues": issues, "fixed": fixed,
           "published": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
           "path": ver + "/", "files": files,
           # installazione dal tablet: update_engine verifica comunque la firma RSA del payload
           "ota": {"payload": ver + "/payload.bin", "size": os.path.getsize(os.path.join(ota, "payload.bin")),
                   "properties": props, "incremental": incrementals[0] if incrementals else None,
                   "incrementals": incrementals}}, open(out, "w"), indent=1)
PY
openssl pkeyutl -sign -inkey "$KEY" -rawin -in "$OUT/latest.json" -out "$OUT/latest.json.sig"
openssl pkeyutl -verify -pubin -inkey "$(dirname "$0")/update_pub.pem" -rawin \
  -in "$OUT/latest.json" -sigfile "$OUT/latest.json.sig" >/dev/null && echo "firma ok"
mkdir -p "$OUT/channels"; cp "$OUT/latest.json" "$OUT/channels/$CHANNEL.json"; cp "$OUT/latest.json.sig" "$OUT/channels/$CHANNEL.json.sig"
[ "${DRY_RUN:-0}" = 1 ] && { echo "== DRY_RUN: niente caricato"; cat "$OUT/latest.json" | head -c 1500; echo; exit 0; }

SSH=(ssh -p 23)   # la passphrase della chiave SSH la chiede ssh (o usa ssh-agent)
R="$SB_USER@$SB_HOST"
echo "== carico $VER su $SB_HOST:$SB_DIR/$VER/"
"${SSH[@]}" "$R" mkdir -p "$SB_DIR/$VER" 2>/dev/null || true
if [ "${ONLY_INC:-0}" = 1 ]; then
  # solo gli incrementali (connessione lenta): chi non ha un incrementale e l'installer web falliscono il download
  # finché il resto non viene caricato (stesso comando senza ONLY_INC, rsync salta i file già presenti)
  [ ${#INC_FILES[@]} -gt 0 ] || { echo "ONLY_INC senza FROM: niente da caricare"; exit 1; }
  rsync -e "${SSH[*]}" --progress -t "${INC_FILES[@]}" "$R:$SB_DIR/$VER/"
elif [ "${SKIP_IMAGES:-0}" = 1 ]; then
  rsync -e "${SSH[*]}" --progress -t "$OTA/payload.bin" "${INC_FILES[@]}" "$R:$SB_DIR/$VER/"
else
  rsync -e "${SSH[*]}" --progress -t "$REL/installer.html" "$I/manifest.json" "$I"/*.img "$I"/super.img.[0-9][0-9][0-9] \
    "$OTA/payload.bin" "${INC_FILES[@]}" "$R:$SB_DIR/$VER/"
fi
# i puntatori vanno per ultimi: i tablet vedono la versione solo quando tutti i file sono già al loro posto
"${SSH[@]}" "$R" mkdir -p "$SB_DIR/channels" 2>/dev/null || true
rsync -e "${SSH[*]}" -t "$OUT/channels/$CHANNEL.json" "$OUT/channels/$CHANNEL.json.sig" "$R:$SB_DIR/channels/"
# canali meno stabili con una versione più vecchia: puntano anche loro a questa
case $CHANNEL in stable) DOWN="experimental untested" ;; experimental) DOWN="untested" ;; *) DOWN="" ;; esac
for C in $DOWN; do
  CV=""
  if [ -f "$CONF/storagebox-read.conf" ]; then
    # shellcheck disable=SC1091
    . "$CONF/storagebox-read.conf"
    CV=$(printf 'user = "%s:%s"\n' "$SB_READ_USER" "$SB_READ_PASS" | curl -sf --max-time 20 -K - "$SB_READ_URL/channels/$C.json" \
        | python3 -I -c 'import json,sys; print(json.load(sys.stdin)["version"])' 2>/dev/null || true)
  fi
  if [ -z "$CV" ] || [ "$(vcmp "$VER" "$CV")" = 1 ]; then
    cp "$OUT/latest.json" "$OUT/channels/$C.json"; cp "$OUT/latest.json.sig" "$OUT/channels/$C.json.sig"
    rsync -e "${SSH[*]}" -t "$OUT/channels/$C.json" "$OUT/channels/$C.json.sig" "$R:$SB_DIR/channels/"
    echo "== anche il canale $C (aveva ${CV:-niente}) ora punta a $VER"
  else echo "== canale $C resta su $CV (più nuova di $VER)"; fi
done
if [ "$CHANNEL" = stable ] || [ "${LEGACY_LATEST:-0}" = 1 ]; then
  rsync -e "${SSH[*]}" -t "$OUT/latest.json" "$OUT/latest.json.sig" "$R:$SB_DIR/"
  echo "== aggiornato anche latest.json (app fino alla 2.3.x)"
fi
echo "$(date -u +%FT%TZ) $VER $CHANNEL" >> "$ROOT/work/published.log"
echo "== pubblicato: canale $CHANNEL -> $VER   ($SB_READ_URL/channels/$CHANNEL.json)"
