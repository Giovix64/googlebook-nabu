#!/usr/bin/env bash
# Fase 4: Googlebook OS (mica 16693588) per Xiaomi Pad 5 (nabu).
#
#  boot.img (v3)        kernel GKI di Google (gzip) + ramdisk generico di mica (init_boot) + /adb_keys
#  vendor_boot.img (v3) DTB nabu + primo stadio di mica (fstab senza AVB) + moduli SM8150/nabu
#                       (i nostri + le copie firmate di Google dei GKI) + modules.load
#  super.img            system/product/system_dlkm di Google invariati, vendor e vendor_dlkm per nabu,
#                       system_ext con adb di debug; dimensione della partizione super di nabu
#
# Uso: build_nabu.sh      -> work/nabu-android/{boot.img,vendor_boot.img,super.img}
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
W=$ROOT/work
O=$W/nabu-android
CF=$W/cf
K=$W/kernel-nabu
STRIP=$W/toolchain/clang-r536225/bin/llvm-strip
KREL=$(grep -a -m1 -oE "Linux version [^ ]+" "$W/kernel/Image" | cut -d" " -f3)
NABU_SUPER_SIZE=$((0x220000000))
SLOT=${GBOS_SLOT:-b}; [ "$SLOT" = a ] && OTHER=b || OTHER=a   # slot da cui si avvia
mkdir -p "$O"

###############################################################################
echo "== vendor"
V=$O/vendor
rm -rf "$V"; cp -a --reflink=auto "$W/fs/vendor" "$V"
# --- comuni con la VM (vedi scripts/qemu/build_vm.sh e PIANO.md) ---
rm -f "$V/etc/init/android.hardware.gatekeeper-service.trusty.rc" \
      "$V/etc/init/android.hardware.security.secretkeeper.trusty.desktop.rc" \
      "$V/etc/init/android.hardware.weaver-service.android-desktop.rc" \
      "$V/etc/init/trusty_vm_cid.rc" \
      "$V/etc/vintf/manifest/android.hardware.gatekeeper-service.trusty.xml" \
      "$V/etc/vintf/manifest/android.hardware.security.secretkeeper.trusty.xml" \
      "$V/etc/vintf/manifest/android.hardware.weaver-service.android-desktop.xml" \
      "$V/apex/com.android.hardware.keymint.strongbox.desktop.apex"
cp "$CF/vendor/apex/com.android.hardware.keymint.rust_nonsecure.apex" \
   "$CF/vendor/apex/com.android.hardware.gatekeeper.nonsecure.apex" "$V/apex/"
sed -i 's/^ro.boot.hypervisor.protected_vm.supported=.*/ro.boot.hypervisor.protected_vm.supported=false/' "$V/build.prop"
sed -i 's/^exit 1$/setprop vendor.all.modules.ready 1\nexit 1/' "$V/bin/vendor_modprobe.sh"
# audio: HAL generico finché non portiamo CS35L41 + q6 (l'HAL DRAS di mica blocca system_server)
rm -f "$V/apex/com.android.hardware.audio.desktop-arpal.apex"
cp "$CF/vendor/apex/com.android.hardware.audio.apex" "$V/apex/"
# l'APEX audio dichiara anche android.hardware.bluetooth.audio: il duplicato di mica invalida
# TUTTO il manifest VINTF (servicemanager rifiuta ogni servizio vendor, display compreso)
rm -f "$V/etc/vintf/manifest/bluetooth_audio.xml"
for f in audio_policy_configuration.xml primary_audio_policy_configuration.xml \
         r_submix_audio_policy_configuration.xml bluetooth_with_le_audio_policy_configuration_7_0.xml \
         audio_policy_volumes.xml default_volume_tables.xml audio_effects.xml audio_effects_config.xml; do
  cp "$CF/vendor/etc/$f" "$V/etc/$f"
done
# DEBUG: /data senza cifratura e senza checkpoint (anche nel fstab di primo stadio, più sotto)
sed -i -E '/\s\/data\s/ s/,fileencryption=[^,]*//; /\s\/data\s/ s/,keydirectory=[^,]*//; /\s\/data\s/ s/,checkpoint=block//' "$V/etc/fstab.android-desktop"

# --- grafica del primo avvio: SwiftShader (CPU) + minigbm con "msm" fra i driver a dumb buffer ---
# Temporaneo: poi Turnip (Mesa) + minigbm con backend msm compilati per Android.
rm -f "$V/etc/init/vendor.qti.hardware.display.allocator-service.rc" \
      "$V/etc/vintf/manifest/vendor.qti.hardware.display.allocator-service.xml" \
      "$V/etc/vintf/manifest/mapper.qti.xml"
# GPU: Turnip (Mesa, Vulkan su Adreno 640 via msm DRM) al posto di SwiftShader; scripts/gpu/build_turnip.sh
TU=$ROOT/work/mesa-build-android/src/freedreno/vulkan/libvulkan_freedreno.so
[ -f "$TU" ] || "$ROOT/scripts/gpu/build_turnip.sh"
cp "$TU" "$V/lib64/hw/vulkan.turnip.so"
# libdrm (dentro Turnip) legge l'uevent del dispositivo DRM: deve essere sysfs_gpu, leggibile da
# surfaceflinger e dalle app (gpu_sphal_domain); con l'etichetta generica sysfs Turnip non trova la GPU
echo '(genfscon sysfs "/devices/platform/soc@0/ae00000.display-subsystem" (u object_r sysfs_gpu ((s0) (s0))))' >> "$V/etc/selinux/vendor_sepolicy.cil"
# Luminosità: il composer (drm_hwcomposer) scrive la retroilluminazione KTZ8866; con l'etichetta generica
# sysfs SELinux lo nega ("Failed to set brightness ... (13)") e lo slider non fa nulla.
# il bus I2C della retroilluminazione cambia numero da un avvio all'altro (i2c-0 o i2c-1): li copriamo tutti
for n in 0 1 2 3; do
  echo "(genfscon sysfs \"/devices/platform/soc@0/8c0000.geniqup/880000.i2c/i2c-$n/$n-0011/backlight\" (u object_r sysfs_leds ((s0) (s0))))" >> "$V/etc/selinux/vendor_sepolicy.cil"
