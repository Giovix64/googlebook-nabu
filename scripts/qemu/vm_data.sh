#!/usr/bin/env bash
# Legge file da /data della VM spenta (userdata non cifrata, build di debug).
#
# Uso: vm_data.sh ls /tombstones          elenca una cartella
#      vm_data.sh cat /tombstones/tombstone_00
#      vm_data.sh get /system/dropbox OUTDIR   copia ricorsiva
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
VM=$ROOT/work/vm
if pgrep -f "qemu-system-aarch64.*$VM/disk.raw" >/dev/null; then
  echo "La VM è accesa: spegnila prima di leggere il disco" >&2; exit 1
fi
UD=$VM/userdata.img
python3 -I "$ROOT/scripts/gpt.py" "$VM/disk.raw" --extract userdata "$VM" >/dev/null
e2fsck -fy "$UD" >/dev/null 2>&1 || true   # riproduce il journal (VM spenta di colpo)
case "$1" in
  ls)  debugfs -R "ls -l $2" "$UD" 2>/dev/null ;;
  cat) debugfs -R "cat $2" "$UD" 2>/dev/null ;;
  get) mkdir -p "$3"; debugfs -R "rdump $2 $3" "$UD" 2>/dev/null; ls -l "$3" ;;
esac
