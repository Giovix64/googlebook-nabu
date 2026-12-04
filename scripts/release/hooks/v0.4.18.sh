#!/usr/bin/env bash
# v0.4.18 (SPERIMENTALE): fotocamere nell'app Fotocamera + display landscape nativo.
#
# Fotocamere: Googlebook ha solo il provider per webcam USB; le fotocamere del Pad 5 (CAMSS, patches/kernel/0049,
# DTB con i nodi camera in vendor_boot) passano da libcamera (ISP software, CPU) e diventano due webcam USB
# virtuali: dummy_hcd (num=2) + usb_f_uvcb (UVC con streaming bulk) + gbos-uvcd. Servizio gbos_camera
# (/vendor/bin/gbos-camera.sh). Anteriore 2717:5a01, posteriore 2717:5a02 (internal_usb_camera_info.txtpb).
# Modulo qcom-camss con crop verticale nella CSID e margine sui buffer: il write master RDI del VFE non ha limiti
# e con la posteriore (righe in più dal sensore, buffer che finisce a 4 GiB di IOVA) resettava il SoC.
# Device helper: avviso "Camera starting" finché debug.gbos.camera non è "ready". gbos-ota: motivo del rifiuto
# di gbos-slot nel messaggio e in /data/vendor/gbos-slot.log.
# Turnip: u_gralloc legge il fourcc dal handle minigbm (YCbCr_420_888 = NV12), il provider e le app importano i
# fotogrammi in Vulkan.
#
# Display: il pannello è 1600x2560 (verticale) e Android lo ruotava con user_rotation; la modalità desktop
# calcolava le finestre sulle misure verticali (Impostazioni più alta dello schermo, Fotocamera 2560x869).
# Ora ro.surface_flinger.primary_display_orientation=ORIENTATION_90: per Android lo schermo è 2560x1600 e la
# rotazione 0 è orizzontale, come sui Googlebook. Di conseguenza: boot animation senza set_orientation_0, mappa
# della rotazione automatica 3210, user_rotation convertito una volta (gbos-ota). App 2.2.7.
# Uso: VB_DTB=work/camera/sm8150-xiaomi-nabu.dtb PARTS="vendor system_ext product" \
#        scripts/release/patch_release.sh release/googlebook-nabu-v0.4.17 googlebook-nabu-v0.4.18 $0
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../../.." && pwd); D=$1
VER=0.4.18
G=CL3B.260622.286.R2
CAM=$ROOT/work/camera
LC=$ROOT/work/src/libcamera-build
case $2 in
  vendor)
    sed -i '/^ro.vendor.gbos.version=/d' "$D/build.prop"; echo "ro.vendor.gbos.version=$VER" >> "$D/build.prop"
    install -m 755 "$ROOT/scripts/update/gbos-ota.sh" "$D/bin/gbos-ota.sh"
    # display landscape nativo
    sed -i '/^ro.surface_flinger.primary_display_orientation=/d' "$D/build.prop"
    echo "ro.surface_flinger.primary_display_orientation=ORIENTATION_90" >> "$D/build.prop"
    f=$D/etc/init/gbos-ssc.rc
    grep -q 'setenv GBOS_SSC_MAP' "$f" || sed -i 's|^\(service gbos_ssc .*\)$|\1\n    setenv GBOS_SSC_MAP 3210|' "$f"
    grep -q 'setenv GBOS_SSC_MAP 3210' "$f" || { echo "mappa rotazione non impostata"; exit 1; }
    # Vulkan (turnip) con import dei buffer YUV di minigbm
    install -m 644 "$ROOT/work/mesa-build-android/src/freedreno/vulkan/libvulkan_freedreno.so" "$D/lib64/hw/vulkan.turnip.so"
    # fotocamere: moduli, libcamera, gbos-uvcd, configurazione
    # moduli in /vendor/lib64/gbos-camera/modules (/vendor/lib/modules è un link a vendor_dlkm)
    L=$D/lib64/gbos-camera; rm -rf "$L"; mkdir -p "$L/ipa" "$L/proxy" "$L/modules"
    for m in camcc-sm8150 i2c-qcom-cci ov13b10 ov8856 cn3927 qcom-camss dummy_hcd usb_f_uvcb; do
      install -m 644 "$CAM/$m.ko" "$L/modules/$m.ko"
    done
    install -m 644 "$LC/src/libcamera/libcamera.so" "$LC/src/libcamera/base/libcamera-base.so" "$L/"
    install -m 644 "$ROOT/work/toolchain/android-ndk-r27c/toolchains/llvm/prebuilt/linux-x86_64/sysroot/usr/lib/aarch64-linux-android/libc++_shared.so" "$L/"
    install -m 644 "$LC/src/ipa/simple/ipa_soft_simple.so" "$L/ipa/"
    [ -f "$LC/src/ipa/simple/ipa_soft_simple.so.sign" ] && install -m 644 "$LC/src/ipa/simple/ipa_soft_simple.so.sign" "$L/ipa/"
    install -m 755 "$LC/src/libcamera/proxy/worker/soft_ipa_proxy" "$L/proxy/soft_ipa_proxy"
    mkdir -p "$D/etc/gbos-camera/simple"
    install -m 644 "$ROOT/scripts/camera/etc/simple/ov8856.yaml" "$ROOT/scripts/camera/etc/simple/ov13b10.yaml" "$D/etc/gbos-camera/simple/"
    install -m 644 "$ROOT/scripts/camera/etc/internal_usb_camera_info.txtpb" "$D/etc/camera/internal_usb_camera_info.txtpb"
    install -m 755 "$CAM/libcamera/gbos-uvcd" "$D/bin/gbos-uvcd"
    install -m 755 "$ROOT/scripts/camera/gbos-uvc-gadget.sh" "$D/bin/gbos-uvc-gadget.sh"
    install -m 755 "$ROOT/scripts/camera/gbos-camera.sh" "$D/bin/gbos-camera.sh"
    cat > "$D/etc/init/gbos-camera.rc" <<'EOR'
# SPERIMENTALE: fotocamere del Pad 5 come webcam USB virtuali per il provider di Googlebook (gbos-camera.sh)
service gbos_camera /vendor/bin/gbos-camera.sh
    class late_start
    user root
    group root system camera
    seclabel u:r:vendor_qti_init_shell:s0
EOR
    chmod 644 "$D/etc/init/gbos-camera.rc" ;;
  system_ext)
    install -m 644 "$ROOT/apps/penstatus/GbosPenStatus.apk" "$D/priv-app/GbosPenStatus/GbosPenStatus.apk"
    sed -i '/^ro.build.display.id=/d' "$D/etc/build.prop"
    echo "ro.build.display.id=Googlebook OS $VER · Xiaomi Pad 5 ($G)" >> "$D/etc/build.prop"
    sed -i -E "s|^(ro.system_ext.build.fingerprint=[^:]+:[^/]+/[^/]+/[0-9]+)[^:]*:|\\1.gbos$VER:|" "$D/etc/build.prop"
    grep -q "^ro.system_ext.build.fingerprint=.*\.gbos$VER:" "$D/etc/build.prop" || { echo "impronta non cambiata"; exit 1; } ;;
  product)
    # con il display landscape nativo la boot animation (2560x1600) non va più ruotata
    sed -i '/^ro.bootanim.set_orientation_0=/d' "$D/etc/build.prop"
    sed -i '/^ro.build.display.id=/d' "$D/etc/build.prop"
    echo "ro.build.display.id=Googlebook OS $VER · Xiaomi Pad 5 ($G)" >> "$D/etc/build.prop" ;;
esac
