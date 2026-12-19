#!/vendor/bin/sh
# Avvio dei DSP (ADSP 17300000, CDSP 8300000, SLPI 2400000), per nome: l'indice remoteprocN dipende dal probe.
# 0.4.25: PRIMA i server di file per i DSP (tqftpserv, rmtfs). L'ADSP all'avvio legge file via TFTP: partito prima
# di tqftpserv (15,4 s contro 17 s) non pubblicava mai il servizio SLIMbus (QMI 769), non rispondeva a sysmon e la
# scheda audio non arrivava (si rimediava riavviando l'ADSP dopo minuti). Con tqftpserv fermo, riavviare l'ADSP
# resetta il tablet.
# 1.0.18: l'ADSP parte DA SOLO, prima di CDSP e SLPI. Ogni tanto (1-2 avvii su 7) partiva insieme agli altri, saliva
# 10 s più tardi del solito e restava bloccato: niente "SLIM SAT" (il satellite SLIMbus non si presenta), quindi il
# codec WCD934x non si accende, la scheda audio arriva solo minuti dopo (crash dell'ADSP o riavvio di
# gbos-audio-route.sh) e dopo quel riavvio i microfoni restano muti. Ora: se entro 12 s dall'accensione dell'ADSP il
# codec non si è registrato su SLIMbus (wcd934x-codec.* sotto il dispositivo slim 217:250:1:0), l'ADSP si riavvia
# subito. È sicuro: col codec mai partito non c'è SoundWire da risvegliare (vedi gbos-audio-route.sh), ed è la stessa
# condizione del riavvio di riserva di gbos-audio-route.sh, solo minuti prima. Il codec poi parte da zero, microfoni
# compresi.
log() { echo "gbos-dsp: $*" > /dev/kmsg 2>/dev/null; }
start gbos_rmtfs
start gbos_tqftpserv
i=0
while [ "$(getprop init.svc.gbos_tqftpserv)" != running ] || [ "$(getprop init.svc.gbos_rmtfs)" != running ]; do
  i=$((i + 1)); [ $i -gt 100 ] && { echo "gbos-dsp: tqftpserv/rmtfs non partiti, avvio comunque" >&2; break; }
  sleep 0.1
done
sleep 1   # tempo per registrare i servizi TFTP/RFS su qrtr

rproc() { for r in /sys/class/remoteproc/remoteproc*; do [ "$(cat $r/name)" = "$1" ] && { echo $r; return 0; }; done; return 1; }
codec_up() { ls -d /sys/bus/slimbus/devices/*/wcd934x-codec.* >/dev/null 2>&1; }
# aspetta fino a $2 decimi di secondo che il remoteproc $1 sia "running"
wait_running() {
  i=0
  while [ "$(cat $1/state)" != running ]; do i=$((i + 1)); [ $i -gt $2 ] && return 1; sleep 0.1; done
}
# aspetta fino a $1 decimi di secondo il codec su SLIMbus
wait_codec() {
  i=0
  while ! codec_up; do i=$((i + 1)); [ $i -gt $1 ] && return 1; sleep 0.1; done
}

A=$(rproc 17300000.remoteproc)
if [ -n "$A" ] && [ "$(cat $A/state)" = offline ]; then
  echo start > $A/state
  try=0
  while true; do
    if ! wait_running $A 300; then
      log "ADSP non in esecuzione dopo 30 s, avvio gli altri DSP comunque"; break
    fi
    if wait_codec 120; then
      log "ADSP pronto, codec su SLIMbus (riavvii: $try)"; break
    fi
    codec_up && break                        # arrivato proprio ora: niente riavvio
    # prudenza: riavviare l'ADSP col codec acceso può bloccare il sistema. Si riavvia solo se il dispositivo
    # slim del codec si legge (quindi "codec assente" non è un permesso negato) e la scheda audio non c'è.
    if [ ! -d /sys/bus/slimbus/devices/217:250:1:0 ] || grep -q "Xiaomi Pad 5" /proc/asound/cards 2>/dev/null; then
      log "codec non visto ma condizioni non sicure per il riavvio dell'ADSP, lascio fare a gbos-audio"; break
    fi
    [ $try -ge 2 ] && { log "codec ancora assente dopo $try riavvii dell'ADSP, lascio fare a gbos-audio"; break; }
    try=$((try + 1))
    log "ADSP bloccato (codec assente 12 s dopo l'accensione), riavvio $try"
    echo stop > $A/state; sleep 2; echo start > $A/state
  done
fi
for r in /sys/class/remoteproc/remoteproc*; do
  case "$(cat $r/name)" in
    8300000.remoteproc|2400000.remoteproc) [ "$(cat $r/state)" = offline ] && echo start > $r/state ;;
  esac
done
