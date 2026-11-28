#!/usr/bin/env bash
# Fase 2, passo 2: disco e initrd di mica adattati alla macchina virtuale.
#
#  - vendor: niente Trusty (VM di sicurezza via pKVM, assente in QEMU e su nabu);
#    al suo posto KeyMint e Gatekeeper software presi da Cuttlefish.
#  - super: ricostruito con lpmake (vendor cresce), tutto il resto identico.
#  - disco: copia reflink (istantanea su btrfs) dell'immagine recovery con il nuovo super.
#  - initrd: vendor montato senza AVB, bootconfig senza hypervisor.
#
# Output in work/vm/: disk.raw, Image, initrd.img
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/../.." && pwd)
W=$ROOT/work
VM=$W/vm
CF=$W/cf
IMG=$ROOT/downloads/mica/android-desktop_signed_recovery_image.bin
SUPER_OFF=176160768          # offset di "super" nella GPT dell'immagine mica
SUPER_SIZE=12884901888
mkdir -p "$VM"

echo "== vendor"
rm -rf "$VM/vendor"
cp -a --reflink=auto "$W/fs/vendor" "$VM/vendor"
V=$VM/vendor
# 1) via Trusty, StrongBox (GSC) e Weaver
rm -f "$V/etc/init/android.hardware.gatekeeper-service.trusty.rc" \
      "$V/etc/init/android.hardware.security.secretkeeper.trusty.desktop.rc" \
      "$V/etc/init/android.hardware.weaver-service.android-desktop.rc" \
      "$V/etc/init/trusty_vm_cid.rc" \
      "$V/etc/vintf/manifest/android.hardware.gatekeeper-service.trusty.xml" \
      "$V/etc/vintf/manifest/android.hardware.security.secretkeeper.trusty.xml" \
      "$V/etc/vintf/manifest/android.hardware.weaver-service.android-desktop.xml" \
      "$V/apex/com.android.hardware.keymint.strongbox.desktop.apex"
# 2) KeyMint e Gatekeeper software (APEX firmati di Cuttlefish, etichette già nella policy di mica)
cp "$CF/vendor/apex/com.android.hardware.keymint.rust_nonsecure.apex" "$V/apex/"
cp "$CF/vendor/apex/com.android.hardware.gatekeeper.nonsecure.apex" "$V/apex/"
# 3) niente hypervisor: nessuna regola di avvio della VM Trusty corrisponde a "false"
sed -i 's/^ro.boot.hypervisor.protected_vm.supported=.*/ro.boot.hypervisor.protected_vm.supported=false/' "$V/build.prop"
# 4) vendor_modprobe.sh segnala "moduli pronti" solo se il primo modulo Qualcomm si carica:
#    senza moduli X1E (VM, nabu) init resta per sempre su wait_for_prop in post-fs-data.
sed -i 's/^exit 1$/setprop vendor.all.modules.ready 1\nexit 1/' "$V/bin/vendor_modprobe.sh"
grep -c 'setprop vendor.all.modules.ready 1' "$V/bin/vendor_modprobe.sh"
# 5) servizi legati a hardware Google che non c'è (chip GSC/TPM)
cat > "$V/etc/init/gbos-nabu.rc" <<'EOF'
# Googlebook OS su hardware non Google (VM / Xiaomi Pad 5): niente chip GSC.
on early-init
    stop android.system.desktop.security.gscd
EOF

# 6) SOLO VM: grafica software al posto dello stack Adreno/QTI.
#    virtio-gpu (2D) + minigbm + SwiftShader Vulkan ("pastel") + ANGLE = modalità
#    guest_swiftshader di Cuttlefish. Su nabu qui ci andranno msm DRM + Turnip.
if [ "${GBOS_VM_GRAPHICS:-1}" = 1 ]; then
  rm -f "$V/etc/init/vendor.qti.hardware.display.allocator-service.rc" \
        "$V/etc/vintf/manifest/vendor.qti.hardware.display.allocator-service.xml" \
        "$V/etc/vintf/manifest/mapper.qti.xml"
  cp "$CF/vendor/apex/com.google.cf.gralloc.apex" "$CF/vendor/apex/com.google.cf.vulkan.apex" "$V/apex/"
  cp "$CF/vendor/lib64/hw/mapper.minigbm.so" "$V/lib64/hw/"
  cp "$CF/vendor/lib64/libminigbm_gralloc.so" "$V/lib64/"
  cat > "$V/etc/vintf/manifest/mapper.minigbm.xml" <<'EOF'
