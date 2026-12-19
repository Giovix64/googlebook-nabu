#!/usr/bin/env bash
# v1.0.18NT, base 1.0.17NT:
#   - vendor_boot: qcom_smbx.ko con carica PD 9 V più veloce (GitHub #15): ICL fino a 3 A ma mai oltre la corrente del
#     contratto PD (minimo 1,5 A), FCC 4 A (prima 2 A / 3 A). Provato: caricatore 9 V/3 A ~15,7 W in batteria, max 31 °C.
#     Modulo e diff in work/charge-fix/1.0.18/.
#   - vendor: gbos-dsp-start.sh avvia l'ADSP da solo e lo riavvia subito se il codec WCD934x non arriva su SLIMbus
#     entro 12 s (microfoni muti dopo il riavvio tardivo dell'ADSP, GitHub #16); poi CDSP e SLPI.
#   VB_DROP="+lib/modules/qcom_smbx.ko=work/charge-fix/1.0.18/qcom_smbx.ko" \
#   GBOS_VER=1.0.18NT PARTS="vendor system_ext product" bash scripts/release/patch_release.sh \
#     release/googlebook-nabu-v1.0.17NT googlebook-nabu-v1.0.18NT scripts/release/hooks/v1.0.18.sh
set -euo pipefail
D=$1
H=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$H/../../.." && pwd)
export GBOS_VER=${GBOS_VER:-1.0.18NT}
bash "$H/version.sh" "$@"
case $2 in
  vendor)
    [ -f "$D/bin/gbos-dsp-start.sh" ] || { echo "manca gbos-dsp-start.sh in vendor"; exit 1; }
    install -m 755 "$ROOT/scripts/dsp/gbos-dsp-start.sh" "$D/bin/gbos-dsp-start.sh" ;;
esac