done
rm -f "$V"/etc/selinux/precompiled_sepolicy*   # la policy va ricompilata dai CIL (genfscon sopra)
G=$CF/apx/com.google.cf.gralloc
cp "$G/bin/hw/android.hardware.graphics.allocator-service.minigbm" "$V/bin/hw/"
cp "$G/lib64/libminigbm_gralloc4_utils.so" "$G/lib64/android.hardware.graphics.allocator-V3-ndk.so" "$V/lib64/"
cp "$CF/vendor/lib64/hw/mapper.minigbm.so" "$V/lib64/hw/"
cp "$CF/vendor/lib64/libminigbm_gralloc.so" "$V/lib64/"
python3 -I - "$V/lib64/libminigbm_gralloc.so" <<'EOF'
import sys
p = sys.argv[1]; d = bytearray(open(p, "rb").read())
i = d.find(b"\0vkms\0")
assert i > 0 and d.count(b"\0vkms\0") == 1, "stringa vkms non trovata una sola volta"
d[i + 1:i + 6] = b"msm\0\0"          # il backend "dumb" di vkms ora risponde al driver DRM "msm"
open(p, "wb").write(d); print("  minigbm: vkms -> msm (dumb buffer)")
EOF
python3 -I "$ROOT/scripts/gpu/patch_minigbm_yv12.py" "$V/lib64/libminigbm_gralloc.so"   # video 1080p con Turnip
cat > "$V/etc/init/allocator.minigbm.rc" <<'EOF'
service vendor.graphics.allocator /vendor/bin/hw/android.hardware.graphics.allocator-service.minigbm
    disabled
    user system
    group graphics drmrpc
    capabilities SYS_NICE
    onrestart restart surfaceflinger
    task_profiles ServiceCapacityLow
EOF
cp "$G/etc/vintf/allocator.minigbm.xml" "$V/etc/vintf/manifest/allocator.minigbm.xml"
cat > "$V/etc/vintf/manifest/mapper.minigbm.xml" <<'EOF'
<manifest version="9.0" type="device">
    <hal format="native">
        <name>mapper</name>
        <fqname>@5.0/minigbm</fqname>
    </hal>
</manifest>
EOF
sed -i 's/^ro.hardware.vulkan=.*/ro.hardware.vulkan=turnip/' "$V/build.prop"

# --- nabu ---
# il controller USB su nabu (kernel mainline) si chiama a600000.usb, non a600000.dwc3
sed -i -e '/^ro.vendor.hwc.drop_drm_master=/d' -e '/^vendor.hwc.drm.force_ctm_handles_offset=/d' "$V/build.prop"
sed -i 's/^vendor.usb.controller=.*/vendor.usb.controller=a600000.usb/' "$V/build.prop"
sed -i -e 's/^ro.product.vendor.model=.*/ro.product.vendor.model=Xiaomi Pad 5/' -e 's/^ro.product.vendor.manufacturer=.*/ro.product.vendor.manufacturer=Xiaomi/' "$V/build.prop"
cat >> "$V/build.prop" <<'EOF'

# --- gbos-nabu ---
ro.hardware.vulkan=turnip
# il composer deve usare il nodo del display (card0): da solo apriva renderD128 (nodo GPU) e
# ogni commit falliva con "Permission denied"
vendor.hwc.drm.device=/dev/dri/card0
# mica fa rinunciare il composer al "master" DRM (lo gestisce altro sul Googlebook): qui deve tenerlo
ro.vendor.hwc.drop_drm_master=0
# HWUI su Vulkan (SwiftShader) va in crash: chiede 2 code, SwiftShader ne ha 1. Usa GL via ANGLE.
debug.hwui.renderer=skiagl
EOF
# Stack USB Qualcomm (come in UT: riconfigura il gadget via configfs e lo resetta).
# GBOS_QCOM_USB=0 lo toglie: adb resta via rete (service.adb.listen_addrs=tcp:5555).
if [ "${GBOS_QCOM_USB:-0}" = 0 ]; then
  : > "$V/etc/init/hw/init.qcom.usb.rc"
  rm -f "$V/etc/init/android.hardware.usb-service.qti.rc" \
        "$V/etc/vintf/manifest/android.hardware.usb-service.qti.xml" \
        "$V/etc/vintf/manifest/android.hardware.usb.gadget-service.qti.xml"
