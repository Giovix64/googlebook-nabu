#!/usr/bin/env bash
# Release con il kernel Flathub sopra una release esistente: boot.img (kernel), vendor_boot (moduli del primo stadio
# e DTB), system_dlkm e vendor_dlkm (moduli). Tutto il resto invariato.
# Uso: flathub_release.sh <release base> <nome nuovo> [hook aggiuntivo per vendor/system_ext/product]
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../.." && pwd); O=$ROOT/work/kernel-flathub-out
SRC=$1; NAME=$2; EXTRA=${3:-}
KM=$(ls -d "$O"/staging/lib/modules/* | head -1)
[ -f "$O/arch/arm64/boot/Image" ] && [ -d "$KM" ] || { echo "kernel non compilato"; exit 1; }
# moduli del primo stadio: file veri in lib/modules/ del ramdisk di vendor_boot
I=$SRC; [ -d "$SRC/images" ] && I=$SRC/images
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
unpack_bootimg --boot_img "$I/vendor_boot.img" --out "$T" >/dev/null
f=$(ls "$T" | grep -i ramdisk | head -1)
(gzip -dc "$T/$f" 2>/dev/null || lz4 -dc "$T/$f") | cpio -itv 2>/dev/null | awk '$1 ~ /^-/ {print $NF}' | \
  grep -E '^lib/modules/[^/]+\.ko$' > "$T/vb.txt"
VB=""
while IFS= read -r p; do
  m=$(find "$KM" -name "$(basename "$p")" -type f | head -1)
  [ -n "$m" ] || { echo "manca $(basename "$p") per vendor_boot"; exit 1; }
  VB="$VB +$p=$m"
done < "$T/vb.txt"
echo "vendor_boot: $(wc -l < "$T/vb.txt") moduli"
HOOK=$ROOT/scripts/release/hooks/flathub-kernel.sh
if [ -n "$EXTRA" ]; then
  cat > "$T/hook.sh" <<EOH
#!/usr/bin/env bash
set -euo pipefail
bash "$HOOK" "\$@"
bash "$EXTRA" "\$@"
EOH
  HOOK=$T/hook.sh
fi
GBOS_KMOD_DIR=$KM BOOT_KERNEL=$O/arch/arm64/boot/Image VB_DTB=$O/arch/arm64/boot/dts/qcom/sm8150-xiaomi-nabu.dtb \
VB_DROP="$VB" PARTS="${PARTS:-system_dlkm vendor_dlkm}" bash "$ROOT/scripts/release/patch_release.sh" "$SRC" "$NAME" "$HOOK"
