#!/usr/bin/env bash
# v1.0.15NT (8/12), base 1.0.14 stabile:
#   - Wi-Fi Direct: vendor build.prop wifi.direct.interface=p2p-dev-wlan0 (ath10k non ha p2p0) + mac80211 che accetta
#     la registrazione dei frame AUTH sul P2P_DEVICE (patches/proposals/mac80211-p2p-device-auth.diff), via VB_DROP.
#   - qcom_smbx: caricatori USB-A da muro (DCP) a 5 V con ICL 2,2 A invece di 1,5 A (AICL attivo), via VB_DROP.
#   - system_ext: Device helper 2.6.9 (changelog 1.0.15).
# Moduli dalla stessa compilazione (build_flathub_kernel.sh modules, 7/12 18:48) in work/1.0.15-mods/:
#   M=work/1.0.15-mods; VB_DROP="+lib/modules/qcom_smbx.ko=$M/qcom_smbx.ko +lib/modules/mac80211.ko=$M/mac80211.ko \
#     +lib/modules/ath10k_core.ko=$M/ath10k_core.ko +lib/modules/ath10k_snoc.ko=$M/ath10k_snoc.ko" \
#   GBOS_VER=1.0.15NT PARTS="vendor system_ext product" bash scripts/release/patch_release.sh \
#     release/googlebook-nabu-v1.0.14 googlebook-nabu-v1.0.15NT scripts/release/hooks/v1.0.15.sh
set -euo pipefail
D=$1
H=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$H/../../.." && pwd)
export GBOS_VER=${GBOS_VER:-1.0.15NT}
bash "$H/version.sh" "$@"
case $2 in
  vendor)
    sed -i '/^wifi.direct.interface=/d' "$D/build.prop"; echo "wifi.direct.interface=p2p-dev-wlan0" >> "$D/build.prop" ;;
  system_ext)
    install -m 644 "$ROOT/apps/penstatus/GbosPenStatus.apk" "$D/priv-app/GbosPenStatus/GbosPenStatus.apk" ;;
esac
