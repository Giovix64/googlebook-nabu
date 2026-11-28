#!/usr/bin/env bash
# Avvia la VM di Googlebook OS (mica adattato) emulando la CPU di nabu.
# Il disco work/vm/disk.raw è persistente: userdata sopravvive tra un avvio e l'altro.
#
# Uso: run_vm.sh [secondi_di_timeout]     (log seriale in work/vm/serial.log)
#   CPU=cortex-a76 SMP=8 MEM=6G  per cambiare la macchina emulata
#   GBOS_VM_GRAPHICS=0           senza scheda video (solo console seriale)
#   VNC=1                        display su vnc://127.0.0.1:5901 (VNC=n -> porta 5900+n)
#   RES=2560x1600                risoluzione dello schermo virtuale (quella di nabu)
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/../.." && pwd)
VM=$ROOT/work/vm
CPU=${CPU:-cortex-a76}
SMP=${SMP:-8}
MEM=${MEM:-6G}
VNC=${VNC:-1}
RES=${RES:-1280x800}
TIMEOUT=${1:-900}

if [ "${GBOS_VM_GRAPHICS:-1}" = 1 ]; then
  # moduli virtio-gpu di QEMU (pacchetti Arch ufficiali estratti in work/qemu-modules)
  export QEMU_MODULE_DIR=$ROOT/work/qemu-modules
  GFX=(-display none -vnc "127.0.0.1:$VNC" -serial stdio -monitor none
       -qmp "unix:$VM/qmp.sock,server=on,wait=off"
       -device "virtio-gpu-pci,xres=${RES%x*},yres=${RES#*x}"
       -device virtio-keyboard-pci -device virtio-tablet-pci)
else
  GFX=(-nographic)
fi

timeout --foreground "$TIMEOUT" qemu-system-aarch64 \
  -machine virt,gic-version=3,highmem=on \
  -cpu "$CPU" -smp "$SMP" -m "$MEM" \
  -accel tcg,thread=multi,tb-size=1024 \
  "${GFX[@]}" -no-reboot \
  -kernel "$VM/Image" -initrd "$VM/initrd.img" \
  -append "console=ttyAMA0 earlycon=pl011,0x9000000 printk.devkmsg=on loglevel=7 panic=-1 bootconfig" \
  -drive "if=none,id=disk0,file=$VM/disk.raw,format=raw" \
  -device nvme,serial=gbos0001,drive=disk0 \
  -device vhost-vsock-pci,guest-cid=3 \
  2>&1 | tee "$VM/serial.log"