<manifest version="9.0" type="device">
    <hal format="native">
        <name>mapper</name>
        <fqname>@5.0/minigbm</fqname>
    </hal>
</manifest>
EOF
  sed -i 's/^ro.hardware.vulkan=.*/ro.hardware.vulkan=pastel/' "$V/build.prop"
  grep -q '^ro.hardware.vulkan=pastel' "$V/build.prop" || echo 'ro.hardware.vulkan=pastel' >> "$V/build.prop"
fi

# 7) audio: l'HAL Qualcomm desktop ("DRAS", audio.desktop-arpal) cerca il DSP audio di X1E,
#    crasha, e system_server resta bloccato su AudioService finché il watchdog lo uccide.
#    Al suo posto l'HAL audio AIDL generico di Cuttlefish (uscite stub/r_submix).
#    Su nabu sarà il punto di partenza prima del vero audio (CS35L41 + q6).
if [ "${GBOS_GENERIC_AUDIO:-1}" = 1 ]; then
  rm -f "$V/apex/com.android.hardware.audio.desktop-arpal.apex"
  cp "$CF/vendor/apex/com.android.hardware.audio.apex" "$V/apex/"
  for f in audio_policy_configuration.xml primary_audio_policy_configuration.xml \
           r_submix_audio_policy_configuration.xml bluetooth_with_le_audio_policy_configuration_7_0.xml \
           audio_policy_volumes.xml default_volume_tables.xml audio_effects.xml audio_effects_config.xml; do
    cp "$CF/vendor/etc/$f" "$V/etc/$f"
  done
fi

# DEBUG: userdata senza cifratura anche nel fstab di secondo stadio (quello che usa mount_all)
if [ "${GBOS_DEBUG_DATA:-1}" = 1 ]; then
  sed -i -E '/\s\/data\s/ s/,fileencryption=[^,]*//; /\s\/data\s/ s/,keydirectory=[^,]*//; /\s\/data\s/ s/,checkpoint=block//' "$V/etc/fstab.android-desktop"
fi

python3 -I "$ROOT/scripts/build_erofs.py" --root "$V" --meta "$W/vendor_meta.json" \
  --out "$VM/vendor.img" --label '^/apex/.*\.apex$=u:object_r:vendor_apex_file:s0' \
  --label '^/lib64/hw/mapper\..*\.so$=u:object_r:same_process_hal_file:s0' \
  --label '^/lib64/libminigbm_gralloc\.so$=u:object_r:same_process_hal_file:s0'

echo "== system_ext"
# DEBUG: adb raggiungibile dal PC via vsock (CID 3, porta 5555), senza system_server
if [ "${GBOS_DEBUG_ADB:-1}" = 1 ]; then
  rm -rf "$VM/system_ext"; cp -a --reflink=auto "$W/fs/system_ext" "$VM/system_ext"
  cat >> "$VM/system_ext/etc/build.prop" <<'EOP'

# --- gbos-nabu debug ---
persist.sys.usb.config=adb
service.adb.listen_addrs=vsock:5555,tcp:5555
EOP
  python3 -I "$ROOT/scripts/build_erofs.py" --root "$VM/system_ext" --meta "$W/system_ext_meta.json" --out "$VM/system_ext.img"
  SYSTEM_EXT_IMG=$VM/system_ext.img
else
  SYSTEM_EXT_IMG=$W/super/system_ext_a.img
fi

echo "== super"
S=$W/super
args=(--metadata-size 65536 --super-name super --metadata-slots 3 --virtual-ab
      --device "super:$SUPER_SIZE"
      --group google_dynamic_partitions_a:12880707584
      --group google_dynamic_partitions_b:12880707584)
for p in system system_ext product vendor system_dlkm vendor_dlkm; do
  f=$S/${p}_a.img; [ "$p" = vendor ] && f=$VM/vendor.img; [ "$p" = system_ext ] && f=$SYSTEM_EXT_IMG
  args+=(--partition "${p}_a:readonly:$(stat -c %s "$f"):google_dynamic_partitions_a" --image "${p}_a=$f")
  if [ "$p" = system ]; then
    args+=(--partition "system_b:readonly:$(stat -c %s "$S/system_b.img"):google_dynamic_partitions_b" --image "system_b=$S/system_b.img")
  else
    args+=(--partition "${p}_b:readonly:0:google_dynamic_partitions_b")
  fi
done
lpmake "${args[@]}" --output "$VM/super.img" >/dev/null
ls -l "$VM/super.img"