fi
# sensori: il multi-HAL di mica cerca il sensor hub di X1E e SensorService resta bloccato
# (watchdog di system_server). Senza HAL dichiarato SensorService prosegue senza sensori.
rm -f "$V/etc/init/android.hardware.sensors-service-multihal.rc"
for f in $(grep -l 'android.hardware.sensors' "$V"/etc/vintf/manifest/*.xml 2>/dev/null); do rm -f "$f"; done
# soundtrigger ("Hey Google"): l'HAL QTI cerca il DSP audio di X1E e SoundTriggerMiddlewareService resta bloccato
rm -f "$V/etc/vintf/manifest/soundtrigger.qti.xml"
# boot HAL: quello di Googlebook usa gli attributi GPT di ChromeOS e crasha su nabu, così il
# commit del checkpoint fallisce e Android riavvia (reboot,checkpoint_commit_failed).
# Al suo posto il boot HAL generico AOSP (APEX di Cuttlefish, slot in /misc).
rm -f "$V/etc/init/android.hardware.boot-service.android-desktop.rc"
for f in $(grep -l 'android.hardware.boot' "$V"/etc/vintf/manifest/*.xml 2>/dev/null); do rm -f "$f"; done
cp "$CF/vendor/apex/com.android.hardware.boot.apex" "$V/apex/"
# composer: il drm_hwcomposer di mica legge solo i buffer dell'allocatore QTI ("Failed to get
# buffer info") e non manda fotogrammi al display. Al suo posto quello di Cuttlefish (APEX),
# fatto per minigbm. Via anche la dichiarazione VINTF di mica (duplicato = manifest nullo).
rm -f "$V/etc/init/hwc3-drm.rc"
for f in $(grep -l 'android.hardware.graphics.composer3' "$V"/etc/vintf/manifest/*.xml 2>/dev/null); do rm -f "$f"; done
cp "$CF/vendor/apex/com.android.hardware.graphics.composer.drm_hwcomposer.apex" "$V/apex/"
# HAL batteria di Googlebook (legge /sys/class/power_supply: batteria = qcom_fg). Usa libdrm e apre
# /dev/dri/card0: se parte prima del composer diventa lui DRM master (commit "Permission denied",
# schermo nero). Quindi parte solo dopo il composer (vedi gbos-nabu.rc). Quello di Cuttlefish
# dava valori finti (85%, in carica).
python3 -I - "$V/etc/init/android.hardware.health-service.android-desktop.rc" <<'EOP'
import sys; p = sys.argv[1]; s = open(p).read()
old = "service vendor.health-default /vendor/bin/hw/android.hardware.health-service.android-desktop\n    class hal\n"
assert old in s; open(p, "w").write(s.replace(old, old.replace("class hal", "disabled"), 1))
EOP
# DEBUG: shell di root (telnet su 127.0.0.1:2323, dal PC: adb forward tcp:2323 tcp:2323).
# Gira nel dominio vendor_qti_init_shell reso permissivo; la policy precompilata viene tolta
# così Android la ricompila all'avvio dai CIL (con la nostra riga typepermissive).
# --- Bluetooth (WCN3991 su UART, driver kernel btqca/hci_uart -> hci0) ---
# HAL di mica (QTI, per il chip del laptop) tolto; al suo posto l'HAL di Cuttlefish (H4 su seriale) collegato
# a hci0 da gbos-btbridge (canale HCI "user" <-> pty, scripts/bt/gbos-btbridge.c). Firmware qca/ da linux-firmware.
"$ROOT/work/toolchain/android-ndk-r27c/toolchains/llvm/prebuilt/linux-x86_64/bin/aarch64-linux-android34-clang" \
  -O2 -o "$V/bin/gbos-btbridge" "$ROOT/scripts/bt/gbos-btbridge.c"
rm -f "$V/etc/init/android.hardware.bluetooth@aidl-service-qti.rc"
for x in bluetooth_hci.xml vendor.qti.hardware.bluetooth.btavsprovider.xml bt_lmp_event-saidl.xml bttpi-saidl.xml; do
  rm -f "$V/etc/vintf/manifest/$x"; done
cp "$CF/vendor/apex/com.google.cf.bt.apex" "$V/apex/"
grep -q '(typepermissive hal_bluetooth_default)' "$V/etc/selinux/vendor_sepolicy.cil" || \
  echo '(typepermissive hal_bluetooth_default)' >> "$V/etc/selinux/vendor_sepolicy.cil"   # TODO: regole vere (pty)
echo 'vendor.ser.bt-uart=/dev/gbos_bt' >> "$V/build.prop"
echo "ro.vendor.gbos.version=${GBOS_VERSION:-0.1.3}" >> "$V/build.prop"   # letto da Device helper per gli aggiornamenti
cat > "$V/etc/init/gbos-bt.rc" <<'EOR'
service gbos_btbridge /vendor/bin/gbos-btbridge 0 /dev/gbos_bt
    class core
    user root
    group root bluetooth
    seclabel u:r:vendor_qti_init_shell:s0
EOR

# --- Audio: strumenti tinyalsa (NDK) + routing altoparlanti (scripts/audio/gbos-audio-route.sh) ---
# Firmware CS35L41 (cirrus/) dalla ROM Xiaomi in work/nabu-firmware. Il routing NON parte all'avvio
# Parte a fine avvio (gbos-audio.rc); a mano: "gbos-audio-route.sh on|off".
cp "$ROOT"/work/tools/{tinymix,tinyplay,tinypcminfo} "$V/bin/"
install -m 755 "$ROOT/scripts/audio/gbos-audio-route.sh" "$V/bin/gbos-audio-route.sh"
cat > "$V/etc/init/gbos-audio.rc" <<'EOR'
service gbos_audio /vendor/bin/gbos-audio-route.sh watch
    class main
    user root
    group root audio
    seclabel u:r:vendor_qti_init_shell:s0
EOR

# pd-mapper: il kernel ha già il suo (qcom_pd_mapper). Quello di mica (userspace, configurato per X1E)
# risponde al suo posto all'ADSP: il dominio audio non parte, SLIMbus va in timeout QMI e la scheda
# audio resta in attesa del codec WCD9340. Il servizio di mica va disattivato.
python3 -I - "$V/etc/init/hw/init.target.rc" <<'EOP'
import sys; p = sys.argv[1]; s = open(p).read()
old = "service vendor.pd_mapper /vendor/bin/pd-mapper\n    class core\n"
assert old in s; open(p, "w").write(s.replace(old, "service vendor.pd_mapper /vendor/bin/pd-mapper\n    disabled\n", 1))
EOP

# Demoni FastRPC di mica (stack audio proprietario Qualcomm del laptop): con lo stack audio mainline
# non servono e vendor.adsprpcd va in crash ogni 10 s.
rm -f "$V/etc/init/vendor.qti.audio-adsprpc-service.rc" "$V/etc/init/vendor.qti.adsprpc-guestos-service.rc"

# Avvio: mica carica TUTTI i moduli di system_dlkm in early-init con exec_start (bloccante, ~20 s di
# schermo nero prima di SurfaceFlinger). I moduli essenziali sono già nel primo stadio: qui in background.
python3 -I - "$V/etc/init/hw/init.qti.kernel.rc" <<'EOP'
import sys; p = sys.argv[1]; s = open(p).read()
assert "    exec_start gki.modprobe\n" in s
open(p, "w").write(s.replace("    exec_start gki.modprobe\n", "    start gki.modprobe\n", 1))
EOP

# --- DSP: ADSP (audio) e CDSP, spenti in Android; il modem lo avvia gbos-nabu.rc ---
# Si avviano per nome (17300000 = ADSP, 8300000 = CDSP): l'indice remoteprocN dipende dall'ordine di probe.
install -m 755 "$ROOT/scripts/dsp/gbos-dsp-start.sh" "$V/bin/gbos-dsp-start.sh"   # tqftpserv/rmtfs prima dei DSP
chmod 755 "$V/bin/gbos-dsp-start.sh"
cat > "$V/etc/init/gbos-dsp.rc" <<'EOR'
on boot
    exec_background u:r:vendor_qti_init_shell:s0 root root -- /vendor/bin/gbos-dsp-start.sh
EOR

# --- Penna: stato (aggancio/ricarica/batteria) -> debug.gbos.pen, letto dall'app GbosPenStatus (notifiche) ---
install -m 755 "$ROOT/scripts/pen/gbos-pen-state.sh" "$V/bin/gbos-pen-state.sh"
cat > "$V/etc/init/gbos-pen.rc" <<'EOR'
service gbos_penstate /vendor/bin/gbos-pen-state.sh
    class main
    user root
    group root
    seclabel u:r:vendor_qti_init_shell:s0
EOR

# --- Torcia: il tile "Flashlight" di Device helper scrive un file, gbos-torch.sh lo applica al LED flash ---
install -m 755 "$ROOT/scripts/pen/gbos-torch.sh" "$V/bin/gbos-torch.sh"
cat > "$V/etc/init/gbos-torch.rc" <<'EOR'
service gbos_torch /vendor/bin/gbos-torch.sh
    class main
    user root
    group root
    seclabel u:r:vendor_qti_init_shell:s0
EOR

# --- Aggiornamento dal tablet: servizio gbos-ota, gbos-slot, etichetta di vbmeta_system ---
bash "$ROOT/scripts/update/install_ota.sh" "$V"
bash "$ROOT/scripts/wifi/install_wifi_country.sh" "$V"   # paese del Wi-Fi: 5 GHz
bash "$ROOT/scripts/wifi/install_wifi_pmf.sh" "$V"       # PMF solo dove obbligatoria: velocità
install -m 644 "$ROOT/apps/wifioverlay/GbosWifiOverlay.apk" "$V/overlay/GbosWifiOverlay.apk"   # WPA2 sulle reti miste

# --- Wi-Fi (WCN3990, ath10k_snoc) ---
# Il firmware WLAN passa dal modem: servono rmtfs (EFS del modem, qui in sola lettura -r) e
# tqftpserv (serve wlanmdsp.mbn al modem), compilati da linux-msm con l'NDK (scripts/wifi/build_qcom_userspace.sh).
# L'HAL Wi-Fi di mica (Qualcomm cnss) scrive "ON" in /dev/wlan: con ath10k il Wi-Fi è già acceso,
# quindi /dev/wlan è un "null" (1:3) con l'etichetta che l'HAL può scrivere.
"$ROOT/scripts/wifi/build_qcom_userspace.sh" >/dev/null
cp "$ROOT/work/tools/qcom/rmtfs" "$ROOT/work/tools/qcom/tqftpserv" "$V/bin/"
grep -q '(typepermissive vendor_qti_init_shell)' "$V/etc/selinux/vendor_sepolicy.cil" || \
  echo '(typepermissive vendor_qti_init_shell)' >> "$V/etc/selinux/vendor_sepolicy.cil"   # TODO: domini veri
cat > "$V/etc/init/gbos-wifi.rc" <<'EOR'
on post-fs
    exec u:r:vendor_qti_init_shell:s0 root root -- /vendor/bin/mknod -m 0660 /dev/wlan c 1 3
    chown wifi wifi /dev/wlan
    # restorecon qui lascia "device": etichetta esplicita
    exec u:r:vendor_qti_init_shell:s0 root root -- /vendor/bin/toybox_vendor chcon u:object_r:vendor_wlan_device:s0 /dev/wlan

on post-fs-data
    mkdir /data/vendor/tmp 0771 root root
    mkdir /data/vendor/tmp/tqftpserv 0770 root root

service gbos_tqftpserv /vendor/bin/tqftpserv
    class main
    user root
    group root
    seclabel u:r:vendor_qti_init_shell:s0

service gbos_rmtfs /vendor/bin/rmtfs -P -r -s -o /dev/block/by-name
    class main
    user root
    group root
    seclabel u:r:vendor_qti_init_shell:s0
EOR

if [ "${GBOS_DEBUG_ROOT:-1}" = 1 ]; then
  mkdir -p "$V/bin/gbos"
  cp "$ROOT/downloads/busybox/x/bin/busybox" "$V/bin/gbos/busybox"
  ln -sf busybox "$V/bin/gbos/sh"; ln -sf busybox "$V/bin/gbos/telnetd"
  grep -q '(typepermissive vendor_qti_init_shell)' "$V/etc/selinux/vendor_sepolicy.cil" || \
    echo '(typepermissive vendor_qti_init_shell)' >> "$V/etc/selinux/vendor_sepolicy.cil"
  rm -f "$V"/etc/selinux/precompiled_sepolicy*
  cat > "$V/etc/init/gbos-debug-root.rc" <<'EOR'
# DEBUG: shell di root locale
service gbos_rootshell /vendor/bin/gbos/telnetd -F -b 127.0.0.1 -p 2323 -l /vendor/bin/gbos/sh
    class late_start
    user root
    group root
    seclabel u:r:vendor_qti_init_shell:s0
EOR
fi
# firmware di GPU, DSP, touch, BT, Wi-Fi (scripts/nabu: ROM stock + linux-firmware)
cp -a "$W/nabu-firmware/." "$V/firmware/"
cat > "$V/etc/init/gbos-nabu.rc" <<'EOF'
# Googlebook OS su Xiaomi Pad 5 (nabu)
on early-init
    # niente chip di sicurezza Google (GSC/TPM)
    stop android.system.desktop.security.gscd

# Il primo processo che apre /dev/dri/card0 ne diventa il "DRM master": deve essere il composer,
# altrimenti (minigbm o health HAL prima di lui) i suoi commit danno "Permission denied" e lo
# schermo resta nero. Avviarlo in anticipo lo fa crashare (avvio "fallito"): invece l'allocatore
# (rc nostro, disabled) parte solo quando il composer è già in esecuzione.
# touch: il firmware si carica solo col pannello acceso, quindi a avvio completato
on property:sys.boot_completed=1
    exec u:r:vendor_modprobe:s0 -- /vendor/bin/modprobe -a -d /vendor_dlkm/lib/modules nt36523_ts

on property:init.svc.vendor.hwcomposer-3=running
    start vendor.graphics.allocator
    start vendor.health-default

on boot
    # il modem (MPSS) nel DTS di nabu non parte da solo
    write /sys/class/remoteproc/remoteproc0/state start
    # USB minimo in stile AOSP (lo stack Qualcomm init.qcom.usb.rc è disattivato: resettava il
    # gadget come in Ubuntu Touch). Il resto lo fa /system/etc/init/hw/init.usb.configfs.rc.
    mkdir /config/usb_gadget/g1 0770 shell shell
    write /config/usb_gadget/g1/idVendor 0x18D1
    write /config/usb_gadget/g1/idProduct 0x4EE7
    write /config/usb_gadget/g1/bcdUSB 0x0200
    mkdir /config/usb_gadget/g1/strings/0x409 0770 shell shell
    write /config/usb_gadget/g1/strings/0x409/serialnumber ${ro.serialno}
    write /config/usb_gadget/g1/strings/0x409/manufacturer Xiaomi
    write /config/usb_gadget/g1/strings/0x409/product "Pad 5 Googlebook OS"
    mkdir /config/usb_gadget/g1/functions/ffs.adb
    mkdir /config/usb_gadget/g1/configs/b.1 0770 shell shell
    mkdir /config/usb_gadget/g1/configs/b.1/strings/0x409 0770 shell shell
    write /config/usb_gadget/g1/configs/b.1/MaxPower 500
    mkdir /dev/usb-ffs 0775 shell shell
    mkdir /dev/usb-ffs/adb 0770 shell shell
    mount functionfs adb /dev/usb-ffs/adb uid=2000,gid=2000
    setprop sys.usb.controller a600000.usb
    setprop sys.usb.configfs 1
EOF

python3 -I "$ROOT/scripts/build_erofs.py" --root "$V" --meta "$W/vendor_meta.json" --out "$O/vendor.img" \
  --label '^/apex/.*\.apex$=u:object_r:vendor_apex_file:s0' \
  --label '^/lib64/hw/mapper\..*\.so$=u:object_r:same_process_hal_file:s0' \
  --label '^/lib64/hw/vulkan\..*\.so$=u:object_r:same_process_hal_file:s0' \
  --label '^/lib64/libminigbm_gralloc\.so$=u:object_r:same_process_hal_file:s0' \
  --label '^/lib64/libminigbm_gralloc4_utils\.so$=u:object_r:same_process_hal_file:s0' \
  --label '^/bin/hw/android\.hardware\.graphics\.allocator-service\.minigbm$=u:object_r:hal_graphics_allocator_default_exec:s0' \
  --label '^/firmware/=u:object_r:vendor_firmware_file:s0' | grep -vE '^  [+-] /firmware/'

###############################################################################
echo "== moduli"
MODS=$O/modules; rm -rf "$MODS"; mkdir -p "$MODS"
cp "$K"/modules/*.ko "$MODS/"; "$STRIP" --strip-debug "$MODS"/*.ko
# MODULE_SIG_PROTECT: per i moduli GKI le copie FIRMATE di Google (mai strippate)
cp "$W"/fs/system_dlkm/lib/modules/*.ko "$MODS/"
LATE="spi-geni-qcom nt36523_ts"
# dipendenze con depmod, poi nel formato di Android (/lib/modules/nome.ko)
T=$O/depmod; rm -rf "$T"; mkdir -p "$T/lib/modules/$KREL"; cp "$MODS"/*.ko "$T/lib/modules/$KREL/"
depmod -b "$T" "$KREL" 2>/dev/null

echo "== vendor_dlkm (moduli da caricare per ultimi: touch e SPI)"
VD=$O/vendor_dlkm; rm -rf "$VD"; cp -a --reflink=auto "$W/fs/vendor_dlkm" "$VD"
rm -f "$VD"/lib/modules/*.ko "$VD"/lib/modules/modules.*
: > "$VD/lib/modules/modules.load"; : > "$VD/lib/modules/modules.dep"
for m in $LATE; do
  cp "$MODS/$m.ko" "$VD/lib/modules/"
  # il touch (chip dentro il pannello) va caricato a display acceso: vedi gbos-nabu.rc
  [ "$m" = nt36523_ts ] || echo "$m.ko" >> "$VD/lib/modules/modules.load"
  echo "/vendor_dlkm/lib/modules/$m.ko:" >> "$VD/lib/modules/modules.dep"
done
: > "$VD/lib/modules/modules.alias"; : > "$VD/lib/modules/modules.softdep"; : > "$VD/lib/modules/modules.blocklist"
python3 -I "$ROOT/scripts/build_erofs.py" --root "$VD" --meta "$W/vendor_dlkm_meta.json" --out "$O/vendor_dlkm.img" \
  --label '\.ko$=u:object_r:vendor_kernel_modules:s0' --label '^/lib/modules/modules\.=u:object_r:vendor_file:s0' | tail -4

echo "== system_ext (adb di debug)"
echo "== product (boot animation Googlebook per Xiaomi Pad 5, scripts/bootanim/make_bootanim.py)"
PR=$O/product; rm -rf "$PR"; cp -a --reflink=auto "$W/fs/product" "$PR"
[ -f "$W/bootanim/bootanimation.zip" ] || python3 -I "$ROOT/scripts/bootanim/make_bootanim.py" \
  "$W/bootanim/orig" "$W/fs/product/fonts/GoogleSans-Regular.ttf" "$W/bootanim/bootanimation.zip"
install -m 644 "$W/bootanim/bootanimation.zip" "$PR/media/bootanimation.zip"
# animazione orizzontale (2560x1600) sul pannello verticale: ruotata come il desktop (rotazione 270)
printf '\n# --- gbos-nabu ---\nro.bootanim.set_orientation_0=ORIENTATION_90\n' >> "$PR/etc/build.prop"
# Impostazioni > Info: produttore/modello del Pad 5 (brand/device/name/fingerprint restano di mica:
# servono a Play/aggiornamenti). L'ordine delle proprietà dà la precedenza a product, poi vendor.
sed -i -e 's/^ro.product.product.model=.*/ro.product.product.model=Xiaomi Pad 5/' \
       -e 's/^ro.product.product.manufacturer=.*/ro.product.product.manufacturer=Xiaomi/' "$PR/etc/build.prop"
printf 'ro.product.marketname=Xiaomi Pad 5 (nabu)\n' >> "$PR/etc/build.prop"
python3 -I "$ROOT/scripts/build_erofs.py" --root "$PR" --meta "$W/product_meta.json" --out "$O/product.img" | head -1

SE=$O/system_ext; rm -rf "$SE"; cp -a --reflink=auto "$W/fs/system_ext" "$SE"
mkdir -p "$SE/app/GbosPenStatus" && install -m 644 "$ROOT/apps/penstatus/GbosPenStatus.apk" "$SE/app/GbosPenStatus/GbosPenStatus.apk"   # notifiche della penna
cat >> "$SE/etc/build.prop" <<'EOF'

# --- gbos-nabu debug ---
persist.sys.usb.config=adb
# adb anche via rete USB (gadget NCM del pre-init, tablet 172.16.42.1): adb connect 172.16.42.1:5555
service.adb.listen_addrs=tcp:5555
# DEBUG: adb senza autorizzazione (il dialogo "Consenti debug USB" serve lo schermo, che è spento)
ro.adb.secure=0
# DEBUG: log del kernel dentro logcat (logcat -b kernel), dmesg non è leggibile dalla shell
ro.logd.kernel=true
EOF
python3 -I "$ROOT/scripts/build_erofs.py" --root "$SE" --meta "$W/system_ext_meta.json" --out "$O/system_ext.img" | head -1

echo "== super (nabu: $NABU_SUPER_SIZE byte, partizioni dello slot $SLOT)"
S=$W/super
GRP=$((NABU_SUPER_SIZE - 4*1024*1024))
args=(--metadata-size 65536 --super-name super --metadata-slots 3 --virtual-ab --sparse
      --device "super:$NABU_SUPER_SIZE"
      --group "google_dynamic_partitions_a:$GRP" --group "google_dynamic_partitions_b:$GRP")
for p in system system_ext product vendor system_dlkm vendor_dlkm; do
  case $p in
    vendor) f=$O/vendor.img ;; vendor_dlkm) f=$O/vendor_dlkm.img ;; system_ext) f=$O/system_ext.img ;;
    product) f=$O/product.img ;;
    *) f=$S/${p}_a.img ;;
  esac
  # il sistema va nelle partizioni dello slot da cui avvia il tablet (GBOS_SLOT, default b)
  args+=(--partition "${p}_${SLOT}:readonly:$(stat -c %s "$f"):google_dynamic_partitions_${SLOT}" --image "${p}_${SLOT}=$f"
         --partition "${p}_${OTHER}:readonly:0:google_dynamic_partitions_${OTHER}")
