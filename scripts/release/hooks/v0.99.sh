#!/usr/bin/env bash
# v0.99 (candidata alla 1.0): base 0.5NT + kernel Flathub (scripts/kernel/flathub_release.sh) + quanto segue.
#  - Linux: finestre separate (gbos-wm + app com.gbos.linuxwindows in system_ext, privilegiata per aprire le finestre
#    da sfondo), Flathub (gbos-nsroot: radice in un namespace di mount, Bubblewrap funziona), GNOME Software,
#    tema scuro come Android, catalogo con le app Flatpak (gbos-linux.sh, gbos-catalog.sh, gbos-ota.sh)
#  - Fotocamere: moduli ricompilati per il kernel Flathub (usb_f_uvcb compreso), HAL webcam con orientamento 90
#    (scripts/camera/patch_usb_hal.py: anteprima dritta), gbos-uvcd con rotazione 180 disponibile
#  - Batteria: gbos-ota/gbos-torch/gbos-wifi-btm/gbos-kmsglog con meno risvegli, servizi Chromebook inutili fermati
#    (gbos-quiet.rc), powerhint.json per SM8150, Device helper 2.5.4 (ponte audio Linux senza tentativi a vuoto)
# Prima: bash scripts/kernel/build_flathub_kernel.sh; bash scripts/kernel/build_flathub_uvcb.sh;
#        bash apps/penstatus/build.sh; (cd apps/linuxwin && bash build.sh)
# Uso: GBOS_REPACK_DIR=$(mktemp -d work/build-0.99.XXXX) PARTS="system_dlkm vendor_dlkm vendor system_ext product" \
#      bash scripts/kernel/flathub_release.sh release/googlebook-nabu-v0.5NT googlebook-nabu-v0.99 \
#      scripts/release/hooks/v0.99.sh
set -euo pipefail
D=$1
H=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$H/../../.." && pwd)
W=$ROOT/work
KM=$(ls -d "$W"/kernel-flathub-out/staging/lib/modules/* | head -1)
export GBOS_VER=0.99
bash "$H/version.sh" "$@"
case $2 in
  vendor)
    # Linux
    install -m 755 "$ROOT/scripts/linux/gbos-linux.sh" "$D/bin/gbos-linux.sh"
    install -m 755 "$ROOT/scripts/linux/gbos-catalog.sh" "$D/bin/gbos-catalog.sh"
    for b in "$W/linux/gbos-wm/gbos-wm" "$W/linux/gbos-nsroot"; do
      file "$b" | grep -q "ARM aarch64" || { echo "manca $b (aarch64)"; exit 1; }
      install -m 755 "$b" "$D/etc/gbos-linux/$(basename "$b")"
    done
    # aggiornamenti, torcia, Wi-Fi, log del kernel (meno risvegli)
    install -m 755 "$ROOT/scripts/update/gbos-ota.sh" "$D/bin/gbos-ota.sh"
    install -m 755 "$ROOT/scripts/pen/gbos-torch.sh" "$D/bin/gbos-torch.sh"
    install -m 755 "$ROOT/scripts/wifi/gbos-wifi-btm.sh" "$D/bin/gbos-wifi-btm.sh"
    install -m 755 "$ROOT/scripts/debug/gbos-kmsglog.sh" "$D/bin/gbos-kmsglog.sh"
    install -m 644 "$ROOT/scripts/power/gbos-quiet.rc" "$D/etc/init/gbos-quiet.rc"
    install -m 644 "$ROOT/scripts/power/powerhint.json" "$D/etc/powerhint.json"
    # fotocamere: moduli del kernel Flathub (firmati con la sua chiave), gbos-uvcd, HAL con orientamento 90
    L=$D/lib64/gbos-camera/modules
    for f in "$L"/*.ko; do
      m=$(find "$KM" -name "$(basename "$f")" -type f | head -1)
      [ -n "$m" ] || { echo "manca $(basename "$f") fra i moduli Flathub"; exit 1; }
      tail -c 28 "$m" | grep -q "Module signature appended" || { echo "$m non firmato"; exit 1; }
      install -m 644 "$m" "$f"
    done
    echo "fotocamere: $(ls "$L"/*.ko | wc -l) moduli sostituiti"
    install -m 755 "$W/camera/libcamera/gbos-uvcd" "$D/bin/gbos-uvcd"
    python3 -I "$ROOT/scripts/camera/patch_usb_hal.py" \
      "$D/bin/hw/android.hardware.camera.provider-usb-service.android-desktop" ;;
  system_ext)
    install -m 644 "$ROOT/apps/penstatus/GbosPenStatus.apk" "$D/priv-app/GbosPenStatus/GbosPenStatus.apk"
    mkdir -p "$D/priv-app/GbosLinuxWindows"
    install -m 644 "$ROOT/apps/linuxwin/GbosLinuxWindows.apk" "$D/priv-app/GbosLinuxWindows/GbosLinuxWindows.apk"
    # permessi privilegiati: con l'enforce un permesso mancante qui blocca l'avvio
    P=$D/etc/permissions/privapp-permissions-gbos.xml
    grep -q 'com.gbos.devicehelper' "$P" || { echo "privapp-permissions-gbos.xml inatteso"; exit 1; }
    if ! grep -q 'com.gbos.linuxwindows' "$P"; then
      sed -i 's|</permissions>|    <privapp-permissions package="com.gbos.linuxwindows">\n        <permission name="android.permission.START_ACTIVITIES_FROM_BACKGROUND" />\n    </privapp-permissions>\n</permissions>|' "$P"
    fi
    grep -q 'package="com.gbos.linuxwindows"' "$P" || { echo "permessi di linuxwindows non scritti"; exit 1; } ;;
esac