echo "== disco"
rm -f "$VM/disk.raw"
cp --reflink=auto "$IMG" "$VM/disk.raw"
dd if="$VM/super.img" of="$VM/disk.raw" bs=4M seek=$((SUPER_OFF)) oflag=seek_bytes conv=notrunc status=none
# userdata della recovery è di soli 4 GiB (l'installer del Googlebook la allarga):
# per la VM la spostiamo in coda al disco con più spazio
python3 -I "$ROOT/scripts/gpt_grow_part.py" "$VM/disk.raw" userdata "${VM_DATA_GIB:-24}"

echo "== initrd"
R=$VM/initrd_root
rm -rf "$R"; mkdir -p "$R/lib/modules"
cp -a "$W/ramdisk/init_boot/." "$R/"
cp -a "$W/ramdisk/vendor_ramdisk00/first_stage_ramdisk" "$R/"
# vendor ricostruito: niente verifica AVB (le altre partizioni restano verificate)
sed -i -E '/^vendor\s/ s/,avb=vbmeta//' "$R/first_stage_ramdisk/fstab.android-desktop"
[ "${GBOS_DEBUG_ADB:-1}" = 1 ] && sed -i -E '/^system_ext\s/ s/,avb=vbmeta//' "$R/first_stage_ramdisk/fstab.android-desktop"
grep -E '^vendor\s' "$R/first_stage_ramdisk/fstab.android-desktop"
# DEBUG: userdata senza cifratura FBE, così tombstone e log si leggono dal PC con debugfs
if [ "${GBOS_DEBUG_DATA:-1}" = 1 ]; then
  sed -i -E '/\s\/data\s/ s/,fileencryption=[^,]*//; /\s\/data\s/ s/,keydirectory=[^,]*//; /\s\/data\s/ s/,checkpoint=block//' "$R/first_stage_ramdisk/fstab.android-desktop"
fi
grep -E '\s/data\s' "$R/first_stage_ramdisk/fstab.android-desktop"
MODS=(virtio_pci_legacy_dev virtio_pci_modern_dev virtio_pci virtio_blk virtio_console)
: > "$R/lib/modules/modules.load"
for m in "${MODS[@]}"; do cp "$W/fs/system_dlkm/lib/modules/$m.ko" "$R/lib/modules/"; echo "$m.ko" >> "$R/lib/modules/modules.load"; done
cat > "$R/lib/modules/modules.dep" <<'EOF'
/lib/modules/virtio_pci_legacy_dev.ko:
/lib/modules/virtio_pci_modern_dev.ko:
/lib/modules/virtio_pci.ko: /lib/modules/virtio_pci_modern_dev.ko /lib/modules/virtio_pci_legacy_dev.ko
/lib/modules/virtio_blk.ko:
/lib/modules/virtio_console.ko:
EOF
# SOLO VM: scheda video e input virtuali. Moduli del kernel Cuttlefish 6.12.74-android16-6:
# stessa KMI del kernel di mica (6.12.81-android16-6), con modversions la versione non conta.
if [ "${GBOS_VM_GRAPHICS:-1}" = 1 ]; then
  for m in virtio_dma_buf virtio-gpu virtio_input; do
    cp "$CF/vbr/lib/modules/$m.ko" "$R/lib/modules/"; echo "$m.ko" >> "$R/lib/modules/modules.load"
  done
  cat >> "$R/lib/modules/modules.dep" <<'EOF'
/lib/modules/virtio_dma_buf.ko:
/lib/modules/virtio-gpu.ko: /lib/modules/virtio_dma_buf.ko
/lib/modules/virtio_input.ko:
EOF
fi
: > "$R/lib/modules/modules.softdep"; : > "$R/lib/modules/modules.alias"
(cd "$R" && find . | LC_ALL=C sort | cpio -o -H newc -R 0:0 --quiet) > "$VM/initrd.cpio"
python3 -I "$ROOT/scripts/mkbootconfig.py" "$VM/initrd.cpio" "$VM/initrd.img" \
  androidboot.hardware=android-desktop \
  androidboot.hardware.platform=android-desktop \
  androidboot.boot_devices=4010000000.pcie \
  androidboot.slot_suffix=_a \
  androidboot.force_normal_boot=1 \
  androidboot.verifiedbootstate=orange \
  androidboot.vbmeta.device_state=unlocked \
  androidboot.hypervisor.protected_vm.supported=false \
  androidboot.hypervisor.vm.supported=false \
  androidboot.serialconsole=1 \
  androidboot.console=ttyAMA0
rm "$VM/initrd.cpio"
cp "$W/kernel/Image" "$VM/Image"
ls -l "$VM"/{Image,initrd.img,disk.raw}
