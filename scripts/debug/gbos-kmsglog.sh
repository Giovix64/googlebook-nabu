#!/vendor/bin/sh
# gbos-kmsglog: log del kernel di ogni avvio in /data/vendor/gbos-kmsg/kmsg-<data>.log, scritto su disco ogni 30-120 s.
# Dopo un riavvio improvviso il file dell'avvio precedente contiene tutto fino a ~30-120 s prima (pstore spesso è vuoto).
# Solo il file del log (sync -d): il sync globale ogni 2 s svegliava la memoria per tutti i file system (batteria).
# Tiene gli ultimi 7 avvii.
D=/data/vendor/gbos-kmsg
mkdir -p $D
# numero progressivo dell'avvio: l'ora all'avvio è spesso 1970 o sbagliata di settimane, quindi né il nome con la data
# né l'ora di modifica (ls -t) dicono quale log è il più recente (si cancellava proprio quello del crash)
N=$(( $(cat $D/seq 2>/dev/null || echo 0) + 1 )); echo $N > $D/seq
ls $D/kmsg-*.log 2>/dev/null | while read f; do
  n=${f##*/kmsg-}; n=${n%%-*}
  case $n in *[!0-9]*|"") rm -f "$f" "${f%.log}.pstore-prev.txt";;		# vecchi nomi senza numero
  *) [ $n -le $((N - 7)) ] && rm -f "$f" "${f%.log}.pstore-prev.txt";; esac
done
# nome unico per avvio: numero + data + boot_id
F=$D/kmsg-$(printf %05d $N)-$(date +%Y%m%d-%H%M%S)-$(cut -c1-8 /proc/sys/kernel/random/boot_id).log
# pstore dell'avvio precedente, se c'è (panico del kernel)
[ -f /sys/fs/pstore/console-ramoops-0 ] && cp /sys/fs/pstore/console-ramoops-0 "${F%.log}.pstore-prev.txt"
# 1.0.16: senza gli avvisi SELinux (decine al secondo, quasi tutti degli script gbos in permissive) e con
# scrittura su disco ogni 30 s a schermo acceso, 120 s a schermo spento (la memoria UFS può riposare)
dmesg -w 2>&1 | /system/bin/awk '!/ avc: +denied/ { print; fflush() }' > "$F" &
# schermo acceso? (letto senza processi; se il file manca si considera acceso)
scr_on() { _s=; read -r _s < /sys/class/drm/card0-DSI-1/dpms 2>/dev/null; [ "$_s" != Off ]; }
# busybox di gbos: il sync di toybox non accetta file
while true; do
  if scr_on; then sleep 30; else sleep 120; fi
  /vendor/bin/gbos/busybox sync -d "$F" 2>/dev/null || sync
done
