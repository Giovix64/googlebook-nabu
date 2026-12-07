#!/usr/bin/env bash
# v1.0.10: reinstallazione/rimozione di Linux una alla volta. Due tocchi su "Sì, reinstalla" (prima che la scheda si
# aggiornasse) avviavano due gbos-linux reinstall in parallelo, che cancellavano ed estraevano insieme (visto dal
# vivo il 6/12 sul tablet di Gio). Ora: lock con PID in gbos-linux (oplock: remove/reinstall/install; la richiesta
# doppia viene ignorata) e pulsanti disattivati dopo il primo tocco nel Device helper. apt con Acquire::Retries=5
# (il 6/12 una caduta del Wi-Fi di pochi secondi ha fatto fallire l'installazione al 73%). Base 1.0.9NT:
#   GBOS_VER=1.0.10NT PARTS="vendor system_ext product" bash scripts/release/patch_release.sh \
#     release/googlebook-nabu-v1.0.9NT googlebook-nabu-v1.0.10NT scripts/release/hooks/v1.0.10.sh
set -euo pipefail
D=$1
H=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$H/../../.." && pwd)
export GBOS_VER=${GBOS_VER:-1.0.10NT}
bash "$H/version.sh" "$@"
case $2 in
  vendor)
    install -m 755 "$ROOT/scripts/linux/gbos-linux.sh" "$D/bin/gbos-linux.sh"
    install -m 755 "$ROOT/scripts/update/gbos-ota.sh" "$D/bin/gbos-ota.sh"
    grep -q "^oplock()" "$D/bin/gbos-linux.sh" || { echo "gbos-linux senza oplock"; exit 1; } ;;
  system_ext)
    install -m 644 "$ROOT/apps/penstatus/GbosPenStatus.apk" "$D/priv-app/GbosPenStatus/GbosPenStatus.apk" ;;
esac
