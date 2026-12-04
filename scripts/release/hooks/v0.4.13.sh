#!/usr/bin/env bash
# v0.4.13: l'app Device helper si aggiorna davvero. Android teneva in cache (/data/system/package_cache/<hash delle
# impronte>) la scansione vecchia dell'app (2.0.2): le impronte delle partizioni restavano quelle di Google e le date
# dei file sono fisse. Ora ro.system_ext.build.fingerprint contiene la versione Googlebook OS (non system/vendor:
# se diverse fra loro Android mostra "problema interno del dispositivo"), quindi a ogni release la cache si rifà.
# Batteria: la CPU restava in "performance" (il power HAL di mica chiede il governor "walt", che non esiste qui):
# gbos-ota applica la modalità di "Settings for tablet" (Performance / Balanced = schedutil / Battery saver con
# frequenze massime ridotte). Tolto vendor.cdsprpcd: senza il listener sul CDSP si riavviava ogni 100 ms
# (~8000 righe di log al minuto, CPU sempre sveglia).
# Boot animation ruotata di 90 (era capovolta con la tastiera). App 2.2.2. Uso: PARTS="vendor system_ext product" scripts/release/patch_release.sh \
#                  release/googlebook-nabu-v0.4.12 googlebook-nabu-v0.4.13 $0
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../../.." && pwd); D=$1
VER=0.4.13
G=CL3B.260622.286.R2
case $2 in
  vendor)
    sed -i '/^ro.vendor.gbos.version=/d' "$D/build.prop"; echo "ro.vendor.gbos.version=$VER" >> "$D/build.prop"
    install -m 755 "$ROOT/scripts/update/gbos-ota.sh" "$D/bin/gbos-ota.sh"
    rm -f "$D/etc/init/vendor.qti.cdsprpc-service.rc" ;;
  system_ext)
    install -m 644 "$ROOT/apps/penstatus/GbosPenStatus.apk" "$D/priv-app/GbosPenStatus/GbosPenStatus.apk"
    sed -i '/^ro.build.display.id=/d' "$D/etc/build.prop"
    echo "ro.build.display.id=Googlebook OS $VER · Xiaomi Pad 5 ($G)" >> "$D/etc/build.prop"
    # impronta con la versione: nuova cartella della cache dei pacchetti a ogni release (vedi sopra)
    sed -i -E "s|^(ro.system_ext.build.fingerprint=[^:]+:[^/]+/[^/]+/[0-9]+)[^:]*:|\\1.gbos$VER:|" "$D/etc/build.prop"
    grep -q "^ro.system_ext.build.fingerprint=.*\.gbos$VER:" "$D/etc/build.prop" || { echo "impronta non cambiata"; exit 1; } ;;
  product)
    # boot animation dritta con la tastiera attaccata (era capovolta con 270)
    sed -i 's/^ro.bootanim.set_orientation_0=.*/ro.bootanim.set_orientation_0=ORIENTATION_90/' "$D/etc/build.prop"
    grep -q '^ro.bootanim.set_orientation_0=ORIENTATION_90$' "$D/etc/build.prop" || { echo "orientamento non cambiato"; exit 1; }
    sed -i '/^ro.build.display.id=/d' "$D/etc/build.prop"
    echo "ro.build.display.id=Googlebook OS $VER · Xiaomi Pad 5 ($G)" >> "$D/etc/build.prop" ;;
esac
