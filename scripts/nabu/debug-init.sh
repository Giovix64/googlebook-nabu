#!/bin/busybox sh
# /init del ramdisk di diagnostica per Xiaomi Pad 5 (nabu) con il kernel GKI di Google.
# Obiettivo: provare kernel + moduli + DTB sull'hardware vero e avere una shell dal PC:
#   - console seriale via USB (gadget ACM)  -> sul PC: /dev/ttyACM0
#   - rete via USB (gadget NCM) + telnet    -> sul PC: telnet 172.16.42.1
# Niente viene scritto sullo storage del tablet.
/bin/busybox --install -s /bin
export PATH=/bin
mkdir -p /proc /sys /dev /tmp /run /mnt /config
mount -t proc proc /proc
mount -t sysfs sysfs /sys
mount -t tmpfs -o mode=0755 dev /dev
mkdir -p /dev/pts && mount -t devpts devpts /dev/pts
mknod -m 600 /dev/kmsg c 1 11; mknod -m 600 /dev/console c 5 1; mknod -m 666 /dev/null c 1 3
mount -t configfs configfs /config 2>/dev/null || mount -t configfs configfs /sys/kernel/config
mount -t pstore pstore /sys/fs/pstore 2>/dev/null
mount -t debugfs debugfs /sys/kernel/debug 2>/dev/null
echo 0 > /proc/sys/kernel/panic            # in caso di panic resta fermo invece di riavviarsi
echo 8 > /proc/sys/kernel/printk

LOG=/tmp/gbos-debug.log
log() { echo "[gbos] $*" | tee -a $LOG > /dev/kmsg; }
log "init di diagnostica avviato, kernel $(uname -r)"

# log del tentativo precedente, se il kernel era crashato (ramoops)
[ -d /sys/fs/pstore ] && cp -a /sys/fs/pstore /tmp/pstore-precedente 2>/dev/null && log "pstore: $(ls /sys/fs/pstore | tr '\n' ' ')"

# /dev e caricamento dei moduli in base ai dispositivi del device tree (come ueventd)
cat > /etc/mdev.conf <<'EOF'
$MODALIAS=.*  0:0 660 @modprobe -q -b "$MODALIAS"
.*            0:0 660
EOF
# il GKI non ha CONFIG_UEVENT_HELPER (/proc/sys/kernel/hotplug): mdev in modalità demone,
# in ascolto degli uevent via netlink come ueventd
# QRTR non è un dispositivo (mdev non lo carica): senza, i DSP danno "failed to initialize qmi handle"
modprobe -q qrtr; modprobe -q qrtr-smd
mdev -s
mdev -d
# la retroilluminazione KTZ8866 (i2c 0-0011) non arriva sempre via modalias: senza, il DSI resta in attesa
modprobe -q ktz8866
# il touch e lo SPI vanno caricati tardi (README di nabu/6.14.11): li blocchiamo per ora
for pass in 1 2 3 4 5; do
  find /sys/devices -name uevent | while read u; do echo add > "$u" 2>/dev/null; done
  sleep 2
  log "passata $pass: moduli caricati $(wc -l < /proc/modules)"
done

# touch NT36523 e bus SPI GENI per ultimi (README nabu/6.14.11: troppo presto bloccano l'avvio)
for m in spi-geni-qcom nt36523_ts; do
  f=$(ls /lib/modules-tardivi/$m*.ko 2>/dev/null | head -1)
  [ -n "$f" ] && insmod "$f" && log "caricato tardi: $m"
done
sleep 2
# il modem (MPSS) nel DTS di nabu non parte da solo
for r in /sys/class/remoteproc/remoteproc*; do
  grep -q modem "$r/firmware" 2>/dev/null && [ "$(cat $r/state)" = offline ] && echo start > "$r/state" && log "modem avviato"
done
# USB gadget: ACM (console) + NCM (rete)
UDC=""
for i in $(seq 1 30); do UDC=$(ls /sys/class/udc 2>/dev/null | head -1); [ -n "$UDC" ] && break; sleep 1; done
log "controller USB: ${UDC:-NESSUNO}"
if [ -n "$UDC" ]; then
  G=/config/usb_gadget/g1
  mkdir -p $G && cd $G
  echo 0x18d1 > idVendor; echo 0x4ee7 > idProduct
  mkdir -p strings/0x409
  echo "gbos-nabu" > strings/0x409/serialnumber
  echo "Googlebook OS port" > strings/0x409/manufacturer
  echo "Xiaomi Pad 5 debug" > strings/0x409/product
  mkdir -p configs/c.1/strings/0x409 functions/acm.gs0 functions/ncm.usb0
  echo "acm+ncm" > configs/c.1/strings/0x409/configuration
  ln -s functions/acm.gs0 configs/c.1/
  ln -s functions/ncm.usb0 configs/c.1/
  echo "$UDC" > UDC
  cd /
  sleep 2
  ifconfig usb0 172.16.42.1 netmask 255.255.255.0 up 2>/dev/null && log "rete USB: 172.16.42.1"
  telnetd -l /bin/sh -p 23 && log "telnet attivo"
fi

# riepilogo utile all'inizio della sessione
{
  echo "=== moduli caricati ($(wc -l < /proc/modules)) ==="; cut -d' ' -f1 /proc/modules | sort | tr '\n' ' '; echo
  echo "=== dischi ==="; cat /proc/partitions
  echo "=== DRM ==="; ls /sys/class/drm 2>/dev/null
  echo "=== dispositivi rimasti senza driver (deferred) ==="; cat /sys/kernel/debug/devices_deferred 2>/dev/null
} >> $LOG

# shell sulla console seriale USB, per sempre
while true; do
  if [ -e /dev/ttyGS0 ]; then
    setsid sh -c 'exec sh -l </dev/ttyGS0 >/dev/ttyGS0 2>&1'
  else
    sleep 5
  fi
done
