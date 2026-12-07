#!/usr/bin/env bash
# v1.0.8: Bluetooth a schermo spento. Il modulo Bluetooth del desktop (AdapterSuspend) alla sospensione chiudeva tutti
# i collegamenti (bluetooth.power.suspend.disconnect_acl, predefinito vero): cuffie/casse si staccavano e la musica si
# fermava, tastiere e mouse si scollegavano. Ora i collegamenti restano; e hid_wake_up torna vero (spento nella 0.4.17
# perché lo schermo si riaccendeva, ma la causa era un'altra: Gio). Provato sul tablet con setprop (5/12/2026).
# Device helper ricompilato per il changelog. Base 1.0.7:
#   GBOS_VER=1.0.8NT PARTS="vendor system_ext product" bash scripts/release/patch_release.sh \
#     release/googlebook-nabu-v1.0.7 googlebook-nabu-v1.0.8NT scripts/release/hooks/v1.0.8.sh
set -euo pipefail
D=$1
H=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$H/../../.." && pwd)
export GBOS_VER=${GBOS_VER:-1.0.8NT}
bash "$H/version.sh" "$@"
case $2 in
  vendor)
    # bluetooth_config_prop, impostabili dalla vendor; lette all'accensione del Bluetooth
    sed -i '/^bluetooth.power.suspend.hid_wake_up.enabled=/d; /^bluetooth.power.suspend.disconnect_acl.enabled=/d' "$D/build.prop"
    echo "bluetooth.power.suspend.hid_wake_up.enabled=true" >> "$D/build.prop"
    echo "bluetooth.power.suspend.disconnect_acl.enabled=false" >> "$D/build.prop"
    grep -q "^bluetooth.power.suspend.disconnect_acl.enabled=false" "$D/build.prop" || { echo "proprietà Bluetooth mancante"; exit 1; } ;;
  system_ext)
    install -m 644 "$ROOT/apps/penstatus/GbosPenStatus.apk" "$D/priv-app/GbosPenStatus/GbosPenStatus.apk" ;;
esac
