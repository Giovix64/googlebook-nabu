#!/usr/bin/env bash
# Fase 2, passo 1: initrd minimo per avviare il kernel GKI di mica in QEMU
# e arrivare al first-stage init di Android con il disco di mica su virtio-blk.
#
# Output: work/qemu/stage1/{Image,initrd.img}
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/../.." && pwd)
W=$ROOT/work
OUT=$W/qemu/stage1
STAGE=$OUT/rootfs
rm -rf "$OUT"
mkdir -p "$STAGE/lib/modules"

# Kernel GKI di mica, non compresso
cp "$W/kernel/Image" "$OUT/Image"

# 1) ramdisk generico (init_boot): init di Android
cp -a "$W/ramdisk/init_boot/." "$STAGE/"

# 2) parte vendor: fstab e binari del primo stadio di mica
cp -a "$W/ramdisk/vendor_ramdisk00/first_stage_ramdisk" "$STAGE/"

# 3) moduli virtio firmati da Google presi da system_dlkm, al posto dei 108 moduli Qualcomm
MODS=(virtio_pci_legacy_dev virtio_pci_modern_dev virtio_pci virtio_blk virtio_console)
: > "$STAGE/lib/modules/modules.load"
: > "$STAGE/lib/modules/modules.dep"
for m in "${MODS[@]}"; do
  cp "$W/fs/system_dlkm/lib/modules/$m.ko" "$STAGE/lib/modules/"
  echo "$m.ko" >> "$STAGE/lib/modules/modules.load"
done
cat > "$STAGE/lib/modules/modules.dep" <<'EOF'
/lib/modules/virtio_pci_legacy_dev.ko:
/lib/modules/virtio_pci_modern_dev.ko:
/lib/modules/virtio_pci.ko: /lib/modules/virtio_pci_modern_dev.ko /lib/modules/virtio_pci_legacy_dev.ko
/lib/modules/virtio_blk.ko:
/lib/modules/virtio_console.ko:
EOF
: > "$STAGE/lib/modules/modules.softdep"
: > "$STAGE/lib/modules/modules.alias"

# cpio newc con proprietario root
(cd "$STAGE" && find . | LC_ALL=C sort | cpio -o -H newc -R 0:0 --quiet) > "$OUT/initrd.cpio"

# bootconfig: i parametri androidboot.* che di solito mette il bootloader
python3 -I "$ROOT/scripts/mkbootconfig.py" "$OUT/initrd.cpio" "$OUT/initrd.img" \
  androidboot.hardware=android-desktop \
  androidboot.hardware.platform=android-desktop \
  androidboot.boot_devices=4010000000.pcie \
  androidboot.slot_suffix=_a \
  androidboot.force_normal_boot=1 \
  androidboot.verifiedbootstate=orange \
  androidboot.vbmeta.device_state=unlocked \
  androidboot.selinux=permissive \
  androidboot.serialconsole=1 \
  androidboot.console=ttyAMA0 \
  androidboot.load_modules_parallel=false

rm "$OUT/initrd.cpio"
ls -l "$OUT"
