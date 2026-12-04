#!/usr/bin/env bash
# v0.4.10 (prova): Wi-Fi con band steering. Servizio gbos-wifi-btm (disable_btm=1 su ogni rete di wpa_supplicant) +
# regola SELinux perché wpa_supplicant risponda a wpa_cli del servizio; regione Wi-Fi IT impostata anche per l'Italia
# (senza un paese "utente", a ogni disconnessione il kernel tornava a WORLD). App 2.1.1.
# Uso: PARTS="vendor system_ext product" scripts/release/patch_release.sh release/googlebook-nabu-v0.4.9 googlebook-nabu-v0.4.10 $0
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../../.." && pwd); D=$1
VER=0.4.10
G=CL3B.260622.286.R2
case $2 in
  vendor)
    sed -i '/^ro.vendor.gbos.version=/d' "$D/build.prop"; echo "ro.vendor.gbos.version=$VER" >> "$D/build.prop"
    install -m 755 "$ROOT/scripts/wifi/gbos-wifi-btm.sh" "$D/bin/gbos-wifi-btm.sh"
    cat > "$D/etc/init/gbos-wifi-btm.rc" <<'EOR'
service gbos_wifi_btm /vendor/bin/gbos-wifi-btm.sh
    class main
    user root
    group root wifi
    seclabel u:r:vendor_qti_init_shell:s0
EOR
    chmod 644 "$D/etc/init/gbos-wifi-btm.rc"
    CIL=$D/etc/selinux/vendor_sepolicy.cil
    r="(allow hal_wifi_supplicant_default vendor_qti_init_shell (unix_dgram_socket (sendto)))"
    grep -qF "$r" "$CIL" || echo "$r" >> "$CIL"
    # paese Wi-Fi anche per l'Italia (era saltato perché uguale a quello del chip)
    sed -i '/\[ "$c" = IT \] && exit 0/d' "$D/bin/gbos-wifi-country.sh"
    grep -q '= IT ] && exit' "$D/bin/gbos-wifi-country.sh" && { echo "IT non tolto"; exit 1; } || true ;;
  system_ext)
    install -m 644 "$ROOT/apps/penstatus/GbosPenStatus.apk" "$D/priv-app/GbosPenStatus/GbosPenStatus.apk"
    sed -i '/^ro.build.display.id=/d' "$D/etc/build.prop"
    echo "ro.build.display.id=Googlebook OS $VER · Xiaomi Pad 5 ($G)" >> "$D/etc/build.prop" ;;
  product)
    sed -i '/^ro.build.display.id=/d' "$D/etc/build.prop"
    echo "ro.build.display.id=Googlebook OS $VER · Xiaomi Pad 5 ($G)" >> "$D/etc/build.prop" ;;
esac
