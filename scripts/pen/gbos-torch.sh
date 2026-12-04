#!/vendor/bin/sh
# Torcia: rispecchia il file scritto dal tile "Flashlight" dell'app Device helper
# (/data/media/<utente>/Android/data/com.gbos.*/files/torch: 1/0) sul LED flash del PM8150L.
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
  sleep 1
done
