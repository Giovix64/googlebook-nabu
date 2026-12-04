#!/usr/bin/env bash
# v0.3.0: Bluetooth a schermo spento (wakelock del ponte con collegamenti attivi), "Settings for tablet"
# (DPI, cover), il nostro updater in Impostazioni > Aggiornamento di sistema, numero build personalizzato,
# schermata di benvenuto dopo gli aggiornamenti.
# Uso: PARTS="vendor system_ext" scripts/release/patch_release.sh <release v0.2.11> googlebook-nabu-v0.3.0 $0
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../../.." && pwd); D=$1
VER=0.3.0
case $2 in
  vendor)
    sed -i '/^ro.vendor.gbos.version=/d' "$D/build.prop"; echo "ro.vendor.gbos.version=$VER" >> "$D/build.prop"
    aarch64-linux-gnu-gcc -static -O2 -o "$D/bin/gbos-btbridge" "$ROOT/scripts/bt/gbos-btbridge.c" 2>&1 | grep -v "warning: Using" || true
    chmod 755 "$D/bin/gbos-btbridge"
    bash "$ROOT/scripts/update/install_ota.sh" "$D"
    # gbos-ota esegue "wm density": cmd passa al server di sistema i propri file (stdin/out) e un callback
    CIL=$D/etc/selinux/vendor_sepolicy.cil
    for r in "(allow system_server_202604 vendor_qti_init_shell (fd (use)))" \
             "(allow system_server_202604 vendor_qti_init_shell (fifo_file (read write getattr)))" \
             "(allow system_server_202604 vendor_qti_init_shell (binder (call transfer)))"; do
      grep -qF "$r" "$CIL" || echo "$r" >> "$CIL"
    done ;;
  system_ext)
    # Device helper diventa app privilegiata (priorità sull'intent di Aggiornamento di sistema, permessi)
    rm -rf "$D/app/GbosPenStatus"
    mkdir -p "$D/priv-app/GbosPenStatus" "$D/etc/permissions"
    install -m 644 "$ROOT/apps/penstatus/GbosPenStatus.apk" "$D/priv-app/GbosPenStatus/GbosPenStatus.apk"
    cat > "$D/etc/permissions/privapp-permissions-gbos.xml" <<'EOX'
<?xml version="1.0" encoding="utf-8"?>
<permissions>
    <privapp-permissions package="com.gbos.devicehelper">
        <permission name="android.permission.WRITE_SECURE_SETTINGS" />
        <permission name="android.permission.START_ACTIVITIES_FROM_BACKGROUND" />
    </privapp-permissions>
</permissions>
EOX
    chmod 644 "$D/etc/permissions/privapp-permissions-gbos.xml"
    # numero build in Impostazioni > Informazioni
    G=$(grep -m1 '^ro.build.id=' "$ROOT/work/repack/system/system/build.prop" 2>/dev/null | cut -d= -f2 || true)
    [ -n "$G" ] || G=CL3B.260622.286.R2
    sed -i '/^ro.build.display.id=/d' "$D/etc/build.prop"
    echo "ro.build.display.id=Googlebook OS $VER · Xiaomi Pad 5 ($G)" >> "$D/etc/build.prop" ;;
esac
