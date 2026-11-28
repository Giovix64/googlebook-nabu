#!/vendor/bin/sh
# Pubblica lo stato della penna in debug.gbos.pen = "<agganciata> <in carica> <batteria %>"
# (proprietà debug.* leggibili da qualunque app: la legge l'app GbosPenStatus per le notifiche).
# Agganciata = sensore hall GPIO 101 o 134 basso; carica e batteria dal driver idtp9418.
[ -e /sys/kernel/debug/gpio ] || mount -t debugfs none /sys/kernel/debug
P=/sys/class/power_supply/idtp9418
last=""
while true; do
  d=0
  grep -qE "gpio(101|134) *: in +low" /sys/kernel/debug/gpio && d=1
  c=$(cat $P/online 2>/dev/null); l=$(cat $P/capacity 2>/dev/null)
  s="$d ${c:-0} ${l:-0}"
  if [ "$s" != "$last" ]; then setprop debug.gbos.pen "$s"; last="$s"; fi
  sleep 2
done
