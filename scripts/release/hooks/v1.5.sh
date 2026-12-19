#!/usr/bin/env bash
# 1.5 (stabile) = 1.0.19NT + Trasmissione schermo (Miracast).
#   - system_ext: app com.gbos.cast (apps/cast, privilegiata): sorgente Wi-Fi Display completa (Wi-Fi Direct,
#     RTSP 7236, H.264 CBP + AAC/LPCM in MPEG-TS su RTP). Android 16 non ha più il motore Miracast di sistema.
#     privapp-permissions: MODIFY_AUDIO_ROUTING + CAPTURE_AUDIO_OUTPUT (l'audio lascia gli altoparlanti e va allo
#     schermo). Con l'enforce un permesso privilegiato non elencato blocca l'avvio: se l'app ne chiede altri, vanno qui.
#   - vendor: gbos-ota.sh con files/ota/wfd (elemento WFD in wpa_supplicant, stato in wfd_status) e il riquadro
#     rapido "Trasmetti" di sistema sostituito da quello dell'app (cast_tile, una volta per utente).
# Compilare prima:  bash apps/cast/build.sh; bash apps/penstatus/build.sh (Device helper 2.6.13 col changelog 1.5)
# Uso:
#   GBOS_VER=1.5 PARTS="vendor system_ext product" bash scripts/release/patch_release.sh \
#     release/googlebook-nabu-v1.0.19NT googlebook-nabu-v1.5 scripts/release/hooks/v1.5.sh
set -euo pipefail
D=$1
H=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$H/../../.." && pwd)
export GBOS_VER=${GBOS_VER:-1.5}
bash "$H/version.sh" "$@"
case $2 in
  vendor)
    [ -f "$D/bin/gbos-ota.sh" ] || { echo "manca gbos-ota.sh in vendor"; exit 1; }
    install -m 755 "$ROOT/scripts/update/gbos-ota.sh" "$D/bin/gbos-ota.sh"
    # Wi-Fi Direct: gruppo su un'interfaccia sua, non su wlan0 (con 1 la connessione Miracast falliva)
    O=$D/etc/wifi/p2p_supplicant_overlay.conf
    grep -q '^p2p_no_group_iface=' "$O" || { echo "p2p_no_group_iface non trovato in $O"; exit 1; }
    sed -i 's/^p2p_no_group_iface=.*/p2p_no_group_iface=0/' "$O" ;;
  system_ext)
    [ -f "$D/priv-app/GbosPenStatus/GbosPenStatus.apk" ] || { echo "manca GbosPenStatus.apk in system_ext"; exit 1; }
    install -m 644 "$ROOT/apps/penstatus/GbosPenStatus.apk" "$D/priv-app/GbosPenStatus/GbosPenStatus.apk"   # 2.6.13, changelog 1.5
    A=$ROOT/apps/cast/GbosCast.apk
    [ -f "$A" ] || { echo "manca $A: bash apps/cast/build.sh"; exit 1; }
    mkdir -p "$D/priv-app/GbosCast"
    install -m 644 "$A" "$D/priv-app/GbosCast/GbosCast.apk"
    P=$D/etc/permissions/privapp-permissions-gbos.xml
    grep -q 'com.gbos.devicehelper' "$P" || { echo "privapp-permissions-gbos.xml inatteso"; exit 1; }
    if ! grep -q 'package="com.gbos.cast"' "$P"; then
      sed -i 's|</permissions>|    <privapp-permissions package="com.gbos.cast">\n        <permission name="android.permission.MODIFY_AUDIO_ROUTING" />\n        <permission name="android.permission.CAPTURE_AUDIO_OUTPUT" />\n    </privapp-permissions>\n</permissions>|' "$P"
    fi
    grep -q 'package="com.gbos.cast"' "$P" || { echo "permessi di com.gbos.cast non scritti"; exit 1; } ;;
esac
