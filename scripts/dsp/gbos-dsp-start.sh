#!/vendor/bin/sh
# Avvio dei DSP (ADSP 17300000, CDSP 8300000, SLPI 2400000), per nome: l'indice remoteprocN dipende dal probe.
# 0.4.25: PRIMA i server di file per i DSP (tqftpserv, rmtfs). L'ADSP all'avvio legge file via TFTP: partito prima
# di tqftpserv (15,4 s contro 17 s) non pubblicava mai il servizio SLIMbus (QMI 769), non rispondeva a sysmon e la
# scheda audio non arrivava (si rimediava riavviando l'ADSP dopo minuti). Con tqftpserv fermo, riavviare l'ADSP
# resetta il tablet.
start gbos_rmtfs
start gbos_tqftpserv
i=0
while [ "$(getprop init.svc.gbos_tqftpserv)" != running ] || [ "$(getprop init.svc.gbos_rmtfs)" != running ]; do
  i=$((i + 1)); [ $i -gt 100 ] && { echo "gbos-dsp: tqftpserv/rmtfs non partiti, avvio comunque" >&2; break; }
  sleep 0.1
done
sleep 1   # tempo per registrare i servizi TFTP/RFS su qrtr
for r in /sys/class/remoteproc/remoteproc*; do
  case "$(cat $r/name)" in
    17300000.remoteproc|8300000.remoteproc|2400000.remoteproc) [ "$(cat $r/state)" = offline ] && echo start > $r/state ;;
  esac
done