done
lpmake "${args[@]}" --output "$O/super.img" 2>&1 | grep -vE 'resize|Invalid sparse' || true

###############################################################################
echo "== vendor_boot (DTB + primo stadio + moduli)"
VR=$O/vendor_ramdisk; rm -rf "$VR"; mkdir -p "$VR/lib/modules"
mkdir -p "$VR/lib/firmware/qca"; cp "$W"/nabu-firmware/qca/{crbtfw32.tlv,crnv32.bin,crnv32u.bin} "$VR/lib/firmware/qca/"
cp -a "$W/ramdisk/vendor_ramdisk00/first_stage_ramdisk" "$VR/"
FST=$VR/first_stage_ramdisk/fstab.android-desktop
# niente AVB: vbmeta di nabu non descrive le immagini di Google, e vendor/system_ext sono nostri
# via le voci raw di primo stadio (boot/init_boot/vendor_boot/vbmeta: servono solo ad AVB, e su
# nabu init_boot non esiste), poi via ogni flag avb/avb=... dalle partizioni logiche
sed -i -E '/^\/dev\/block\/by-name\/(boot|init_boot|vendor_boot|vbmeta)\s/d' "$FST"
sed -i -E 's/,avb(=[A-Za-z_]+)?//g' "$FST"
sed -i -E '/\s\/data\s/ s/,fileencryption=[^,]*//; /\s\/data\s/ s/,keydirectory=[^,]*//; /\s\/data\s/ s/,checkpoint=block//' "$FST"
grep -nE 'avb|slotselect=|emmc' "$FST" || echo "  fstab di primo stadio pulito"
cp "$MODS"/*.ko "$VR/lib/modules/"
for m in $LATE; do rm -f "$VR/lib/modules/$m.ko"; done
python3 -I - "$T/lib/modules/$KREL/modules.dep" "$VR/lib/modules" "$O/moduli-funzionanti.txt" "$LATE" <<'EOF'
import os, sys
dep, dest, ok, late = sys.argv[1], sys.argv[2], sys.argv[3], sys.argv[4].split()
present = {f[:-3] for f in os.listdir(dest) if f.endswith(".ko")}
def norm(p): return "/lib/modules/" + os.path.basename(p)
with open(os.path.join(dest, "modules.dep"), "w") as out:
    for ln in open(dep):
        k, _, v = ln.partition(":")
        if os.path.basename(k)[:-3] in present:
            out.write(norm(k) + ":" + "".join(" " + norm(x) for x in v.split()) + "\n")
# primo stadio: i moduli che hanno funzionato con l'immagine di diagnostica (+ qrtr), meno touch/SPI
# /proc/modules elenca dal più recente: invertito = ordine in cui si sono caricati davvero
want = [m.strip() for m in open(ok) if m.strip()][::-1]
names = {n.replace("-", "_"): n for n in present}
load = []
for m in want + ["qrtr", "qrtr_smd", "system_heap", "qcom_fg", "qcom_smbx", "pen_dock", "idtp9418", "leds_qcom_flash"]:
    n = names.get(m)
    if n and n not in late and n not in load:
        load.append(n)
open(os.path.join(dest, "modules.load"), "w").write("".join(f"{n}.ko\n" for n in load))
print(f"  primo stadio: {len(load)} moduli in modules.load, {len(present)} disponibili")
EOF
cp "$T/lib/modules/$KREL/modules.alias" "$VR/lib/modules/" ; : > "$VR/lib/modules/modules.softdep"
# DEBUG: lista ordinata (dipendenze prima) dei moduli USB per il pre-init, in /gbos (non in
# /lib/modules/$KREL: se esiste, Android la preferisce a modules.load e carica TUTTO)
if [ "${GBOS_DEBUG_PREINIT:-1}" != 0 ]; then
  python3 -I - "$T/lib/modules/$KREL/modules.dep" > "$O/usb-modules.txt" <<'PY'
import sys
dep = {}
for ln in open(sys.argv[1]):
    k, _, v = ln.partition(":")
    dep[k.strip()] = v.split()
roots = """cmd_db qcom_rpmh clk_rpmh rpmhpd qcom_pdc qnoc_sm8150 icc_rpmh icc_bcm_voter gcc_sm8150
pinctrl_sm8150 arm_smmu spmi_pmic_arb qcom_spmi_pmic qcom_rpmh_regulator phy_qcom_snps_femto_v2
phy_qcom_qmp_combo qcom_usb_vbus_regulator qcom_pmic_tcpm""".split()
byname = {k[:-3].replace("-", "_"): k for k in dep}
out = []
def visit(k):
    for d in reversed(dep.get(k, [])):
        visit(d)
    if k not in out:
        out.append(k)
for r in roots:
    if r in byname:
        visit(byname[r])
print("\n".join("/lib/modules/" + k for k in out))
PY
  echo "  moduli USB per il pre-init: $(wc -l < "$O/usb-modules.txt")"
fi
# Opzionale (GBOS_FAST_BOOT=1): riduce vendor_boot ai soli moduli necessari al primo stadio
# (modules.load + dipendenze transitive + pre-init), eliminando ~596 .ko inutilizzati (~23 MiB).
# I restanti moduli GKI restano comunque in system_dlkm per gki.modprobe al secondo stadio.
if [ "${GBOS_FAST_BOOT:-0}" = 1 ]; then
  python3 -I - "$VR/lib/modules" "${O}/usb-modules.txt" "${GBOS_DEBUG_PREINIT:-1}" <<'PY'
import os, sys
mdir, usb_txt, use_preinit = sys.argv[1], sys.argv[2], sys.argv[3] != "0"
dep_path = os.path.join(mdir, "modules.dep")
dep = {}
for ln in open(dep_path):
    k, _, v = ln.partition(":")
    dep[os.path.basename(k.strip())] = [os.path.basename(x) for x in v.split()]
keep = set()
def add(name):
    if name in keep: return
    keep.add(name)
    for d in dep.get(name, []): add(d)
for ln in open(os.path.join(mdir, "modules.load")):
    ln = ln.strip()
    if ln: add(ln)
if use_preinit and os.path.isfile(usb_txt):
    for ln in open(usb_txt):
        ln = ln.strip()
        if ln: add(os.path.basename(ln))
removed = 0
for f in os.listdir(mdir):
    if f.endswith(".ko") and f not in keep:
        os.remove(os.path.join(mdir, f))
        removed += 1
with open(dep_path, "w") as out:
    for k in sorted(keep):
        deps = [f"/lib/modules/{d}" for d in dep.get(k, []) if d in keep]
        out.write(f"/lib/modules/{k}:" + ("".join(f" {d}" for d in deps)) + "\n")
print(f"  fast-boot: rimossi {removed} moduli inutilizzati da vendor_boot, mantenuti {len(keep)}")
PY
fi
if [ "${GBOS_DEBUG_PREINIT:-1}" != 0 ]; then
  # albero in formato busybox per modprobe, in /lib/modules/$KREL: il pre-init lo CANCELLA prima
  # di passare ad Android (se lo trovasse, Android lo preferirebbe a modules.load)
  mkdir -p "$VR/lib/modules/$KREL"
  for f in "$VR"/lib/modules/*.ko; do ln -s "../$(basename "$f")" "$VR/lib/modules/$KREL/$(basename "$f")"; done
  cp "$T/lib/modules/$KREL"/modules.{dep,alias,symbols} "$VR/lib/modules/$KREL/" 2>/dev/null || true
fi
(cd "$VR" && find . | LC_ALL=C sort | cpio -o -H newc -R 0:0 --quiet | gzip -9 -n) > "$O/vendor_ramdisk.cpio.gz"
if [ "${GBOS_FAST_BOOT:-0}" = 1 ]; then
  CMDLINE="console=ttyMSM0,115200n8 loglevel=4 log_buf_len=2M deferred_probe_timeout=15 clk_ignore_unused pd_ignore_unused kvm-arm.mode=none firmware_class.path=/vendor/firmware androidboot.hardware=android-desktop androidboot.hardware.platform=android-desktop androidboot.boot_devices=soc@0/1d84000.ufshc androidboot.hypervisor.protected_vm.supported=false androidboot.hypervisor.vm.supported=false androidboot.load_modules_parallel=true"
else
  CMDLINE="console=ttyMSM0,115200n8 earlycon loglevel=6 log_buf_len=8M deferred_probe_timeout=120 printk.devkmsg=on clk_ignore_unused pd_ignore_unused kvm-arm.mode=none firmware_class.path=/vendor/firmware androidboot.hardware=android-desktop androidboot.hardware.platform=android-desktop androidboot.boot_devices=soc@0/1d84000.ufshc androidboot.hypervisor.protected_vm.supported=false androidboot.hypervisor.vm.supported=false androidboot.load_modules_parallel=false"
fi
mkbootimg --header_version 3 --vendor_boot "$O/vendor_boot.img" \
  --vendor_ramdisk "$O/vendor_ramdisk.cpio.gz" --dtb "$K/sm8150-xiaomi-nabu.dtb" \
  --vendor_cmdline "$CMDLINE" --pagesize 4096 --base 0x0 --kernel_offset 0x8000 \
  --ramdisk_offset 0x01000000 --tags_offset 0x100 --dtb_offset 0x01f00000

echo "== boot (kernel di Google + ramdisk generico di mica + /adb_keys)"
GR=$O/generic_ramdisk; rm -rf "$GR"; mkdir -p "$GR"
cp -a "$W/ramdisk/init_boot/." "$GR/"
cp "$HOME/.android/adbkey.pub" "$GR/adb_keys"
# DEBUG: pre-init che manda il log del kernel al PC via rete USB (scripts/nabu/preinit.sh)
if [ "${GBOS_DEBUG_PREINIT:-1}" != 0 ]; then
  mv "$GR/init" "$GR/init.real"
  mkdir -p "$GR/gbos"; cp "$ROOT/downloads/busybox/x/bin/busybox" "$GR/gbos/busybox"
  PRE=preinit.sh; [ "${GBOS_DEBUG_PREINIT}" = light ] && PRE=preinit-light.sh
  cp "$ROOT/scripts/nabu/$PRE" "$GR/init"; chmod 755 "$GR/init" "$GR/gbos/busybox"
  cp "$O/usb-modules.txt" "$GR/gbos/usb-modules.txt"
fi
(cd "$GR" && find . | LC_ALL=C sort | cpio -o -H newc -R 0:0 --quiet | gzip -9 -n) > "$O/ramdisk.cpio.gz"
gzip -9 -n -c "$W/kernel/Image" > "$O/Image.gz"
mkbootimg --header_version 3 --kernel "$O/Image.gz" --ramdisk "$O/ramdisk.cpio.gz" \
  --os_version 17.0.0 --os_patch_level 2026-10 -o "$O/boot.img"

ls -l "$O"/{boot,vendor_boot,super}.img
sha256sum "$O"/{boot,vendor_boot,super}.img > "$O/SHA256SUMS"
