#!/usr/bin/env bash
# v1.0.12 (6/12):
#   - gbos-ota: l'OTA gira in un processo a parte (ota_pid, request -> request.run): durante il download le app Linux
#     si aprono e le impostazioni si applicano (prima il ciclo restava fermo per tutto l'aggiornamento);
#     vpn_user0() spostata fuori da monitor(): il fix VPN per l'utente 0 (#9) ora parte davvero in automatico.
#   - qcom_smbx: boost a 9 V fino a 45 °C (ripresa sotto 42, come Xiaomi/JEITA), oltre 50 °C FCC 1 A
#     (patches/proposals/qcom_smbx-pd-9v.diff, modulo in work/charge-fix/1.0.12/).
# Base 1.0.11NT:
#   VB_DROP="+lib/modules/qcom_smbx.ko=work/charge-fix/1.0.12/qcom_smbx.ko" \
#   GBOS_VER=1.0.12NT PARTS="vendor system_ext product" bash scripts/release/patch_release.sh \
#     release/googlebook-nabu-v1.0.11NT googlebook-nabu-v1.0.12NT scripts/release/hooks/v1.0.12.sh
set -euo pipefail
D=$1
H=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$H/../../.." && pwd)
export GBOS_VER=${GBOS_VER:-1.0.12NT}
bash "$H/version.sh" "$@"
case $2 in
  vendor)
    install -m 755 "$ROOT/scripts/update/gbos-ota.sh" "$D/bin/gbos-ota.sh"
    grep -q 'request.run' "$D/bin/gbos-ota.sh" || { echo "gbos-ota senza OTA in background"; exit 1; }
    awk '/^monitor\(\) \{/{m=1} /^vpn_user0\(\)/{if(m){bad=1}else{ok=1}} m&&/^}/{m=0} END{exit !(ok&&!bad)}' \
      "$D/bin/gbos-ota.sh" || { echo "vpn_user0 non al livello principale"; exit 1; } ;;
esac
