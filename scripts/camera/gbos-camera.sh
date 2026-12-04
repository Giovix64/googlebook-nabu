#!/vendor/bin/sh
# gbos-camera: fotocamere del Pad 5 nell'app Fotocamera di Googlebook.
#
# Il provider fotocamere di Googlebook accetta solo webcam USB: le due fotocamere (CAMSS + libcamera, ISP software)
# diventano due webcam USB virtuali (dummy_hcd + gadget UVC bulk usb_f_uvcb) alimentate da gbos-uvcd:
#   anteriore ov8856  -> 2717:5a01 su dummy_udc.0
#   posteriore ov13b10 -> 2717:5a02 su dummy_udc.1
# facing e dati ottici: /vendor/etc/camera/internal_usb_camera_info.txtpb.
#
# Servizio gbos_camera: oneshot, avviato a sys.boot_completed=1 (non può rallentare né bloccare l'avvio e non va in
# loop se qualcosa manca). I gadget configfs si creano una volta per avvio (rimuoverli richiede un riavvio).
# Tutto va in /data/vendor/gbos-camera.log.
L=/vendor/lib64/gbos-camera
M=$L/modules
LOG=/data/vendor/gbos-camera.log
exec > $LOG 2>&1
echo "gbos-camera $(date) uptime $(cut -d' ' -f1 /proc/uptime)"
fail() { echo "ERRORE: $*"; setprop debug.gbos.camera failed; exit 0; }

# stato per il Device helper (avviso "Camera starting" finché le fotocamere non sono pubblicate)
setprop debug.gbos.camera starting

for m in camcc-sm8150 i2c-qcom-cci ov13b10 ov8856 cn3927 qcom-camss; do
  insmod $M/$m.ko && echo "insmod $m" || echo "insmod $m: già caricato o errore"
done
[ -d /sys/class/udc/dummy_udc.0 ] || insmod $M/dummy_hcd.ko num=2 || fail "dummy_hcd"
[ -d /sys/module/usb_f_uvcb ] || insmod $M/usb_f_uvcb.ko || fail "usb_f_uvcb"
ls /sys/class/udc
# timestamp dei fotogrammi presi dall'host (quelli "hardware" del gadget fanno saltare l'ordine nel provider)
echo 0 > /sys/module/uvcvideo/parameters/hwtimestamps

# le fotocamere CAMSS devono esserci prima delle webcam (il provider pubblicherebbe webcam senza immagini)
i=0
while [ $i -lt 20 ] && [ ! -e /dev/media0 ]; do sleep 1; i=$((i + 1)); done
[ -e /dev/media0 ] || fail "CAMSS assente (/dev/media0)"

gadget() {   # gadget <nome> <pid> <udc>: crea se manca, ricollega se scollegato
  G=/config/usb_gadget/$1
  [ -d $G ] || /vendor/bin/gbos-uvc-gadget.sh up $1 $2 $3
  [ -n "$(cat $G/UDC 2>/dev/null)" ] || echo $3 > $G/UDC
  echo "$1: UDC=$(cat $G/UDC 2>/dev/null)"
}
gadget front 0x5a01 dummy_udc.0
gadget rear 0x5a02 dummy_udc.1

# nodo video di ciascun gadget: .../dummy_udc.N/gadget.M
node() {
  for v in /sys/class/video4linux/video*; do
    case $(readlink -f $v/device) in */dummy_udc.$1/gadget*) echo /dev/${v##*/}; return;; esac
  done
}
i=0
while [ $i -lt 10 ]; do
  F=$(node 0); R=$(node 1)
  [ -n "$F" ] && [ -n "$R" ] && break
  sleep 1; i=$((i + 1))
done
echo "anteriore '$F', posteriore '$R'"
[ -n "$F" ] || [ -n "$R" ] || { for v in /sys/class/video4linux/video*; do echo "$v -> $(readlink -f $v/device)"; done; fail "nodi dei gadget non trovati"; }

# pronte quando uvcvideo ha preso le webcam (gbos-uvcd le collega appena parte); qualche secondo al provider
(
  i=0
  while [ $i -lt 60 ]; do
    n=0
    for d in /sys/bus/usb/devices/*; do
      case $(cat $d/product 2>/dev/null) in "Pad 5 "*) [ -e $d/${d##*/}:1.1/driver ] && n=$((n + 1));; esac
    done
    [ $n -ge 1 ] && [ $n -ge $(( ${F:+1} + ${R:+1} )) ] && break
    sleep 1; i=$((i + 1))
  done
  sleep 3; setprop debug.gbos.camera ready; echo "pronte (webcam viste dall'host: $n)"
) &

# fotogrammi da 33 ms (30 fps): l'esposizione automatica può arrivare a 33 ms invece di 13 (meno rumore)
export LD_LIBRARY_PATH=$L LIBCAMERA_IPA_MODULE_PATH=$L/ipa LIBCAMERA_IPA_PROXY_PATH=$L/proxy \
       LIBCAMERA_IPA_CONFIG_PATH=/vendor/etc/gbos-camera LIBCAMERA_LOG_LEVELS="*:WARN" LIBCAMERA_SOFTISP_MODE=cpu \
       LIBCAMERA_SIMPLE_FRAME_DURATION_US=33333
/vendor/bin/gbos-uvcd ${F:+front=$F} ${R:+rear=$R}
echo "gbos-uvcd terminato ($?)"
setprop debug.gbos.camera failed
