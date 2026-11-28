#!/usr/bin/env bash
# Autorizza la chiave adb del PC dentro la VM (spenta): scrive /data/misc/adb/adb_keys
# con proprietario, permessi ed etichetta SELinux giusti. Serve un primo boot già fatto
# (che crea /data/misc/adb) e userdata non cifrata (build di debug).
#
# Uso: vm_adbkey.sh [chiave.pub]   (default ~/.android/adbkey.pub)
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
VM=$ROOT/work/vm
KEY=${1:-$HOME/.android/adbkey.pub}
if pgrep -f "qemu-system-aarch64.*$VM/disk.raw" >/dev/null; then
  echo "La VM è accesa: spegnila prima" >&2; exit 1
fi
OFF=$(python3 -I "$ROOT/scripts/gpt.py" "$VM/disk.raw" | awk '$2=="userdata"{print $3}')
UD=$VM/userdata.img
python3 -I "$ROOT/scripts/gpt.py" "$VM/disk.raw" --extract userdata "$VM" >/dev/null
# la VM viene spenta di colpo: prima si riproduce il journal ext4, altrimenti debugfs
# lavora su bitmap vecchie e riusa inode già occupati
e2fsck -fy "$UD" >/dev/null 2>&1 || true
debugfs -R "stat /misc/adb" "$UD" 2>/dev/null | grep -q "Type: *directory" || { echo "/data/misc/adb non esiste ancora: fai prima un boot" >&2; exit 1; }
debugfs -w -f - "$UD" 2>&1 <<EOF | grep -vE "^debugfs [0-9]|ext2_lookup" || true
cd /misc
cd adb

write $KEY adb_keys
set_inode_field adb_keys uid 1000
set_inode_field adb_keys gid 2000
set_inode_field adb_keys mode 0100640
ea_set adb_keys security.selinux u:object_r:adb_keys_file:s0
EOF
debugfs -R "stat /misc/adb/adb_keys" "$UD" 2>/dev/null | grep -E 'Mode|User' | head -2
debugfs -R "ea_get /misc/adb/adb_keys security.selinux" "$UD" 2>/dev/null
e2fsck -fy "$UD" >/dev/null 2>&1 || true   # aggiorna le quote (debugfs non lo fa)
e2fsck -fn "$UD" >/dev/null 2>&1 && echo "filesystem coerente" || { echo "e2fsck segnala errori: non scrivo il disco" >&2; exit 1; }
# riscrive userdata dentro il disco della VM
dd if="$UD" of="$VM/disk.raw" bs=4M seek="$OFF" oflag=seek_bytes conv=notrunc status=none
echo "chiave autorizzata"
