#!/usr/bin/env bash
# Ciclo completo da zero: ricostruisce il disco della VM, primo boot (crea /data),
# autorizza la chiave adb, poi avvia la VM "vera" in primo piano.
#
# Uso: vm_fresh.sh [secondi_del_boot_finale]
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
Q=$ROOT/scripts/qemu
pkill -f '[q]emu-system-aarch64 -machine' || true
adb disconnect vsock:3:5555 >/dev/null 2>&1 || true
sleep 1
echo "== build"; "$Q/build_vm.sh" 2>&1 | grep -E 'voci|userdata:'
parted -s "$ROOT/work/vm/disk.raw" print 2>&1 | grep -iE 'userdata|error|warning|disk ' | head -5
echo "== primo boot (crea /data)"
"$Q/run_vm.sh" 150 >/dev/null 2>&1 || true
cp "$ROOT/work/vm/serial.log" "$ROOT/work/vm/serial-firstboot.log"
echo "== chiave adb"; "$Q/vm_adbkey.sh" 2>&1 | grep -E 'coerente|autorizzata|errori|Mode'
echo "== boot finale"
"$Q/run_vm.sh" "${1:-3600}"
