#!/usr/bin/env bash
# v1.0.11: carica. Con un contratto PD fisso a 9 V (quasi tutti i caricatori PD) il PM8150B andava in USBIN_OV e
# metteva la carica in pausa, e caricava solo la pompa LN8000, accesa a ogni inserimento e senza regolazione (lento
# e a scatti con alcuni caricatori, es. Samsung 65 W; batteria oltre 4,40 V possibile). Ora (6/12):
#   - ln8000_charger: pompa sempre in STANDBY (patches/proposals/ln8000-no-auto-switching.diff)
#   - qcom_smbx: USBIN_ADAPTER_ALLOW_OVERRIDE = FORCE_9V con contratto 9 V (come Xiaomi); con contratto >= 8,5 V e
#     batteria 10-40 °C ICL 2 A e FCC 3 A, altrimenti 1,5 / 1,95 A come prima (patches/proposals/qcom_smbx-pd-9v.diff)
# Moduli in vendor_boot (primo stadio), copie in work/charge-fix/1.0.11/. Base 1.0.10:
#   VB_DROP="+lib/modules/qcom_smbx.ko=work/charge-fix/1.0.11/qcom_smbx.ko +lib/modules/ln8000_charger.ko=work/charge-fix/1.0.11/ln8000_charger.ko" \
#   GBOS_VER=1.0.11NT PARTS="vendor system_ext product" bash scripts/release/patch_release.sh \
#     release/googlebook-nabu-v1.0.10 googlebook-nabu-v1.0.11NT scripts/release/hooks/v1.0.11.sh
set -euo pipefail
H=$(cd "$(dirname "$0")" && pwd)
export GBOS_VER=${GBOS_VER:-1.0.11NT}
bash "$H/version.sh" "$@"
