#!/usr/bin/env bash
# Immagini di diagnostica per il primo avvio sul Xiaomi Pad 5 (nabu):
#   boot.img (header v3): kernel GKI di Google (mica) ricompresso gzip + ramdisk busybox
#   vendor_boot.img (v3): DTB di nabu + moduli SM8150/nabu compilati da noi
# Regole dell'ABL di nabu (README di nabu/6.14.11): header v3, dtbo cancellata,
# kernel + ramdisk sotto ~34 MiB.
#
# Output: work/nabu-debug/{boot.img,vendor_boot.img}
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
W=$ROOT/work
OUT=$W/nabu-debug
K=$W/kernel-nabu
KREL=$(grep -a -m1 -oE "Linux version [^ ]+" "$W/kernel/Image" | cut -d" " -f3)
rm -rf "$OUT"; mkdir -p "$OUT"

echo "== kernel ($KREL) -> gzip"
gzip -9 -n -c "$W/kernel/Image" > "$OUT/Image.gz"

echo "== ramdisk generico (busybox + init)"
R=$OUT/ramdisk; mkdir -p "$R/bin" "$R/etc"
cp "$ROOT/downloads/busybox/x/bin/busybox" "$R/bin/busybox"
cp "$ROOT/scripts/nabu/debug-init.sh" "$R/init"; chmod 755 "$R/init" "$R/bin/busybox"
(cd "$R" && find . | LC_ALL=C sort | cpio -o -H newc -R 0:0 --quiet | gzip -9 -n) > "$OUT/ramdisk.cpio.gz"

echo "== ramdisk vendor (moduli)"
V=$OUT/vendor_ramdisk; M=$V/lib/modules/$KREL; mkdir -p "$M"
cp "$K"/modules/*.ko "$M/"
# come INSTALL_MOD_STRIP di Android: via le info di debug, restano simboli e CRC
"$W/toolchain/clang-r536225/bin/llvm-strip" --strip-debug "$M"/*.ko
# MODULE_SIG_PROTECT: i moduli GKI (system_dlkm) devono essere le copie FIRMATE di Google,
# una nostra copia non firmata con lo stesso nome viene rifiutata ("exports protected symbol")
n=0; for f in "$W"/fs/system_dlkm/lib/modules/*.ko; do b=$(basename "$f"); [ -e "$M/$b" ] && n=$((n+1)); cp "$f" "$M/$b"; done
echo "  moduli GKI firmati di Google: $(ls "$W"/fs/system_dlkm/lib/modules/*.ko | wc -l) (di cui $n al posto dei nostri)"
# niente moduli di test/kunit
rm -f "$M"/*kunit*.ko "$M"/*_test.ko "$M"/*-test.ko
# touch e SPI GENI: da caricare solo dopo, a mano (vedi README nabu)
mkdir -p "$V/lib/modules-tardivi"; mv "$M"/nt36523_ts.ko "$M"/spi-geni-qcom.ko "$V/lib/modules-tardivi/" 2>/dev/null || true
# firmware (GPU, DSP, touch, BT, Wi-Fi) preparati da scripts/nabu/build_firmware.sh
mkdir -p "$V/lib/firmware" && cp -a "$W/nabu-firmware/." "$V/lib/firmware/"
depmod -b "$V" "$KREL"
echo "  moduli: $(ls "$M"/*.ko | wc -l)  alias: $(wc -l < "$M/modules.alias")"
(cd "$V" && find . | LC_ALL=C sort | cpio -o -H newc -R 0:0 --quiet | gzip -9 -n) > "$OUT/vendor_ramdisk.cpio.gz"

CMDLINE="console=ttyMSM0,115200n8 earlycon loglevel=7 printk.devkmsg=on ignore_loglevel clk_ignore_unused pd_ignore_unused kvm-arm.mode=none"

echo "== boot.img e vendor_boot.img (header v3, offset dello stock nabu)"
mkbootimg --header_version 3 --kernel "$OUT/Image.gz" --ramdisk "$OUT/ramdisk.cpio.gz" \
  --os_version 13.0.0 --os_patch_level 2026-10 -o "$OUT/boot.img"
mkbootimg --header_version 3 --vendor_boot "$OUT/vendor_boot.img" \
  --vendor_ramdisk "$OUT/vendor_ramdisk.cpio.gz" --dtb "$K/sm8150-xiaomi-nabu.dtb" \
  --vendor_cmdline "$CMDLINE" --pagesize 4096 --base 0x0 --kernel_offset 0x8000 \
  --ramdisk_offset 0x01000000 --tags_offset 0x100 --dtb_offset 0x01f00000

ls -l "$OUT"/*.img "$OUT"/*.gz
python3 -I - "$OUT" <<'EOF'
import os, sys
d = sys.argv[1]
k = os.path.getsize(f"{d}/Image.gz"); r = os.path.getsize(f"{d}/ramdisk.cpio.gz")
print(f"kernel+ramdisk = {(k+r)/2**20:.1f} MiB (limite ABL ~34 MiB): {'OK' if k + r < 34*2**20 else 'TROPPO GRANDE'}")
print(f"vendor_boot = {os.path.getsize(f'{d}/vendor_boot.img')/2**20:.1f} MiB (partizione 96 MiB)")
EOF
