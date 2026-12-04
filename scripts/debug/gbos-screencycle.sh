#!/system/bin/sh
# gbos-screencycle: spegne e riaccende lo schermo da solo, a tempi casuali, per riprodurre i riavvii del display e
# misurarne la frequenza (cicli prima del crash) in modo oggettivo, anche a cavo USB staccato.
#   gbos-screencycle.sh [cicli] [etichetta]      (da root; si stacca dalla shell e continua senza cavo)
# Log: /data/vendor/gbos-stress/cycle-<etichetta>-<data>.log, una riga per fase, scritta su disco subito.
# Dopo un riavvio: l'ultima riga dice ciclo e fase del crash; /data/vendor/gbos-kmsg/ ha il log del kernel.
# Fermarlo: touch /data/vendor/gbos-stress/stop
N=${1:-300}; TAG=${2:-test}
D=/data/vendor/gbos-stress; mkdir -p $D; rm -f $D/stop
L=$D/cycle-$TAG-$(date +%Y%m%d-%H%M%S).log
up() { cut -d' ' -f1 /proc/uptime; }
log() { echo "$1 $2 up=$(up) $(date +%H:%M:%S) $4" >> $L; sync; }
log 0 start "" "versione=$(getprop ro.vendor.gbos.version) build=$(getprop ro.build.display.id | tr ' ' '_') usb=$(cat /sys/class/power_supply/usb/online 2>/dev/null)"
i=1
while [ $i -le $N ] && [ ! -f $D/stop ]; do
  off=$((3 + RANDOM % 38)); on=$((3 + RANDOM % 10))
  log $i off "" "per ${off}s"
  input keyevent KEYCODE_SLEEP
  sleep $off
  log $i on "" "per ${on}s"
  input keyevent KEYCODE_WAKEUP
  sleep $on
  i=$((i + 1))
done
log $i fine "" "$([ -f $D/stop ] && echo fermato || echo completato)"
