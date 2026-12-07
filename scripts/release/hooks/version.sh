#!/usr/bin/env bash
# Promozione di una release a un altro canale SENZA altre modifiche: cambia solo la versione (build.prop,
# display id, impronta). Es. 0.4.26NT provata -> 0.4.26E, poi -> 0.4.26 stabile; l'incrementale è di pochi KB.
# Uso: GBOS_VER=0.4.26E PARTS="vendor system_ext product" scripts/release/patch_release.sh \
#        release/googlebook-nabu-v0.4.26NT googlebook-nabu-v0.4.26E scripts/release/hooks/version.sh
# Poi: aggiornare "fixed"/"since" in docs/known-issues.json se serve e pubblicare con publish.sh.
set -euo pipefail
D=$1; VER=${GBOS_VER:?GBOS_VER=versione nuova (x.y.z, x.y.zE, x.y.zNT)}
# build Google dalla partizione stessa (system_ext/product), così vale anche dopo un rebase
G=$(grep -hm1 -E "^ro\.(system_ext|product)\.build\.id=" "$D/etc/build.prop" 2>/dev/null | cut -d= -f2 || true)
G=${G:-CL3B.260622.286.R2}
case $2 in
  vendor)
    sed -i '/^ro.vendor.gbos.version=/d' "$D/build.prop"; echo "ro.vendor.gbos.version=$VER" >> "$D/build.prop" ;;
  system_ext)
    sed -i '/^ro.build.display.id=/d' "$D/etc/build.prop"
    echo "ro.build.display.id=Googlebook OS $VER · Xiaomi Pad 5 ($G)" >> "$D/etc/build.prop"
    sed -i -E "s|^(ro.system_ext.build.fingerprint=[^:]+:[^/]+/[^/]+/[0-9]+)[^:]*:|\\1.gbos$VER:|" "$D/etc/build.prop"
    grep -q "^ro.system_ext.build.fingerprint=.*\.gbos$VER:" "$D/etc/build.prop" || { echo "impronta non cambiata"; exit 1; } ;;
  product)
    sed -i '/^ro.build.display.id=/d' "$D/etc/build.prop"
    echo "ro.build.display.id=Googlebook OS $VER · Xiaomi Pad 5 ($G)" >> "$D/etc/build.prop" ;;
esac
