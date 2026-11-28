#!/usr/bin/env bash
# Una riga di stato della VM: acceso/spento, tempo di boot, ultima tappa raggiunta, adb.
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
L=$ROOT/work/vm/serial.log
if pgrep -f '[q]emu-system-aarch64 -machine' >/dev/null; then st="VM accesa"; else st="VM spenta"; fi
t=$(tail -1 "$L" 2>/dev/null | grep -oE '^\[ *[0-9.]+\]' | tr -d '[] ')
last=$(grep -oE "processing action \((post-fs-data|zygote-start|boot|nonencrypted)\) from \(/system/etc/init/hw/init.rc|starting service '(vold|keystore2|zygote|surfaceflinger|bootanim|adbd)'|Service '(surfaceflinger|zygote|adbd|bootanim)' \(pid [0-9]+\) (received [A-Z]+|exited with status [0-9]+)|sys.boot_completed" "$L" 2>/dev/null | tail -1 \
  | sed -E "s/processing action \(([a-z-]+)\).*/fase \1/; s/starting service '([^']+)'/avviato \1/; s/Service '([^']+)' \(pid [0-9]+\) /\1: /")
sf=$(grep -cE "'surfaceflinger' \(pid [0-9]+\) received" "$L" 2>/dev/null)
adb_st=$(adb devices 2>/dev/null | grep -E 'vsock:3:5555' | awk '{print $2}')
echo "$st | t=${t:-?}s | ultima tappa: ${last:-—} | crash SF: ${sf:-0} | adb: ${adb_st:-non connesso}"
if [ "$adb_st" = device ]; then
  bp=$(adb -s vsock:3:5555 logcat -d -b events 2>/dev/null | grep -oE 'boot_progress_[a-z_]+|wm_boot_animation_done|sf_stop_bootanim' | tail -1)
  bc=$(adb -s vsock:3:5555 shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')
  echo "    android: ultima tappa=${bp:-?}  boot_completed=${bc:-0}"
fi
