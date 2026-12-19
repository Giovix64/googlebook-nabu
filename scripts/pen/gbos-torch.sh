#!/vendor/bin/sh
# Torcia: rispecchia il file scritto dal tile "Flashlight" dell'app Device helper
# (/data/media/<utente>/Android/data/com.gbos.*/files/torch: 1/0) sul LED flash del PM8150L.
# 1.0.16: a schermo spento ogni 15 s (sleep è un processo: meno risvegli). La torcia si spegne dal tile,
# quindi a schermo acceso: lì il controllo resta ogni secondo.
# schermo acceso? (letto senza processi; se il file manca si considera acceso)
scr_on() { _s=; read -r _s < /sys/class/drm/card0-DSI-1/dpms 2>/dev/null; [ "$_s" != Off ]; }
last=""
while true; do
  want=0
  for f in /data/media/*/Android/data/com.gbos.*/files/torch; do
    v=; [ -f "$f" ] && read -r v < "$f"   # senza cat: un processo ogni 0,4 s teneva sveglia la CPU
    [ "$v" = 1 ] && want=1
  done
  if [ "$want" != "$last" ]; then
    for l in /sys/class/leds/*flash*; do
      [ -e "$l/brightness" ] || continue
      if [ "$want" = 1 ]; then cat "$l/max_brightness" > "$l/brightness"; else echo 0 > "$l/brightness"; fi
    done
    last="$want"
  fi
  if scr_on; then sleep 1; else sleep 15; fi
done
