#!/usr/bin/env bash
# 1.5.2NT = 1.5 + correzioni del 14/12 (la 1.5.1NT pubblicata alle 19:20 non aveva hid_wake_up né rpmh;
# incrementale da lei con release/googlebook-nabu-v1.5.1NT-pub, ricostruzione verificata identica bit per bit):
#   - vendor: usr/idc/Vendor_1915_Product_4d81.idc (penna Xiaomi come dispositivo interno: il suo ricollegamento non
#     accende più lo schermo; in custodia 150 ricollegamenti in un giorno, tablet scarico e caldo)
#   - vendor: bluetooth.power.suspend.hid_wake_up.enabled=false. Era la vera causa dello schermo che si accendeva
#     (log: "Waking up ... reason=WAKE_REASON_WAKE_MOTION, details=android.policy:BLUETOOTH_DEVICE_CONNECTED"):
#     Android accende lo schermo a ogni collegamento di un dispositivo Bluetooth HID, e la penna si ricollega
#     pochi secondi dopo ogni spegnimento dello schermo. Il collegamento resta (disconnect_acl=false, 1.0.8).
#   - vendor: gbos-linux.sh con installazione senza rete (archivio completo con /etc/gbos-linux-offline: niente apt)
#     e build-offline (archivio completo costruito sul tablet in una cartella di prova)
#   - vendor_boot: snd-soc-cs35l41.ko e -i2c.ko con la patch 0076 (VPBR come Xiaomi: protezione dal calo di tensione
#     della batteria; senza, al volume massimo il tablet si spegneva). CRC verificati con lib e wm-adsp della 1.5.
#   - vendor_boot: qcom_rpmh.ko con la patch 0077 (niente panic quando l'RSC risponde dopo il timeout, visto in
#     sospensione il 14/12). CRC dei simboli esportati copiati dal modulo della release (work/rpmh-fix/).
#   - system_ext: Device helper 2.6.15 (changelog 1.5.2; Installa da file per Linux offline, download di Linux che riprende,
#     changelog 1.5.1)
# Compilare prima: bash apps/penstatus/build.sh
# Uso:
#   GBOS_VER=1.5.2NT PARTS="vendor system_ext" \
#   VB_DROP="+lib/modules/snd-soc-cs35l41.ko=work/vpbr-fix/snd-soc-cs35l41.ko +lib/modules/snd-soc-cs35l41-i2c.ko=work/vpbr-fix/snd-soc-cs35l41-i2c.ko +lib/modules/qcom_rpmh.ko=work/rpmh-fix/qcom_rpmh.ko" \
#     bash scripts/release/patch_release.sh release/googlebook-nabu-v1.5 googlebook-nabu-v1.5.2NT scripts/release/hooks/v1.5.2NT.sh
set -euo pipefail
D=$1
H=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$H/../../.." && pwd)
export GBOS_VER=${GBOS_VER:-1.5.2NT}
bash "$H/version.sh" "$@"
case $2 in
  vendor)
    [ -f "$D/bin/gbos-linux.sh" ] || { echo "manca gbos-linux.sh in vendor"; exit 1; }
    install -m 755 "$ROOT/scripts/linux/gbos-linux.sh" "$D/bin/gbos-linux.sh"
    grep -q '^bluetooth.power.suspend.hid_wake_up.enabled=' "$D/build.prop" || { echo "hid_wake_up non trovato"; exit 1; }
    sed -i 's/^bluetooth.power.suspend.hid_wake_up.enabled=.*/bluetooth.power.suspend.hid_wake_up.enabled=false/' "$D/build.prop"
    mkdir -p "$D/usr/idc"
    install -m 644 "$ROOT/scripts/pen/idc/Vendor_1915_Product_4d81.idc" "$D/usr/idc/Vendor_1915_Product_4d81.idc" ;;
  system_ext)
    [ -f "$D/priv-app/GbosPenStatus/GbosPenStatus.apk" ] || { echo "manca GbosPenStatus.apk in system_ext"; exit 1; }
    unzip -p "$ROOT/apps/penstatus/GbosPenStatus.apk" assets/changelog.txt | head -1 | grep -q '^## 1.5.2$' \
      || { echo "Device helper senza il changelog 1.5.2: bash apps/penstatus/build.sh"; exit 1; }
    install -m 644 "$ROOT/apps/penstatus/GbosPenStatus.apk" "$D/priv-app/GbosPenStatus/GbosPenStatus.apk" ;;   # 2.6.15
esac
