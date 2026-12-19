#!/usr/bin/env bash
# v1.0.16NT (8/12), base 1.0.15 stabile:
#   - vendor: minigbm con YV12 allineato a 128 pixel (scripts/gpu/patch_minigbm_yv12.py): i video 1080p decodificati
#     in software e disegnati con la GPU (TextureView, es. Instagram) non mandano più in crash l'app.
#   - vendor: batteria a schermo spento. gbos-ota, gbos-torch, gbos-pen-state, gbos-wifi-btm e gbos-audio-route
#     leggono lo stato dello schermo (/sys/class/drm/card0-DSI-1/dpms, senza processi) e a schermo spento rallentano
#     (5-60 s); gbos-ota non fa più cmd settings + pidof ogni 2 s a schermo spento. gbos-kmsglog scarta gli avvisi
#     SELinux "denied" (~50/s) e scrive su disco ogni 30/120 s invece di 5. Misurato prima: ~600 processi/min.
#   - Light standby SPENTO di default (gbos-ota: wakelock solo se files/ota/light_standby = 1; app: interruttore
#     spento se il file manca): torna la sospensione profonda s2idle. Da verificare: riavvii a schermo spento.
#   - system_ext: Device helper 2.6.10 (changelog 1.0.16).
#   GBOS_VER=1.0.16NT PARTS="vendor system_ext product" bash scripts/release/patch_release.sh \
#     release/googlebook-nabu-v1.0.15 googlebook-nabu-v1.0.16NT scripts/release/hooks/v1.0.16.sh
set -euo pipefail
D=$1
H=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$H/../../.." && pwd)
export GBOS_VER=${GBOS_VER:-1.0.16NT}
bash "$H/version.sh" "$@"
case $2 in
  vendor)
    python3 -I "$ROOT/scripts/gpu/patch_minigbm_yv12.py" "$D/lib64/libminigbm_gralloc.so"
    for f in update/gbos-ota pen/gbos-torch pen/gbos-pen-state wifi/gbos-wifi-btm debug/gbos-kmsglog audio/gbos-audio-route; do
      [ -f "$D/bin/${f##*/}.sh" ] || { echo "manca ${f##*/}.sh in vendor"; exit 1; }
      install -m 755 "$ROOT/scripts/$f.sh" "$D/bin/${f##*/}.sh"
    done ;;
  system_ext)
    install -m 644 "$ROOT/apps/penstatus/GbosPenStatus.apk" "$D/priv-app/GbosPenStatus/GbosPenStatus.apk" ;;
esac
