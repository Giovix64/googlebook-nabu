#!/usr/bin/env bash
# v1.0.13 (6/12):
#   - qcom_fg: carica nel fuel gauge il profilo batteria Xiaomi (Sunwoda 8720 mAh); prima girava col profilo OTP
#     generico (3510 mAh) e il livello saliva ~2,5x troppo in fretta (patches/proposals/qcom_fg-nabu-profile.diff,
#     modulo in work/fg-profile/, VB_DROP).
#   - gbos-ota: cm_check (Luce notturna / filtri colore -> composizione tutta in GPU, niente lampeggio) e root
#     facoltativo KernelSU Next (root_cmd/root_status, boot-root.img nel vendor).
#   - vendor: /vendor/etc/gbos-root/boot-root.img dal boot.img di questa release (scripts/root/make_boot_root.py,
#     ksuinit + kernelsu.ko v3.4.2 da work/root/); ro.soc.model=SM8150 ("CPU info" non più unknown).
#   - system_ext: Device helper 2.6.6 (gruppo Root, link al manager KernelSU Next).
# Base 1.0.12NT (boot.img invariato, quindi boot-root da quello):
#   VB_DROP="+lib/modules/qcom_fg.ko=work/fg-profile/qcom_fg.ko" \
#   GBOS_VER=1.0.13NT PARTS="vendor system_ext product" bash scripts/release/patch_release.sh \
#     release/googlebook-nabu-v1.0.12NT googlebook-nabu-v1.0.13NT scripts/release/hooks/v1.0.13.sh
set -euo pipefail
D=$1
H=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$H/../../.." && pwd)
export GBOS_VER=${GBOS_VER:-1.0.13NT}
BASE=${GBOS_BASE:-$ROOT/release/googlebook-nabu-v1.0.12NT}
bash "$H/version.sh" "$@"
case $2 in
  vendor)
    install -m 755 "$ROOT/scripts/update/gbos-ota.sh" "$D/bin/gbos-ota.sh"
    grep -q '^cm_check()' "$D/bin/gbos-ota.sh" || { echo "gbos-ota senza cm_check"; exit 1; }
    grep -q '^root_apply()' "$D/bin/gbos-ota.sh" || { echo "gbos-ota senza root"; exit 1; }
    grep -q 'request.run' "$D/bin/gbos-ota.sh" || { echo "gbos-ota senza OTA in background"; exit 1; }
    sed -i '/^ro.soc.model=/d' "$D/build.prop"; echo "ro.soc.model=SM8150" >> "$D/build.prop"
    mkdir -p "$D/etc/gbos-root"
    python3 -I "$ROOT/scripts/root/make_boot_root.py" "$BASE/boot.img" "$ROOT/work/root/ksuinit" \
      "$ROOT/work/root/kernelsu.ko" "$D/etc/gbos-root/boot-root.img"
    chmod 644 "$D/etc/gbos-root/boot-root.img"   # etichetta: build_erofs.py la eredita da /vendor/etc
    [ "$(stat -c %s "$D/etc/gbos-root/boot-root.img")" -gt 1000000 ] || { echo "boot-root.img vuoto"; exit 1; } ;;
  system_ext)
    install -m 644 "$ROOT/apps/penstatus/GbosPenStatus.apk" "$D/priv-app/GbosPenStatus/GbosPenStatus.apk" ;;
esac
