#!/vendor/bin/sh
# Webcam USB virtuale per il provider fotocamere di Googlebook (che accetta solo webcam USB vere).
#
# dummy_hcd crea un controller USB host e un controller "device" collegati in software; su quest'ultimo si
# configura un gadget UVC (webcam standard). L'host lo enumera come una webcam vera: uvcvideo crea il suo
# /dev/videoN, con descrittori USB e VID:PID, e il provider android-desktop lo pubblica ad Android.
# Le immagini le scrive il lato gadget (funzione UVC, un altro /dev/videoM) partendo da libcamera.
#
#   gbos-uvc-gadget.sh up <nome> <pid> <udc> [larghezza altezza ...]   crea e collega il gadget all'UDC
#   gbos-uvc-gadget.sh down <nome>                                      lo stacca e lo rimuove
#
# Una webcam per UDC (dummy_hcd num=2 -> dummy_udc.0, dummy_udc.1): il provider distingue le fotocamere dal VID:PID
# (anteriore 2717:5a01, posteriore 2717:5a02, vedi internal_usb_camera_info.txtpb). Nota: con il configfs di
# Android un gadget rimosso non si può ricreare fino al riavvio, quindi si crea una volta sola per avvio.
set -e
CFG=/config/usb_gadget
cmd=$1; name=$2; pid=$3; udc=$4; shift 4 2>/dev/null || shift $#
G=$CFG/$name

frame() {   # frame <dir formato> <w> <h>: un formato YUYV a 30 fps
  d=$1/${2}x${3}p; mkdir -p $d
  echo $2 > $d/wWidth; echo $3 > $d/wHeight
  echo $(($2 * $3 * 2)) > $d/dwMaxVideoFrameBufferSize
  echo $(($2 * $3 * 2 * 8 * 30)) > $d/dwMinBitRate; echo $(($2 * $3 * 2 * 8 * 30)) > $d/dwMaxBitRate
  echo 333333 > $d/dwDefaultFrameInterval
  printf '333333\n666666\n' > $d/dwFrameInterval
}

case $cmd in
up)
  [ -d /sys/class/udc/dummy_udc.0 ] || insmod /vendor/lib64/gbos-camera/modules/dummy_hcd.ko num=2 2>/dev/null || true
  [ -d /sys/module/usb_f_uvcb ] || insmod /vendor/lib64/gbos-camera/modules/usb_f_uvcb.ko 2>/dev/null || true
  mkdir -p $G; cd $G
  # configfs vuole destinazioni assolute nei link
  echo 0x2717 > idVendor; echo $pid > idProduct; echo 0x0200 > bcdUSB; echo 0x0100 > bcdDevice
  echo 0xEF > bDeviceClass; echo 0x02 > bDeviceSubClass; echo 0x01 > bDeviceProtocol   # IAD (come le webcam)
  mkdir -p strings/0x409
  echo "Xiaomi" > strings/0x409/manufacturer; echo "Pad 5 $name camera" > strings/0x409/product
  echo "nabu-$name" > strings/0x409/serialnumber
  # funzione "uvcb" (modulo usb_f_uvcb: UVC con streaming bulk, perché dummy_hcd non emula l'isocrono)
  F=functions/uvcb.0; mkdir -p $F
  mkdir -p $F/control/header/h; ln -s $G/$F/control/header/h $G/$F/control/class/fs/h; ln -s $G/$F/control/header/h $G/$F/control/class/ss/h
  U=$F/streaming/uncompressed/u; mkdir -p $U
  if [ $# -ge 2 ]; then while [ $# -ge 2 ]; do frame $U $1 $2; shift 2; done; else frame $U 1280 720; frame $U 1280 960; frame $U 640 480; fi
  mkdir -p $F/streaming/header/h; ln -s $G/$U $G/$F/streaming/header/h/u
  for s in fs hs ss; do ln -s $G/$F/streaming/header/h $G/$F/streaming/class/$s/h; done
  mkdir -p configs/c.1/strings/0x409; echo "UVC" > configs/c.1/strings/0x409/configuration; echo 500 > configs/c.1/MaxPower
  # niente "ln -f": il toybox della vendor crea il link con un nome temporaneo e lo rinomina, configfs lo rifiuta (EPERM)
  [ -L configs/c.1/uvcb.0 ] || ln -s $G/$F configs/c.1/uvcb.0
  echo $udc > UDC
  echo "gadget $name collegato a $udc"
  ;;
down)
  [ -d $G ] || exit 0
  echo "" > $G/UDC 2>/dev/null || true
  rm -f $G/configs/c.1/uvcb.0
  find $G/functions/uvcb.0/streaming/class $G/functions/uvcb.0/control/class -type l -exec rm -f {} + 2>/dev/null || true
  rm -f $G/functions/uvcb.0/streaming/header/h/u
  for d in $G/functions/uvcb.0/streaming/uncompressed/u/*/; do rmdir $d 2>/dev/null; done
  rmdir $G/functions/uvcb.0/streaming/uncompressed/u $G/functions/uvcb.0/streaming/header/h \
        $G/functions/uvcb.0/control/header/h $G/functions/uvcb.0 $G/configs/c.1/strings/0x409 $G/configs/c.1 \
        $G/strings/0x409 $G 2>/dev/null || true
  ;;
esac
