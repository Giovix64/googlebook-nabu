#!/usr/bin/env bash
# Avvia il kernel di mica in QEMU emulando la CPU di nabu (Cortex-A76, ARMv8.2).
# Il disco è l'immagine recovery di mica in sola lettura (snapshot=on: le scritture
# finiscono in un file temporaneo e vengono buttate).
#
# Uso: run_stage1.sh [secondi_di_timeout]   (log in work/qemu/stage1/serial.log)
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/../.." && pwd)
OUT=$ROOT/work/qemu/stage1
IMG=$ROOT/downloads/mica/android-desktop_signed_recovery_image.bin
CPU=${CPU:-cortex-a76}
SMP=${SMP:-8}
MEM=${MEM:-6G}
TIMEOUT=${1:-600}

timeout --foreground "$TIMEOUT" qemu-system-aarch64 \
  -machine virt,gic-version=3,highmem=on \
  -cpu "$CPU" -smp "$SMP" -m "$MEM" \
  -accel tcg,thread=multi,tb-size=1024 \
  -nographic -no-reboot \
  -kernel "$OUT/Image" -initrd "$OUT/initrd.img" \
  -append "console=ttyAMA0 earlycon=pl011,0x9000000 printk.devkmsg=on loglevel=7 panic=-1 bootconfig kvm-arm.mode=none" \
  -drive "if=none,id=disk0,file=$IMG,format=raw,snapshot=on" \
  -device nvme,serial=gbos0001,drive=disk0 \
  2>&1 | tee "$OUT/serial.log"
