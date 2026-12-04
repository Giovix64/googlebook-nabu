#!/usr/bin/env bash
# v0.4.0:
#  - speaker: snd-soc-cs35l41.ko con slot TDM da 32 bit (patches/kernel/0043), via VB_DROP in vendor_boot
#  - sicurezza: niente adb via rete, adb con autorizzazione (ro.adb.secure=1; la chiave del PC di sviluppo è in
#    /adb_keys del ramdisk), shell di root solo su richiesta: setprop debug.gbos.rootshell 1 da adb autorizzato
#    (le app non possono impostare debug.*), setprop debug.gbos.rootshell 0 per spegnerla
#  - app 2.0.2 (changelog 0.4.0 nella schermata di benvenuto)
# Uso:
#   VB_DROP="+lib/modules/snd-soc-cs35l41.ko=<modulo>" PARTS="vendor system_ext product" \
#     scripts/release/patch_release.sh release/googlebook-nabu-v0.3.1 googlebook-nabu-v0.4.0 $0
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../../.." && pwd); D=$1
VER=0.4.0
G=$(grep -m1 '^ro.build.id=' "$ROOT/work/repack/system/system/build.prop" 2>/dev/null | cut -d= -f2 || true)
[ -n "$G" ] || G=CL3B.260622.286.R2
case $2 in
  vendor)
    sed -i '/^ro.vendor.gbos.version=/d' "$D/build.prop"; echo "ro.vendor.gbos.version=$VER" >> "$D/build.prop"
    cat > "$D/etc/init/gbos-debug-root.rc" <<'EOR'
# shell di root per lo sviluppo, spenta di default (127.0.0.1:2323, dal PC: adb forward tcp:2323 tcp:2323)
# accensione da adb autorizzato: setprop debug.gbos.rootshell 1  (spegnimento: 0)
service gbos_rootshell /vendor/bin/gbos/telnetd -F -b 127.0.0.1 -p 2323 -l /vendor/bin/gbos/sh
    disabled
    user root
    group root
    seclabel u:r:vendor_qti_init_shell:s0

on property:debug.gbos.rootshell=1
    start gbos_rootshell

on property:debug.gbos.rootshell=0
    stop gbos_rootshell
EOR
    chmod 644 "$D/etc/init/gbos-debug-root.rc" ;;
  system_ext)
    install -m 644 "$ROOT/apps/penstatus/GbosPenStatus.apk" "$D/priv-app/GbosPenStatus/GbosPenStatus.apk"
    sed -i -e '/^service.adb.listen_addrs=/d' -e '/^ro.adb.secure=/d' \
           -e '/adb anche via rete USB/d' -e '/DEBUG: adb senza autorizzazione/d' "$D/etc/build.prop"
    echo "ro.adb.secure=1" >> "$D/etc/build.prop"
    sed -i '/^ro.build.display.id=/d' "$D/etc/build.prop"
    echo "ro.build.display.id=Googlebook OS $VER · Xiaomi Pad 5 ($G)" >> "$D/etc/build.prop" ;;
  product)
    sed -i '/^ro.build.display.id=/d' "$D/etc/build.prop"
    echo "ro.build.display.id=Googlebook OS $VER · Xiaomi Pad 5 ($G)" >> "$D/etc/build.prop" ;;
esac
# nessun'altra partizione deve riaprire adb via rete o togliere l'autorizzazione
if grep -rsE '^(service.adb.listen_addrs|ro.adb.secure=0)' "$D"/build.prop "$D"/etc/build.prop "$D"/default.prop 2>/dev/null; then
  echo "ERRORE: proprietà di debug ancora presenti in $2"; exit 1
fi
