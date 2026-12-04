#!/usr/bin/env bash
# v0.4.20: CORREZIONE avvio bloccato + setup di Googlebook OS al posto di quello di Google + "Bentornato". App 2.3.0.
#
# Avvio bloccato (0.4.18, 0.4.19 via OTA, a caso anche 0.4.17): gbos-audio-route.sh riavviava l'ADSP a ogni avvio;
# se il codec WCD9340 era già in accensione, lo stop risvegliava SoundWire, il cui clock si comanda via SLIMbus in
# pieno riavvio dell'ADSP: scrittura appesa con il lock globale dei clock (clk_prepare) -> UFS, GPU, CPU bloccati,
# /data inaccessibile, sys.boot_completed mai. Tolto il riavvio all'avvio (resta quello di riserva a scheda assente).
#
# Il setup (SetupActivity nel Device helper, HOME + SETUP_WIZARD con priorità 10) sostituisce
# com.google.android.setupwizard e com.google.android.desktop.setupwizard, tolti dall'immagine (con loro sparisce
# il passaggio di aggiornamento forzato di Google). Sui tablet già configurati si disattiva da solo.
# Lingua di sistema dal setup: CHANGE_CONFIGURATION (privilegiato: privapp-permissions-gbos.xml, enforce!) e
# LocalePicker.updateLocales (API nascosta: hidden-api-whitelisted-app in sysconfig). Permesso e allowlist vanno
# nella stessa release dell'app che li usa, altrimenti con l'enforce il sistema non si avvia.
# Dopo un aggiornamento la vecchia WelcomeActivity è sostituita dal setup in modalità "Bentornato".
# Uso: PARTS="vendor system_ext product" scripts/release/patch_release.sh \
#        release/googlebook-nabu-v0.4.19 googlebook-nabu-v0.4.20 $0
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../../.." && pwd); D=$1
VER=0.4.20
G=CL3B.260622.286.R2
case $2 in
  vendor)
    sed -i '/^ro.vendor.gbos.version=/d' "$D/build.prop"; echo "ro.vendor.gbos.version=$VER" >> "$D/build.prop"
    install -m 755 "$ROOT/scripts/audio/gbos-audio-route.sh" "$D/bin/gbos-audio-route.sh"
    install -m 755 "$ROOT/scripts/update/gbos-ota.sh" "$D/bin/gbos-ota.sh"
    ! grep -q 'ADSP riavviato all.avvio' "$D/bin/gbos-audio-route.sh" || { echo "riavvio ADSP ancora presente"; exit 1; } ;;
  system_ext)
    install -m 644 "$ROOT/apps/penstatus/GbosPenStatus.apk" "$D/priv-app/GbosPenStatus/GbosPenStatus.apk"
    cat > "$D/etc/permissions/privapp-permissions-gbos.xml" <<'EOX'
<?xml version="1.0" encoding="utf-8"?>
<permissions>
    <privapp-permissions package="com.gbos.devicehelper">
        <permission name="android.permission.WRITE_SECURE_SETTINGS" />
        <permission name="android.permission.START_ACTIVITIES_FROM_BACKGROUND" />
        <permission name="android.permission.CHANGE_CONFIGURATION" />
    </privapp-permissions>
</permissions>
EOX
    chmod 644 "$D/etc/permissions/privapp-permissions-gbos.xml"
    mkdir -p "$D/etc/sysconfig"
    cat > "$D/etc/sysconfig/gbos.xml" <<'EOX'
<?xml version="1.0" encoding="utf-8"?>
<!-- Device helper: lingua di sistema dal setup (com.android.internal.app.LocalePicker) -->
<config>
    <hidden-api-whitelisted-app package="com.gbos.devicehelper" />
</config>
EOX
    chmod 644 "$D/etc/sysconfig/gbos.xml"
    rm -rf "$D/priv-app/SetupWizardDesktopPrebuilt_cl3b"
    sed -i '/^ro.build.display.id=/d' "$D/etc/build.prop"
    echo "ro.build.display.id=Googlebook OS $VER · Xiaomi Pad 5 ($G)" >> "$D/etc/build.prop"
    sed -i -E "s|^(ro.system_ext.build.fingerprint=[^:]+:[^/]+/[^/]+/[0-9]+)[^:]*:|\\1.gbos$VER:|" "$D/etc/build.prop"
    grep -q "^ro.system_ext.build.fingerprint=.*\.gbos$VER:" "$D/etc/build.prop" || { echo "impronta non cambiata"; exit 1; } ;;
  product)
    rm -rf "$D/priv-app/SetupWizardPrebuilt_cl3b"
    sed -i '/^ro.build.display.id=/d' "$D/etc/build.prop"
    echo "ro.build.display.id=Googlebook OS $VER · Xiaomi Pad 5 ($G)" >> "$D/etc/build.prop" ;;
esac
