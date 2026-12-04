#!/usr/bin/env bash
# v0.4.38: TERMINALE LINUX (gbos-linux: Debian in contenitore, ttyd, app 2.5.0 con Terminal e scheda Linux, app grafiche nel launcher). Base 0.4.37NT.
#  - usb_f_uvcb.ko: in bulk l'host smette di leggere senza avvisare; le richieste USB in coda restavano dentro
#    dummy_hcd e si completavano nello stream successivo, mentre req_free veniva ricreata senza lock -> lista
#    corrotta, BUG/panic (anche sulla 0.4.35, al 2°-3° cambio fotocamera). Allo stop l'endpoint viene disabilitato e
#    riabilitato (richieste annullate) e si aspettano i completamenti che hanno già preso un buffer.
#  - libcamera (simple): allo stop le richieste in attesa dei metadati dell'IPA non venivano mai completate ->
#    ASSERT(queuedRequests_.empty()), gbos-uvcd moriva (fotocamera bloccata fino al riavvio). Ora completate/annullate.
#    Più: LIBCAMERA_SIMPLE_FRAME_DURATION_US (fotogrammi da 33 ms, esposizione fino a 33 ms) e Awb "strength".
#  - gbos-uvcd: autofocus a contrasto della posteriore (cn3927), guadagno digitale ov13b10 1x, contrasto 1,4 e
#    saturazione 1,2. Tuning: livello del nero, grey world parziale 0.8, CCM identità.
#  - gbos-kmsglog: log numerati per avvio (la pulizia cancellava proprio il log del crash). (fotocamera come 0.4.36).
#  - MICROFONO (patches/kernel/0066 q6asm-dai/q6routing: riproduzione e cattura sullo stesso frontend, sessione ASM
#    separata per la cattura): catena MIUI in gbos-audio-route.sh (ADC3->DEC5->TX5, ADC1->DEC6->TX6, MultiMedia1),
#    /vendor/etc/primary_audio_policy_configuration.xml senza FM Tuner/Telephony (ingressi finti dell'HAL AIDL di
#    esempio, il Registratore li sceglieva = rumore). debug.gbos.mic=ok/restart (dopo un riavvio dell'ADSP il WCD934x
#    non riapre le porte TX): Settings for tablet > Microphone > Check, riavvio con files/ota/reboot_now (gbos-ota).
#  - patches/kernel/0059 di nuovo (slimbus.ko, soundwire-qcom.ko), 0067 UFS HS Rate-A per memorie UFS >= 4.0.
#  App 2.4.4.
# Uso: VB_DROP="+lib/modules/q6asm-dai.ko=work/audio-fix/0.4.36/q6asm-dai.ko +lib/modules/q6routing.ko=work/audio-fix/0.4.36/q6routing.ko +lib/modules/ufs-qcom.ko=work/audio-fix/0.4.36/ufs-qcom.ko +lib/modules/slimbus.ko=work/audio-fix/0.4.36/slimbus.ko +lib/modules/soundwire-qcom.ko=work/audio-fix/0.4.36/soundwire-qcom.ko" \
#      GBOS_VER=0.4.38NT PARTS="vendor system_ext product" \
#        scripts/release/patch_release.sh release/googlebook-nabu-v0.4.37NT googlebook-nabu-v0.4.38NT $0
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../../.." && pwd); D=$1
VER=${GBOS_VER:-0.4.38NT}
G=CL3B.260622.286.R2
LC=$ROOT/work/src/libcamera-build
CAM=$ROOT/work/camera
case $2 in
  vendor)
    sed -i '/^ro.vendor.gbos.version=/d' "$D/build.prop"; echo "ro.vendor.gbos.version=$VER" >> "$D/build.prop"
    install -m 755 "$ROOT/scripts/debug/gbos-kmsglog.sh" "$D/bin/gbos-kmsglog.sh"
    grep -q 'seq' "$D/bin/gbos-kmsglog.sh" || { echo "registro senza numerazione"; exit 1; }
    L=$D/lib64/gbos-camera
    [ -d "$L/modules" ] || { echo "manca $L (base senza fotocamere?)"; exit 1; }
    install -m 644 "$CAM/usb_f_uvcb.ko" "$L/modules/usb_f_uvcb.ko"
    install -m 644 "$LC/src/libcamera/libcamera.so" "$LC/src/libcamera/base/libcamera-base.so" "$L/"
    install -m 644 "$LC/src/ipa/simple/ipa_soft_simple.so" "$LC/src/ipa/simple/ipa_soft_simple.so.sign" "$L/ipa/"
    install -m 755 "$LC/src/libcamera/proxy/worker/soft_ipa_proxy" "$L/proxy/soft_ipa_proxy"
    install -m 644 "$ROOT/scripts/camera/etc/simple/ov8856.yaml" "$ROOT/scripts/camera/etc/simple/ov13b10.yaml" \
      "$D/etc/gbos-camera/simple/"
    install -m 755 "$CAM/libcamera/gbos-uvcd" "$D/bin/gbos-uvcd"
    install -m 755 "$ROOT/scripts/camera/gbos-camera.sh" "$D/bin/gbos-camera.sh"
    install -m 755 "$ROOT/scripts/audio/gbos-audio-route.sh" "$D/bin/gbos-audio-route.sh"
    install -m 755 "$ROOT/scripts/update/gbos-ota.sh" "$D/bin/gbos-ota.sh"
    install -m 755 "$ROOT/scripts/linux/gbos-linux.sh" "$D/bin/gbos-linux.sh"
    install -m 644 "$ROOT/scripts/linux/gbos-catalog.sh" "$D/bin/gbos-catalog.sh"   # copiato in Debian da gbos-linux apps
    # SysV IPC emulato per le app di Debian (kernel senza CONFIG_SYSVIPC): scripts/linux/sysv-shim/build.sh
    bash "$ROOT/scripts/linux/sysv-shim/build.sh" >/dev/null
    install -D -m 644 "$ROOT/scripts/linux/sysv-shim/gbos-sysv.so" "$D/etc/gbos-linux/gbos-sysv.so"
    grep -q "app:\*" "$D/bin/gbos-ota.sh" || { echo "gbos-ota senza app:<id>"; exit 1; }
    grep -q "linux_cmd" "$D/bin/gbos-ota.sh" || { echo "gbos-ota senza linux_cmd"; exit 1; }
    install -m 644 "$ROOT/scripts/audio/etc/primary_audio_policy_configuration.xml" "$D/etc/primary_audio_policy_configuration.xml"
    grep -q "mic_on" "$D/bin/gbos-audio-route.sh" || { echo "gbos-audio-route senza microfono"; exit 1; }
    grep -q "reboot_now" "$D/bin/gbos-ota.sh" || { echo "gbos-ota senza reboot_now"; exit 1; }
    ! grep -q '"FM Tuner" type' "$D/etc/primary_audio_policy_configuration.xml" || { echo "policy con FM Tuner"; exit 1; }
    # controlli: i file giusti sono dentro
    grep -q "autofocus" "$D/bin/gbos-uvcd" || { echo "gbos-uvcd senza autofocus"; exit 1; }
    grep -q "completeStalledRequests\|FRAME_DURATION" "$L/libcamera.so" || { echo "libcamera vecchia"; exit 1; }
    grep -q "endpoint non riabilitato" "$L/modules/usb_f_uvcb.ko" || { echo "usb_f_uvcb vecchio"; exit 1; }
    grep -q "FRAME_DURATION_US=33333" "$D/bin/gbos-camera.sh" || { echo "gbos-camera.sh vecchio"; exit 1; }
    grep -q "strength" "$D/etc/gbos-camera/simple/ov13b10.yaml" || { echo "tuning vecchio"; exit 1; } ;;
  system_ext)
    install -m 644 "$ROOT/apps/penstatus/GbosPenStatus.apk" "$D/priv-app/GbosPenStatus/GbosPenStatus.apk"
    # Termux:X11 (GPL-3.0, https://github.com/termux/termux-x11, APK ufficiale 1.03.01 in work/linux/x11): la finestra
    # delle app grafiche Linux, ora nella ROM (prima andava installata a parte: "Termux:X11 is not installed").
    # Librerie native non compresse con extractNativeLibs=false: basta l'APK, anche come app di sistema
    install -D -m 644 "$ROOT/work/linux/x11/termux-x11.apk" "$D/app/TermuxX11/TermuxX11.apk"
    # app Linux nel launcher: overlay con nome e icona (LinuxApps.publish) -> CHANGE_OVERLAY_PACKAGES. Con
    # ro.control_privapp_permissions=enforce un permesso privilegiato non in allowlist blocca l'avvio: stessa release
    P=$D/etc/permissions/privapp-permissions-gbos.xml
    grep -q CHANGE_OVERLAY_PACKAGES "$P" || \
      sed -i 's|^\( *\)<permission name="android.permission.CHANGE_CONFIGURATION" />|&\n\1<permission name="android.permission.CHANGE_OVERLAY_PACKAGES" />|' "$P"
    grep -q CHANGE_OVERLAY_PACKAGES "$P" || { echo "allowlist senza CHANGE_OVERLAY_PACKAGES"; exit 1; }
    sed -i '/^ro.build.display.id=/d' "$D/etc/build.prop"
    echo "ro.build.display.id=Googlebook OS $VER · Xiaomi Pad 5 ($G)" >> "$D/etc/build.prop"
    sed -i -E "s|^(ro.system_ext.build.fingerprint=[^:]+:[^/]+/[^/]+/[0-9]+)[^:]*:|\\1.gbos$VER:|" "$D/etc/build.prop"
    grep -q "^ro.system_ext.build.fingerprint=.*\.gbos$VER:" "$D/etc/build.prop" || { echo "impronta non cambiata"; exit 1; } ;;
  product)
    sed -i '/^ro.build.display.id=/d' "$D/etc/build.prop"
    echo "ro.build.display.id=Googlebook OS $VER · Xiaomi Pad 5 ($G)" >> "$D/etc/build.prop" ;;
esac
