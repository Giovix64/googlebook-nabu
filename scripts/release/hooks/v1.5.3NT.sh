#!/usr/bin/env bash
# 1.5.3NT = 1.5.2 + correzione dell'eco / suono doppio / ticchettio nelle app video (TikTok, Instagram...), 19/12:
#   l'HAL audio AIDL di esempio (StreamPrimary) dava ad AudioFlinger come posizione "frame ricevuti, adesso"
#   (salti di 85 ms, +-43 ms di errore, senza i ~430 ms di buffer): le app ricorreggevano di continuo la sincronia.
#   E regolava il ritmo con l'orologio della CPU invece che col consumo della scheda audio: quando restava indietro
#   scartava 85 ms ("skipping transfer"), quando il buffer si riempiva la pipe traboccava e buttava 4096 frame
#   ("dropping 4096 frames"): scatto + audio 85 ms avanti al video, poi l'app ricorregge (eco). Ora si aspetta
#   posto nella pipe, si scrive e poi si aspetta che la coda scenda a meta' buffer ALSA (170-256 ms), la latenza
#   dichiarata e' quella vera (256 ms: buffer minimo delle app 12288 frame invece di 16384) e la posizione porta
#   l'ora in cui e' davvero cambiata (q6asm la aggiorna a fine periodo): errore +-5 ms, niente perdite
#   (provato dal vivo il 19/12 19:50; ritardo dichiarato a un'app da 543 a 420 ms).
#   - system_ext: lib64/libgbos_audiopos.so (scripts/audio/audiopos; misurato: errore da 24,6 a 2,9 ms di deviazione)
#   - vendor: etc/init/gbos-audiopos.rc (servizio vendor.audio-hal-aidl con LD_PRELOAD) e in vendor_sepolicy.cil
#     "allow init hal_audio_default noatsecure" (senza, LD_PRELOAD viene ignorato)
#   - vendor_boot, boot: invariati (la patch 0078 del kernel non serve)
# Compilare prima: bash scripts/audio/audiopos/build.sh
# Uso:
#   GBOS_VER=1.5.3NT PARTS="vendor system_ext" \
#     bash scripts/release/patch_release.sh release/googlebook-nabu-v1.5.2 googlebook-nabu-v1.5.3NT scripts/release/hooks/v1.5.3NT.sh
set -euo pipefail
D=$1
H=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$H/../../.." && pwd)
export GBOS_VER=${GBOS_VER:-1.5.3NT}
bash "$H/version.sh" "$@"
case $2 in
  vendor)
    P=$D/etc/selinux/vendor_sepolicy.cil
    [ -f "$P" ] || { echo "manca vendor_sepolicy.cil"; exit 1; }
    ls "$D"/etc/selinux/precompiled_sepolicy* >/dev/null 2>&1 && { echo "c'e' una policy precompilata: la regola non varrebbe"; exit 1; }
    grep -q '(allow init_202604 hal_audio_default (process (transition)))' "$P" || { echo "init_202604/hal_audio_default non trovati"; exit 1; }
    grep -q '(allow init_202604 hal_audio_default (process (noatsecure)))' "$P" || \
      echo '(allow init_202604 hal_audio_default (process (noatsecure)))' >> "$P"
    install -m 644 "$ROOT/scripts/audio/audiopos/gbos-audiopos.rc" "$D/etc/init/gbos-audiopos.rc" ;;
  system_ext)
    L=$ROOT/work/audiopos/libgbos_audiopos.so
    [ -f "$L" ] || { echo "manca $L: bash scripts/audio/audiopos/build.sh"; exit 1; }
    [ -d "$D/lib64" ] || { echo "manca lib64 in system_ext"; exit 1; }
    install -m 644 "$L" "$D/lib64/libgbos_audiopos.so" ;;
esac
