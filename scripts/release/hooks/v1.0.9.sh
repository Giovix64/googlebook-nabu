#!/usr/bin/env bash
# v1.0.9 (prossima build), base 1.0.8:
#  - issue GitHub #9: GMS/Play Store dell'utente 0 (headless) fuori dalla VPN del desktop -> gbos-ota (vpn_user0)
#    aggiunge le app dell'utente 0 (uid 10000-19999) alla rete VPN con ndc quando compare un'interfaccia tun.
#  - installazione di Linux ferma all'80% (issue GitHub): inside() di gbos-linux usava env -i e perdeva
#    DEBIAN_FRONTEND -> debconf in dialog, keyboard-configuration aspettava una risposta. Ora noninteractive in
#    inside(), preseed della tastiera e dpkg --configure -a prima di apt (sblocca chi era rimasto a metà).
# Uso: GBOS_VER=1.0.9NT PARTS="vendor system_ext product" bash scripts/release/patch_release.sh \
#        release/googlebook-nabu-v1.0.8 googlebook-nabu-v1.0.9NT scripts/release/hooks/v1.0.9.sh
set -euo pipefail
D=$1
H=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$H/../../.." && pwd)
export GBOS_VER=${GBOS_VER:-1.0.9NT}
bash "$H/version.sh" "$@"
case $2 in
  vendor)
    install -m 755 "$ROOT/scripts/linux/gbos-linux.sh" "$D/bin/gbos-linux.sh"
    install -m 755 "$ROOT/scripts/update/gbos-ota.sh" "$D/bin/gbos-ota.sh"
    grep -q "vpn_user0" "$D/bin/gbos-ota.sh" || { echo "gbos-ota senza vpn_user0"; exit 1; }
    grep -q "env -i HOME=/root DEBIAN_FRONTEND=noninteractive" "$D/bin/gbos-linux.sh" || { echo "gbos-linux senza noninteractive"; exit 1; }
    grep -q "^bluetooth.power.suspend.disconnect_acl.enabled=false" "$D/build.prop" || { echo "base senza fix Bluetooth"; exit 1; } ;;
  system_ext)
    install -m 644 "$ROOT/apps/penstatus/GbosPenStatus.apk" "$D/priv-app/GbosPenStatus/GbosPenStatus.apk" ;;
esac
