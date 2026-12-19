#!/usr/bin/env bash
# v1.0.17NT, base 1.0.16 stabile (richiesta GitHub #10, terminale migliore):
#   - system_ext: Device helper 2.6.11, Terminale con schede (una shell ttyd per scheda), barra dei tasti (Esc, Tab,
#     Ctrl armabile, ^C ^D ^L ^Z, frecce, Home/End), selezione col dito + Copia/Incolla, scorciatoie da tastiera.
#   - vendor: gbos-linux.sh avvia ttyd con -s 9: chiudendo una scheda runuser riceve SIGKILL (SIGHUP lo ignorava e
#     runuser + bash restavano vivi per sempre).
#   - vendor_boot (moduli in work/rtc-fix/, dal kernel con patches/kernel 0069-0070 e CONFIG_NVMEM_SPMI_SDAM=m):
#     snd-soc-wm-adsp.ko (taratura Xiaomi per ognuno dei 4 altoparlanti), nvmem_qcom-spmi-sdam.ko (nuovo, nel
#     primo stadio prima di rtc-pm8xxx: l'RTC si registra, /dev/rtc0) e rtc-pm8xxx.ko (ora fuori 2026..2040 = non
#     valida: al primo avvio lo scostamento nella SDAM può essere a caso, visto 2072).
#   M=work/rtc-fix V=lib/modules/6.12.81-android16-6-g2bc1fb49dca3-ab16594713-4k
#   VB_DROP="+lib/modules/snd-soc-wm-adsp.ko=$M/snd-soc-wm-adsp.ko +lib/modules/rtc-pm8xxx.ko=$M/rtc-pm8xxx.ko \
#     +lib/modules/nvmem_qcom-spmi-sdam.ko=$M/nvmem_qcom-spmi-sdam.ko +$V/nvmem_qcom-spmi-sdam.ko=$M/nvmem_qcom-spmi-sdam.ko \
#     +lib/modules/modules.load=$M/modules.load +lib/modules/modules.dep=$M/modules.dep +$V/modules.dep=$M/modules.dep.ver" \
#   GBOS_VER=1.0.17NT PARTS="vendor system_ext product" bash scripts/release/patch_release.sh \
#     release/googlebook-nabu-v1.0.16 googlebook-nabu-v1.0.17NT scripts/release/hooks/v1.0.17.sh
set -euo pipefail
D=$1
H=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$H/../../.." && pwd)
export GBOS_VER=${GBOS_VER:-1.0.17NT}
bash "$H/version.sh" "$@"
case $2 in
  vendor)
    [ -f "$D/bin/gbos-linux.sh" ] || { echo "manca gbos-linux.sh in vendor"; exit 1; }
    install -m 755 "$ROOT/scripts/linux/gbos-linux.sh" "$D/bin/gbos-linux.sh" ;;
  system_ext)
    install -m 644 "$ROOT/apps/penstatus/GbosPenStatus.apk" "$D/priv-app/GbosPenStatus/GbosPenStatus.apk" ;;
esac
