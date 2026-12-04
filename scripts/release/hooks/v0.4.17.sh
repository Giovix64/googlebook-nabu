#!/usr/bin/env bash
# v0.4.17: avvio più veloce, la boot animation compare ~15 s prima (era a ~33 s). Due attese bloccanti di init
# che non possono mai riuscire su nabu:
#   - vendor init.target.rc: "wait /dev/block/platform/soc/${ro.boot.bootdevice}" (5 s): col kernel mainline il
#     nodo è soc@0/...; tolta solo l'attesa (il symlink bootdevice resta com'era, per non cambiare i mount)
#   - system gscutil.rc: "wait /dev/tpm0 10" (10 s): il chip Titan/GSC dei Googlebook non c'è; gscutil parte
#     comunque e senza TPM esce subito (0,16 s), come prima dopo l'attesa
# Inoltre: schermo che si riaccendeva (bluetooth.power.suspend.hid_wake_up.enabled=false), luminosità automatica
# (gbos-ssc service: sensore "ambient_light", interruttore e tile Auto-brightness), schermata aggiornamenti senza
# getprop ogni secondo sul thread dell'interfaccia, audio: ADSP riavviato una volta a ogni avvio (scheda in
# ~2 s) e riprovato se la scheda manca (il gracchio a inizio flusso resta). Base 0.4.16 (rotazione automatica). App 2.2.6.
# Uso: PARTS="system vendor system_ext product" scripts/release/patch_release.sh \
#        release/googlebook-nabu-v0.4.16 googlebook-nabu-v0.4.17 $0
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../../.." && pwd); D=$1
VER=0.4.17
G=CL3B.260622.286.R2
case $2 in
  vendor)
    sed -i '/^ro.vendor.gbos.version=/d' "$D/build.prop"; echo "ro.vendor.gbos.version=$VER" >> "$D/build.prop"
    install -m 755 "$ROOT/scripts/update/gbos-ota.sh" "$D/bin/gbos-ota.sh"
    f=$D/etc/init/hw/init.target.rc
    sed -i '\|^    wait /dev/block/platform/soc/${ro.boot.bootdevice}$|d' "$f"
    ! grep -q 'wait /dev/block/platform/soc/' "$f" || { echo "attesa UFS non tolta"; exit 1; }
    # schermo che si riaccendeva da solo: il desktop accende lo schermo quando si (ri)collega un dispositivo HID
    # Bluetooth (la penna si ricollega appena spento lo schermo). PhoneWindowManager registra quel ricevitore solo
    # se questa proprietà è vera (bluetooth_config_prop, impostabile dalla vendor)
    sed -i '/^bluetooth.power.suspend.hid_wake_up.enabled=/d' "$D/build.prop"
    echo "bluetooth.power.suspend.hid_wake_up.enabled=false" >> "$D/build.prop"
    # gbos-ssc: rotazione + luminosità automatica nello stesso servizio
    install -m 755 "$ROOT/work/sensors/gbos-ssc" "$D/bin/gbos-ssc"
    # audio: un riavvio dell'ADSP a ogni avvio (scheda in ~2 s) e nuovi tentativi se la scheda manca
    install -m 755 "$ROOT/scripts/audio/gbos-audio-route.sh" "$D/bin/gbos-audio-route.sh"
    sed -i 's|^service gbos_ssc /vendor/bin/gbos-ssc rotate$|service gbos_ssc /vendor/bin/gbos-ssc service|' "$D/etc/init/gbos-ssc.rc"
    grep -q 'gbos-ssc service$' "$D/etc/init/gbos-ssc.rc" || { echo "gbos-ssc.rc non aggiornato"; exit 1; } ;;
  system)
    f=$D/system/etc/init/gscutil.rc; [ -f "$f" ] || f=$D/etc/init/gscutil.rc
    sed -i '\|^    wait /dev/tpm0 10$|d' "$f"
    ! grep -q 'wait /dev/tpm0' "$f" || { echo "attesa TPM non tolta"; exit 1; } ;;
  system_ext)
    install -m 644 "$ROOT/apps/penstatus/GbosPenStatus.apk" "$D/priv-app/GbosPenStatus/GbosPenStatus.apk"
    sed -i '/^ro.build.display.id=/d' "$D/etc/build.prop"
    echo "ro.build.display.id=Googlebook OS $VER · Xiaomi Pad 5 ($G)" >> "$D/etc/build.prop"
    sed -i -E "s|^(ro.system_ext.build.fingerprint=[^:]+:[^/]+/[^/]+/[0-9]+)[^:]*:|\\1.gbos$VER:|" "$D/etc/build.prop"
    grep -q "^ro.system_ext.build.fingerprint=.*\.gbos$VER:" "$D/etc/build.prop" || { echo "impronta non cambiata"; exit 1; } ;;
  product)
    sed -i '/^ro.build.display.id=/d' "$D/etc/build.prop"
    echo "ro.build.display.id=Googlebook OS $VER · Xiaomi Pad 5 ($G)" >> "$D/etc/build.prop" ;;
esac
