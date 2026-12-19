#!/vendor/bin/sh
# SPERIMENTALE (0.4.14): tiene acceso il DSP dei sensori (SLPI) servendogli i file via FastRPC.
#
# SLPI parte all'avvio (gbos-nabu.rc), ma il suo "sensor_process" chiede al sistema principale, via FastRPC
# (/dev/fastrpc-sdsp), il registry dei sensori: senza risposta dopo ~40 s il watchdog del DSP lo fa crashare
# ("USER-PD DOG detects stalled initialization") e SLPI resta spento. hexagonrpcd (linux-msm, per il driver
# FastRPC mainline) risponde a queste richieste con i file di /vendor/etc/hexagonrpcd-root:
#   sensors/registry      -> /mnt/vendor/persist/sensors/registry/registry  (registry Xiaomi del tablet)
#   sensors/sns_reg.conf     configurazione del registry
#   socinfo               -> /sys/devices/soc0
# Il nodo /dev/fastrpc-sdsp esiste solo mentre SLPI è acceso: lo si aspetta e si avvia hexagonrpcd subito.
# Stato in debug.gbos.sensors (waiting / running / stopped), log in /data/vendor/gbos/hexagonrpcd.log.
#
# 1.0.19: sospensione. Se l'AP si sospende con la sessione FastRPC aperta (o mentre il sensor_process la sta usando
# per partire), il sensor_process dello SLPI va in crash; con il tablet che entra ed esce dalla sospensione diventa
# un ciclo di crash che puo' bloccare la sospensione e spegnere il tablet. Ora fastrpc.ko chiude hexagonrpcd prima
# di ogni sospensione (SIGTERM dal notifier PM, poi 2,5 s di attesa); qui:
#   - dopo l'uscita si aspettano 6 s di tempo sveglio prima di ripartire (il sonno si ferma durante la sospensione),
#     cosi' non si riapre la sessione proprio mentre il sistema sta entrando in sospensione;
#   - a ogni avvio un wakelock di 12 s lascia al sensor_process il tempo di finire l'inizializzazione da sveglio.
R=/vendor/etc/hexagonrpcd-root
L=/data/vendor/gbos
mkdir -p $L
n=0
while true; do
  setprop debug.gbos.sensors waiting
  # nei primi 2 minuti si controlla spesso (la finestra prima del watchdog è di ~40 s), poi ogni 5 s
  while [ ! -e /dev/fastrpc-sdsp ]; do
    if [ $n -lt 600 ]; then sleep 0.2; n=$((n + 1)); else sleep 5; fi
  done
  setprop debug.gbos.sensors running
  echo "gbos_sensors 12000000000" > /sys/power/wake_lock 2>/dev/null
  echo "== $(date) start" >> $L/hexagonrpcd.log
  /vendor/bin/hexagonrpcd -f /dev/fastrpc-sdsp -d sdsp -s -R $R >> $L/hexagonrpcd.log 2>&1
  echo "== $(date) exit $?" >> $L/hexagonrpcd.log
  setprop debug.gbos.sensors stopped
  # log al massimo ~256 KB
  [ "$(stat -c %s $L/hexagonrpcd.log 2>/dev/null || echo 0)" -gt 262144 ] && tail -c 65536 $L/hexagonrpcd.log > $L/h.tmp && mv $L/h.tmp $L/hexagonrpcd.log
  sleep 6
done
