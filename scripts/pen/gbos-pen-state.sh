#!/vendor/bin/sh
# Pubblica lo stato della penna in debug.gbos.pen = "<agganciata> <in carica> <batteria %>"
# (proprietà debug.* leggibili da qualunque app: la legge l'app GbosPenStatus per le notifiche).
# Agganciata = sensore hall GPIO 101 o 134 basso; carica e batteria dal driver idtp9418.
[ -e /sys/kernel/debug/gpio ] || mount -t debugfs none /sys/kernel/debug
P=/sys/class/power_supply/idtp9418
# 1.0.16: a schermo spento ogni 30 s e letture senza cat (meno processi e risvegli)
# schermo acceso? (letto senza processi; se il file manca si considera acceso)
scr_on() { _s=; read -r _s < /sys/class/drm/card0-DSI-1/dpms 2>/dev/null; [ "$_s" != Off ]; }
last=""
while true; do
  d=0
  grep -qE "gpio(101|134) *: in +low" /sys/kernel/debug/gpio && d=1
  c=; l=; read -r c < $P/online 2>/dev/null; read -r l < $P/capacity 2>/dev/null
  s="$d ${c:-0} ${l:-0}"
  if [ "$s" != "$last" ]; then setprop debug.gbos.pen "$s"; last="$s"; fi
  if scr_on; then sleep 2; else sleep 30; fi
done
