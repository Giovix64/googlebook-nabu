#!/usr/bin/env bash
# v0.4.19 (SPERIMENTALE): fotocamere nell'app Fotocamera. Sostituisce la 0.4.18, ritirata: restava su schermo nero
# (avvio mai completato) per il display landscape nativo (ro.surface_flinger.primary_display_orientation, qui tolto:
# la boot animation, la rotazione e il Device helper restano come nella 0.4.17) e il servizio fotocamera andava in
# loop di riavvii. Ora gbos_camera è oneshot, parte a sys.boot_completed=1 e scrive /data/vendor/gbos-camera.log.
#
# Fotocamere: Googlebook ha solo il provider per webcam USB; le fotocamere del Pad 5 (CAMSS, patches/kernel/0049 e
# 0050, DTB con i nodi camera in vendor_boot) passano da libcamera (ISP software, CPU) e diventano due webcam USB
# virtuali: dummy_hcd (num=2) + usb_f_uvcb (UVC con streaming bulk) + gbos-uvcd. Anteriore 2717:5a01, posteriore
# 2717:5a02 (internal_usb_camera_info.txtpb). Turnip: u_gralloc legge il fourcc dal handle minigbm (YCbCr_420_888 =
# NV12). Device helper 2.2.8: avviso "Camera starting". gbos-ota: motivo del rifiuto di gbos-slot nel messaggio e in
# /data/vendor/gbos-slot.log.
# Uso: VB_DTB=work/camera/sm8150-xiaomi-nabu.dtb PARTS="vendor system_ext product" \
#        scripts/release/patch_release.sh release/googlebook-nabu-v0.4.17 googlebook-nabu-v0.4.19 $0
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../../.." && pwd); D=$1
VER=0.4.19
G=CL3B.260622.286.R2
CAM=$ROOT/work/camera
LC=$ROOT/work/src/libcamera-build
case $2 in
  vendor)
    sed -i '/^ro.vendor.gbos.version=/d' "$D/build.prop"; echo "ro.vendor.gbos.version=$VER" >> "$D/build.prop"
    install -m 755 "$ROOT/scripts/update/gbos-ota.sh" "$D/bin/gbos-ota.sh"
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
    disabled
    oneshot
    user root
    group root system camera
    seclabel u:r:vendor_qti_init_shell:s0

on property:sys.boot_completed=1
    start gbos_camera
EOR
    chmod 644 "$D/etc/init/gbos-camera.rc" ;;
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
