#!/vendor/bin/sh
# Aggiornamento dal tablet: fa da ponte tra l'app Device helper e update_engine.
#
# L'app scrive le richieste nella sua cartella  /data/media/<utente>/Android/data/com.gbos.*/files/ota/:
#   request   righe chiave=valore: URL=https://...  SIZE=<byte>  e le intestazioni per update_engine
#             (FILE_HASH, FILE_SIZE, METADATA_HASH, METADATA_SIZE, AUTHORIZATION)
#   reboot    riavvio dopo un aggiornamento riuscito
#   reboot_now  riavvio subito (Settings for tablet > Microphone)
#   root_cmd    root facoltativo KernelSU Next: on | off (stato in root_status)
#   wfd         Trasmissione schermo (com.gbos.cast): on | off, seguito dall'ora (stato in wfd_status: on | off | wait)
#   linux_cmd   Linux: install | reinstall | start | stop | remove | display | apps | app:<id> (gbos-linux.sh)
# e legge lo stato da  status  (state=..., progress=0..100, error=...).
#
# La sicurezza non dipende da questo script: update_engine installa solo pacchetti firmati con la chiave
# del progetto (/system/etc/security/otacerts.zip). Qui si accettano solo URL https e chiavi note.
SLOT=${GBOS_SLOT:-/vendor/bin/gbos-slot}   # GBOS_SLOT: solo per le prove a mano
UEC=/system/bin/update_engine_client
CMD="/system/bin/timeout 10 /system/bin/cmd"   # senza timeout un cmd bloccato fermava tutto il servizio
TB=/system/bin   # toybox: stat e ls -Z

status() {   # status <dir> <righe...>: scrive il file di stato leggibile dall'app
  d=$1; shift
  printf '%s\n' "$@" > "$d/status.tmp"
  chown "$($TB/stat -c %u:%g "$d")" "$d/status.tmp"
  chcon "$($TB/ls -Zd "$d" | cut -d' ' -f1)" "$d/status.tmp" 2>/dev/null
  mv "$d/status.tmp" "$d/status"
}

other_slot() { [ "$(getprop ro.boot.slot_suffix)" = "_a" ] && echo b || echo a; }

apply() {   # apply <dir>
  d=$1; url=""; size=""; headers=""
  while IFS= read -r line; do
    k=${line%%=*}; v=${line#*=}
    case $k in
      URL) case $v in https://*) url=$v ;; esac ;;
      SIZE) case $v in *[!0-9]*|"") ;; *) size=$v ;; esac ;;
      FILE_HASH|FILE_SIZE|METADATA_HASH|METADATA_SIZE|AUTHORIZATION)
        headers="$headers$k=$v
" ;;
    esac
  done < "$d/request.run"
  rm -f "$d/request.run"
  if [ -z "$url" ] || [ -z "$size" ]; then status "$d" state=error "error=Invalid request"; return; fi
  since=$($TB/date +'%m-%d %H:%M:%S.000')
  status "$d" state=starting progress=0 "since=$since" "total=$size"
  $UEC --reset_status >/dev/null 2>&1
  # Root attivo: l'incrementale controlla che il boot dello slot attuale sia quello originale (altrimenti "source
  # hash mismatch" e si finisce sul pacchetto completo). Si rimette il boot senza root per la durata dell'OTA; se
  # l'OTA va a buon fine lo slot nuovo riprende il root con root_boot_check, se fallisce si rimette subito.
  root_was=
  if [ -f $RD/enabled ] && [ -f $RD/boot-stock.img ]; then
    dd if=$RD/boot-stock.img of="$(root_part)" bs=1048576 conv=fsync 2>/dev/null && root_was=1
  fi
  monitor "$d" "$since" "$size" "$url" "$headers"
  if [ -n "$root_was" ] && ! grep -q '^state=done' "$d/status" 2>/dev/null; then root_apply on; fi
}

# monitor <dir> <ora di inizio> <byte totali> <url> <intestazioni>: avvia update_engine e lo segue.
# Le callback binder di update_engine_client non arrivano a questo dominio, quindi si leggono:
#   prefs/current-bytes-downloaded       byte scaricati (avanzamento)
#   prefs/update-completed-on-boot-id    scritto quando l'aggiornamento è installato (= boot-id attuale)
#   update_engine_log/update_engine.*    "Processing Done." = finito; "Update successfully applied" = riuscito,
#                                        altrimenti l'ultimo ErrorCode::k... diverso da kSuccess
# NON si usa prefs/update-state-next-operation: update_engine lo lascia sempre (anche "-1" a riposo), e prima
# faceva credere a un aggiornamento in corso per sempre (app bloccata su "downloading").
# Se il download cade (Wi-Fi che si stacca, server lento) o resta fermo per 2 minuti, lo si riprende fino a
# 8 volte: update_engine riparte dal punto in cui era arrivato (stesso payload = stesso hash).
PREFS=/data/misc/update_engine/prefs
UELOG=/data/misc/update_engine_log
applied() { [ -f "$PREFS/update-completed-on-boot-id" ] && [ "$(cat "$PREFS/update-completed-on-boot-id")" = "$(cat "$PREFS/boot-id" 2>/dev/null)" ]; }
uelog() { ls -t "$UELOG"/update_engine.* 2>/dev/null | head -1; }
uelines() { [ -n "$1" ] && [ -f "$1" ] && wc -l < "$1" || echo 0; }
# VPN del desktop anche per l'utente 0 (#9): l'immagine ha l'utente di sistema "headless" (0), dove girano anche GMS e
# il Play Store; una VPN copre solo l'utente che la avvia (10), quindi nei Paesi dove Google è bloccato il controllo
# degli aggiornamenti di Play (token da GMS dell'utente 0) falliva. Quando compare un'interfaccia tun (una VPN), si
# aggiungono alla sua rete in netd le app dell'utente 0 (uid 10000-19999; i servizi di sistema restano fuori). Quando
# la VPN si spegne Android cancella la rete e le regole spariscono. Controllo ogni 5 s senza processi (glob della shell).
vpn_user0() {
  cur=""
  for t in /sys/class/net/tun[0-9]*; do   # tun0, tun1... (tunl0 è un tunnel di sistema)
    [ -f "$t/ifindex" ] && read -r ix < "$t/ifindex" && cur="$cur$ix "
  done
  [ "$cur" = "${last_vpn_if:-}" ] && return 0
  last_vpn_if=$cur
  [ -n "$cur" ] || return 0
  sleep 2   # la rete VPN viene registrata in ConnectivityService subito dopo l'interfaccia
  for n in $(/system/bin/dumpsys connectivity 2>/dev/null | grep "NetworkAgentInfo{" | grep "VPN CONNECTED" | \
             sed -n 's/.*network{\([0-9]*\)}.*/\1/p' | sort -u); do
    /system/bin/ndc network users add "$n" 10000-19999 >/dev/null 2>&1
  done
}

monitor() {
  d=$1; since=$2; total=$3; url=$4; headers=$5; tries=0

while true; do
    log=$(uelog); start=$(uelines "$log")
    if ! $UEC --update --payload="$url" --offset=0 --size="$total" --headers="$headers" >/dev/null 2>&1; then
      status "$d" state=error "error=update_engine refused the update"; return
    fi
    last=-1; still=0; result=""
    while true; do
      sleep 1
      if applied; then result=ok; break; fi
      l=$(uelog)
      if [ "$l" != "$log" ]; then log=$l; start=0; fi      # update_engine riavviato: nuovo file di log
      new=$(tail -n +$((start + 1)) "$log" 2>/dev/null)
      case $new in
        *"Update successfully applied"*) result=ok; break ;;
        *"Processing Done."*)
          result=$(printf '%s\n' "$new" | grep -o 'ErrorCode::k[A-Za-z]*' | grep -v kSuccess | tail -1)
          result=${result:-failed}; break ;;
      esac
      cur=$(cat "$PREFS/current-bytes-downloaded" 2>/dev/null); cur=${cur:-0}
      if [ "$cur" = "$last" ]; then still=$((still + 1)); else still=0; last=$cur; fi
      p=$(awk -v c="$cur" -v t="$total" 'BEGIN { if (t > 0) printf "%d", c * 100 / t; else print 0 }')
      if [ "$p" -ge 100 ]; then
        status "$d" state=verifying progress=100 "total=$total" "since=$since"
        [ $still -ge 1800 ] && { result=timeout; break; }   # verifica/installazione ferma da 30 minuti
      else
        status "$d" state=downloading "progress=$p" "downloaded=$cur" "total=$total" "since=$since" "retries=$tries"
        [ $still -ge 120 ] && { result=stalled; break; }    # nessun byte nuovo da 2 minuti
      fi
    done
    if [ "$result" = ok ]; then
      # gbos-slot si rifiuta (senza toccare niente) se la GPT di riserva è diversa dalla primaria, se dai flag
      # di boot_a/boot_b non si capisce lo slot attivo o se il LUN di avvio non si legge: il motivo va nel log
      # (/data/vendor/gbos-slot.log) e, in breve, nel messaggio dell'app
      if $SLOT set-active "$(other_slot)" >/data/vendor/gbos-slot.log 2>&1; then status "$d" state=done progress=100
      else
        $SLOT show >> /data/vendor/gbos-slot.log 2>&1
        case $(cat /data/vendor/gbos-slot.log) in
          *"GPT di riserva"*) why="backup partition table differs" ;;
          *"slot attuale non chiaro"*) why="active slot unclear" ;;
          *"LUN di avvio"*) why="boot LUN not readable" ;;
          *) why="slot switch failed" ;;
        esac
        status "$d" state=error "error=Could not select the new slot ($why). Install with the installer"
      fi
      return
    fi
    $UEC --cancel >/dev/null 2>&1
    case $result in
      stalled|ErrorCode::kDownloadTransferError|failed)
        tries=$((tries + 1))
        if [ $tries -le 8 ]; then
          status "$d" state=downloading "progress=$p" "downloaded=$cur" "total=$total" "since=$since" "retries=$tries"
          sleep 10; continue
        fi
        status "$d" state=error "error=The download keeps stopping: check the Wi-Fi connection and try again" ;;
      *) status "$d" state=error "error=The installation failed (${result#ErrorCode::k})" ;;
    esac
    return
  done
}

# all'avvio: un aggiornamento ancora in corso si riprende; "done" resta solo se l'aggiornamento è stato
# installato in questo avvio (si aspetta il riavvio), altrimenti è lo stato vecchio di prima del riavvio
for d in /data/media/*/Android/data/com.gbos.*/files/ota; do
  [ -f "$d/status" ] || continue
  case $(grep '^state=' "$d/status") in
    state=starting|state=downloading|state=verifying)
      # aggiornamento interrotto dal riavvio (o da un flash via fastboot): update_engine non lo riprende da solo,
      # quindi lo si annulla e l'app ripropone l'aggiornamento (prima restava bloccata su "downloading")
      $UEC --cancel >/dev/null 2>&1; $UEC --reset_status >/dev/null 2>&1
      rm -f "$d/status" "$d/request" "$d/request.run" ;;
    state=done) applied || rm -f "$d/status" ;;
    *) rm -f "$d/status" ;;
  esac
done
# Terminale Linux: dopo un riavvio Debian non è montato né avviato (lo riavvia l'app quando serve)
[ -x /vendor/bin/gbos-linux.sh ] && /vendor/bin/gbos-linux.sh boot >/dev/null 2>&1
# Cover della tastiera: Googlebook (DesktopDeviceStateProvider) mette il dispositivo nello stato CLOSED quando la
# cover è chiusa, e CLOSED fa sempre dormire lo schermo. Con "Lock when the cover is closed" spento
# (Settings.Global.lid_behavior = 0) si tiene forzato lo stato OPEN (id 2); acceso: decide Googlebook.
lid_apply() {   # lid_apply 0|1
  if [ "$1" = 1 ]; then $CMD device_state state reset </dev/null >/dev/null 2>&1
  else $CMD device_state state 2 </dev/null >/dev/null 2>&1; fi
}
# Modalità di consumo da "Settings for tablet" (files/ota/power_mode: performance | normal | saver).
# Il power HAL di mica chiede il governor "walt", che il nostro kernel non ha: la CPU restava in "performance"
# (sempre alla frequenza massima, batteria a picco). Qui si applica la modalità scelta (predefinita: normal =
# schedutil) e la si ripristina se qualcuno la cambia (power HAL, libperfmgr).
CPUF=/sys/devices/system/cpu/cpufreq
cap_for() {   # cap_for <policy>: frequenza massima in "saver" (la più alta disponibile entro il limite)
  case ${1##*policy} in 0) lim=1209600 ;; 4) lim=1401600 ;; *) lim=1497600 ;; esac
  awk -v l=$lim '{ m = 0; for (i = 1; i <= NF; i++) if ($i <= l && $i > m) m = $i; print (m ? m : $1) }' "$1/scaling_available_frequencies"
}
power_enforce() {   # power_enforce <modo>
  for pol in $CPUF/policy*; do
    case $1 in
      performance) gov=performance; rd "$pol/cpuinfo_max_freq"; max=$R ;;
      saver) gov=schedutil; max=$(cap_for "$pol") ;;
      *) gov=schedutil; rd "$pol/cpuinfo_max_freq"; max=$R ;;
    esac
    rd "$pol/scaling_governor"; [ "$R" = "$gov" ] || echo "$gov" > "$pol/scaling_governor"
    rd "$pol/scaling_max_freq"; [ "$R" = "$max" ] || echo "$max" > "$pol/scaling_max_freq"
  done
  # spinta all'app in primo piano (come il power HAL dei Pixel): con schedutil e senza "touch boost" la CPU
  # saliva troppo tardi e le animazioni non tenevano i 120 Hz. Percentuale minima della capacità.
  case $1 in normal) uc=20 ;; *) uc=0 ;; esac
  u=/dev/cpuctl/top-app/cpu.uclamp.min
  [ -f $u ] && [ "$(awk '{ printf "%d", $1 }' $u)" != "$uc" ] && echo "$uc" > $u 2>/dev/null
  return 0
}
lid_done=0
# Filtri colore (Luce notturna, correzione e inversione colori, attenuazione extra): drm_hwcomposer applica la matrice
# sul display (CTM della CRTC), ma con i livelli che passano fra composizione GPU e overlay lo schermo alternava
# colori normali e filtrati (6/12). Con un filtro attivo si compone tutto in GPU (SurfaceFlinger 1008 = niente
# overlay hardware), dove la matrice resta stabile; senza filtri si torna agli overlay.
cm_check() {
  s=$($CMD settings list --user current secure </dev/null 2>/dev/null) || return 0
  case $s in
    *night_display_activated=1*|*accessibility_display_daltonizer_enabled=1*|\
    *accessibility_display_inversion_enabled=1*|*reduce_bright_colors_activated=1*) w=1 ;;
    *) w=0 ;;
  esac
  sf=$(pidof surfaceflinger)   # SurfaceFlinger riavviato: l'impostazione 1008 si perde, va rimandata
  [ "$w" = "${last_cm:-}" ] && [ "$sf" = "${last_sf:-}" ] && return 0
  /system/bin/service call SurfaceFlinger 1008 i32 "$w" </dev/null >/dev/null 2>&1 && last_cm=$w && last_sf=$sf
}
# Standby leggero (Settings for tablet, files/ota/light_standby; dalla 1.0.16 SPENTO se manca, prima attivo): un wakelock del kernel impedisce
# la sospensione profonda (s2idle). Schermo spento, Doze e modalità di consumo restano; il kernel non entra mai nel
# percorso di sospensione dove il SoC si resettava (0.4.2x). Su questo tablet s2idle arriva solo agli stati
# superficiali, quindi la batteria a schermo spento cambia poco.
light_standby() {
  case $1 in
    1) echo gbos_light_standby > /sys/power/wake_lock 2>/dev/null ;;
    0) echo gbos_light_standby > /sys/power/wake_unlock 2>/dev/null ;;
  esac
}
# Root facoltativo (KernelSU Next, Settings for tablet > Sistema): l'app scrive root_cmd = on | off, gbos-ota risponde
# in root_status = on | off | reboot (vale dal prossimo riavvio) | error | unavailable.
# boot-root.img (vendor) = boot.img della stessa versione con ksuinit + kernelsu.ko nel ramdisk (make_boot_root.py).
# $RD/enabled = root scelto; $RD/boot-stock.img = boot senza root dello slot attuale (per toglierlo).
# Dopo un OTA lo slot nuovo parte col boot senza root: root_boot_check riscrive boot-root.img del vendor nuovo.
RB=/vendor/etc/gbos-root/boot-root.img; RD=/data/gbos-root
root_part() { echo "/dev/block/by-name/boot$(getprop ro.boot.slot_suffix)"; }
root_state() {   # stato in $RS (senza $(...): una subshell al secondo in meno)
  [ -f $RB ] || { RS=unavailable; return; }
  if [ -f $RD/enabled ]; then [ -d /sys/module/kernelsu ] && RS=on || RS=reboot
  else [ -d /sys/module/kernelsu ] && RS=reboot || RS=off; fi
}
# schermo acceso? (letto senza processi; se il file manca si considera acceso)
scr_on() { _s=; read -r _s < /sys/class/drm/card0-DSI-1/dpms 2>/dev/null; [ "$_s" != Off ]; }
root_apply() {   # $1 = on | off
  P=$(root_part); [ -b "$P" ] && [ -f $RB ] || return 1
  case $1 in
    on)
      mkdir -p $RD && chmod 700 $RD
      sz=$($TB/stat -c %s $RB)
      cur=$(head -c "$sz" "$P" | sha256sum | cut -d' ' -f1); new=$(sha256sum < $RB | cut -d' ' -f1)
      if [ "$cur" != "$new" ]; then
        dd if="$P" of=$RD/boot-stock.img.tmp bs=1048576 2>/dev/null && mv $RD/boot-stock.img.tmp $RD/boot-stock.img || return 1
        dd if=$RB of="$P" bs=1048576 conv=fsync 2>/dev/null || return 1
      fi
      touch $RD/enabled ;;
    off)
      [ -f $RD/boot-stock.img ] || return 1
      dd if=$RD/boot-stock.img of="$P" bs=1048576 conv=fsync 2>/dev/null || return 1
      rm -f $RD/enabled ;;
  esac
  sync
}
root_boot_check() {   # una volta per avvio: root scelto ma il boot dello slot attuale è senza (dopo un OTA)
  [ -f $RD/enabled ] && [ -f $RB ] && [ ! -d /sys/module/kernelsu ] || return 0
  root_apply on && echo "gbos-ota: root riapplicato su $(root_part), serve un riavvio" >&2
}
# Impostazioni rapide: il riquadro "Rotazione automatica" di Google non fa nulla sul Pad 5 (la rotazione arriva dal DSP
# dei sensori tramite gbos-ssc): al suo posto quello del Device helper, più la torcia. Una volta per utente; SystemUI
# riscrive sysui_qs_tiles scritto da fuori, quindi si passa da "cmd statusbar set-tiles".
qs_tiles() {
  qu=$($CMD activity get-current-user </dev/null 2>/dev/null)
  case $qu in ""|*[!0-9]*) return 0 ;; esac
  [ -f /data/vendor/gbos/qs-tiles-1-$qu ] && return 0
  [ "$($CMD settings get --user "$qu" secure user_setup_complete </dev/null 2>/dev/null)" = 1 ] || return 0
  qr='custom(com.gbos.devicehelper/com.gbos.penstatus.AutoRotateTile)'
  qt='custom(com.gbos.devicehelper/com.gbos.penstatus.TorchTile)'
  qc=$($CMD settings get --user "$qu" secure sysui_qs_tiles </dev/null 2>/dev/null)
  case $qc in
    ""|null) qn="wifi,bt,dnd,dark,$qr,$qt,cast,screenrecord,ime,mictoggle,cameratoggle" ;;
    *) qn=$(echo "$qc" | awk -F, -v R="$qr" -v T="$qt" '{
         n = 0; for (i = 1; i <= NF; i++) { t = $i; if (t == "rotation") t = R; if (t == "" || seen[t]++) continue; o[++n] = t }
         hr = seen[R] > 0; ht = seen[T] > 0; s = ""
         for (i = 1; i <= n; i++) { s = s (s == "" ? "" : ",") o[i]; if (o[i] == R && !ht) { s = s "," T; ht = 1 } }
         if (!hr) s = s "," R; if (!ht) s = s "," T; print s }') ;;
  esac
  [ -n "$qn" ] && [ "$qn" != "$qc" ] && $CMD statusbar set-tiles "$qn" </dev/null >/dev/null 2>&1
  mkdir -p /data/vendor/gbos; touch /data/vendor/gbos/qs-tiles-1-$qu
}

# 1.5: il riquadro "Trasmetti" di sistema non fa più niente (Android 16 senza Miracast): al suo posto quello di
# Trasmissione schermo (com.gbos.cast), una volta per utente; se non c'era, aggiunto in fondo.
cast_tile() {
  qu=$($CMD activity get-current-user </dev/null 2>/dev/null)
  case $qu in ""|*[!0-9]*) return 0 ;; esac
  [ -f /data/vendor/gbos/qs-cast-1-$qu ] && return 0
  [ "$($CMD settings get --user "$qu" secure user_setup_complete </dev/null 2>/dev/null)" = 1 ] || return 0
  [ -f /data/vendor/gbos/qs-tiles-1-$qu ] || return 0   # prima la lista predefinita di qs_tiles
  ct='custom(com.gbos.cast/com.gbos.cast.CastTile)'
  qc=$($CMD settings get --user "$qu" secure sysui_qs_tiles </dev/null 2>/dev/null)
  case $qc in ""|null) return 0 ;; esac
  qn=$(echo "$qc" | awk -F, -v C="$ct" '{
       s = ""; h = 0; for (i = 1; i <= NF; i++) { t = $i; if (t == "cast") t = C; if (t == "" || seen[t]++) continue
         if (t == C) h = 1; s = s (s == "" ? "" : ",") t }
       if (!h) s = s "," C; print s }')
  [ -n "$qn" ] && [ "$qn" != "$qc" ] && $CMD statusbar set-tiles "$qn" </dev/null >/dev/null 2>&1
  mkdir -p /data/vendor/gbos; touch /data/vendor/gbos/qs-cast-1-$qu
}

# Terminale di Google (VmTerminalApp, nell'APEX della virtualizzazione): sul Pad 5 non può partire (niente
# virtualizzazione) e c'è il nostro Terminale Linux. Disattivato una volta per utente, dopo il setup.
gterm_off() {
  qu=$($CMD activity get-current-user </dev/null 2>/dev/null)
  case $qu in ""|*[!0-9]*) return 0 ;; esac
  [ -f /data/vendor/gbos/gterm-off-$qu ] && return 0
  [ "$($CMD settings get --user "$qu" secure user_setup_complete </dev/null 2>/dev/null)" = 1 ] || return 0
  $CMD package disable --user "$qu" com.android.virtualization.terminal </dev/null >/dev/null 2>&1
  mkdir -p /data/vendor/gbos; touch /data/vendor/gbos/gterm-off-$qu
}
# Trasmissione schermo (app com.gbos.cast, Miracast): wpa_supplicant si presenta come sorgente Wi-Fi Display
# (elemento WFD: sorgente, sessione disponibile, RTSP 7236, 50 Mbit/s). Android lo lascia impostare solo al sistema
# (CONFIGURE_WIFI_DISPLAY). wifi_display si accende solo col Wi-Fi Direct attivo (p2p-dev, cioè mentre l'app cerca
# gli schermi): finché non riesce si riprova a ogni giro ("wait"), poi un controllo ogni 5 s (col Wi-Fi spento e
# riacceso wpa_supplicant riparte senza).
WPA="/vendor/bin/wpa_cli -p /data/vendor/wifi/wpa/sockets -i wlan0"
WFD_IE=000600101c440032
WPAP="/vendor/bin/wpa_cli -p /data/vendor/wifi/wpa/sockets -i p2p-dev-wlan0"
wfd_apply() {   # wfd_apply on|off -> $WS = on | off | wait
  if [ "$1" = on ]; then
    WS=wait
    # gruppo Wi-Fi Direct su un'interfaccia sua (p2p-wlan0-0): con 1 (overlay originale) finiva su wlan0, Android
    # riconnetteva il Wi-Fi di casa sopra e la connessione con la TV falliva (13/12, Samsung). Anche nell'overlay (1.5).
    [ "$($WPAP GET p2p_no_group_iface 2>/dev/null)" = 0 ] || { $WPAP SET p2p_no_group_iface 0; $WPA SET p2p_no_group_iface 0; } >/dev/null 2>&1
    [ "$($WPA GET wifi_display 2>/dev/null)" = 1 ] && [ "$($WPA WFD_SUBELEM_GET 0 2>/dev/null)" = $WFD_IE ] && { WS=on; return 0; }
    $WPA WFD_SUBELEM_SET 0 $WFD_IE >/dev/null 2>&1
    [ "$($WPA SET wifi_display 1 2>/dev/null)" = OK ] && WS=on
  else
    $WPA SET wifi_display 0 >/dev/null 2>&1; WS=off
  fi
  return 0
}
put() {   # put <dir> <file> <valore>: file di stato per l'app (proprietario e contesto della cartella)
  echo "$3" > "$1/$2.tmp"; chown "$($TB/stat -c %u:%g "$1")" "$1/$2.tmp"
  chcon "$($TB/ls -Zd "$1" | cut -d' ' -f1)" "$1/$2.tmp" 2>/dev/null; mv "$1/$2.tmp" "$1/$2"
}
# lettura di un file senza processi (cat ogni secondo teneva sveglia la CPU): rd <file> -> $R ("" se manca)
rd() { R=; [ -f "$1" ] && read -r R < "$1"; return 0; }
booted() { [ "${booted_ok:-}" = 1 ] && return 0; [ "$(getprop sys.boot_completed)" = 1 ] && booted_ok=1; }
gver=$(getprop ro.vendor.gbos.version)
# 1.0.16: predefinito spento (sospensione profonda s2idle, dopo la correzione del display 0065). All'avvio niente
# wakelock: chi ha scelto "1" lo riceve appena la memoria utente è pronta (pochi secondi, a schermo acceso).
light_standby 0
last_ls=0
while true; do
  mode=normal
  want_ls=0
  want_wfd=off
  if [ $lid_done = 0 ] && booted; then
    lb=$($CMD settings get global lid_behavior </dev/null 2>/dev/null)
    lid_apply "${lb:-0}" && lid_done=1
  fi
  for d in /data/media/*/Android/data/com.gbos.*/files/ota; do
    [ -d "$d" ] || continue
    # "Lock when the cover is closed" cambiato in Settings for tablet: lid = 0 oppure 1
    if [ -f "$d/lid" ]; then
      lv=$(cat "$d/lid"); rm -f "$d/lid"
      case $lv in 0|1) lid_apply "$lv" ;; esac
    fi
    # frequenza dello schermo da "Settings for tablet": refresh = 120 | 60 (tenuto; applicato quando cambia)
    rd "$d/refresh"; rr=$R
    case $rr in 60|120)
      if [ "$rr" != "${last_rr:-}" ] && booted; then
        $CMD settings put system peak_refresh_rate "$rr.0" </dev/null >/dev/null 2>&1
        $CMD settings put system min_refresh_rate 0.0 </dev/null >/dev/null 2>&1 && last_rr=$rr
      fi ;;
    esac
    rd "$d/light_standby"; [ "$R" = 1 ] && want_ls=1
    # Trasmissione schermo: wfd = "on <ora>" | "off <ora>"; stato del giro prima in wfd_status
    if [ -f "$d/wfd" ]; then
      rd "$d/wfd"; [ "${R%% *}" = on ] && want_wfd=on
      rd "$d/wfd_status"; [ "$R" != "${last_wfd:-off}" ] && put "$d" wfd_status "${last_wfd:-off}"
    fi
    rd "$d/power_mode"; pm=$R
    case $pm in performance|normal|saver) mode=$pm ;; esac
    # versione installata per l'app (le app non possono leggere ro.vendor.gbos.version)
    v=$gver; rd "$d/version"
    if [ -n "$v" ] && [ "$R" != "$v" ]; then
      echo "$v" > "$d/version.tmp"; chown "$($TB/stat -c %u:%g "$d")" "$d/version.tmp"
      chcon "$($TB/ls -Zd "$d" | cut -d' ' -f1)" "$d/version.tmp" 2>/dev/null; mv "$d/version.tmp" "$d/version"
    fi
    # funzioni di questi script che l'app può usare (es. "store": app store Linux dopo il setup)
    if [ ! -f "$d/linux_features" ]; then
      echo "store" > "$d/linux_features.tmp"; chown "$($TB/stat -c %u:%g "$d")" "$d/linux_features.tmp"
      chcon "$($TB/ls -Zd "$d" | cut -d' ' -f1)" "$d/linux_features.tmp" 2>/dev/null; mv "$d/linux_features.tmp" "$d/linux_features"
    fi
    # "pronto per il riavvio" rimasto da prima del riavvio (all'avvio la memoria utente non era ancora pronta)
    if [ -z "${status_checked:-}" ]; then
      grep -q '^state=done' "$d/status" 2>/dev/null && ! applied && rm -f "$d/status"
      status_checked=1   # serve una volta sola, appena la memoria utente è pronta
    fi
    # aggiornamento OTA in un processo a parte: mentre scarica (anche mezz'ora) il ciclo continua a servire le altre
    # richieste (app Linux, impostazioni). Prima il download bloccava tutto: le app Linux non si aprivano (6/12).
    # Uno alla volta (ota_pid); la richiesta passa a request.run così il giro dopo non la riprende.
    if [ -f "$d/request" ] && ! { [ -n "${ota_pid:-}" ] && kill -0 "$ota_pid" 2>/dev/null; }; then
      mv -f "$d/request" "$d/request.run"
      ( apply "$d" ) </dev/null >/dev/null 2>&1 &
      ota_pid=$!
    fi
    # dimensione dello schermo da "Settings for tablet": density = numero (dpi) oppure "reset"
    if [ -f "$d/density" ]; then
      dv=$(cat "$d/density"); rm -f "$d/density"
      case $dv in
        reset) $CMD window density reset </dev/null >/dev/null 2>&1 ;;
        *[!0-9]*|"") ;;
        *) [ "$dv" -ge 120 ] && [ "$dv" -le 480 ] && $CMD window density "$dv" </dev/null >/dev/null 2>&1 ;;
      esac
    fi
    # Terminale Linux (Device helper): linux_cmd = install | start | stop | remove | store (app store), eseguito da gbos-linux in background;
    # install usa l'archivio scaricato e verificato dall'app (files/linux/debian.tar.gz, poi cancellato)
    if [ -f "$d/linux_cmd" ]; then
      lc=$(cat "$d/linux_cmd"); rm -f "$d/linux_cmd"
      case $lc in
        install) (GBOS_APPDIR=$d setsid /vendor/bin/gbos-linux.sh install "${d%/ota}/linux/debian.tar.gz" </dev/null >/dev/null 2>&1 &) ;;
        reinstall) (GBOS_APPDIR=$d setsid /vendor/bin/gbos-linux.sh reinstall "${d%/ota}/linux/debian.tar.gz" </dev/null >/dev/null 2>&1 &) ;;
        start|stop|remove|display|apps|store) (GBOS_APPDIR=$d setsid /vendor/bin/gbos-linux.sh "$lc" </dev/null >/dev/null 2>&1 &) ;;
        app:*) id=${lc#app:}
           case $id in ""|*[!A-Za-z0-9._-]*) ;;
             *) (GBOS_APPDIR=$d setsid /vendor/bin/gbos-linux.sh app "$id" </dev/null >/dev/null 2>&1 &) ;;
           esac ;;
      esac
    fi
    # tema delle app Linux come Android (Device helper: dark | light)
    if [ -f "$d/linux_theme" ]; then
      lt=$(cat "$d/linux_theme"); rm -f "$d/linux_theme"
      case $lt in dark|light) (GBOS_APPDIR=$d setsid /vendor/bin/gbos-linux.sh theme "$lt" </dev/null >/dev/null 2>&1 &) ;; esac
    fi
    # Linux avviato: DNS della rete attuale (le reti universitarie bloccano i DNS pubblici; il Wi-Fi può arrivare
    # dopo l'avvio di Linux o cambiare)
    dnst=$(( ${dnst:-0} + 1 ))
    if [ $dnst -ge 30 ] && [ -f /data/gbos-linux/ttyd.pid ] && [ -x /vendor/bin/gbos-linux.sh ]; then
      dnst=0; /vendor/bin/gbos-linux.sh dns >/dev/null 2>&1
    fi
    # app Linux installate o rimosse (apt): catalogo per il launcher rifatto
    # app Flatpak (Flathub) installate o rimosse: le cartelle esportate cambiano -> catalogo da rifare
    # (ogni 5 secondi, con il test -nt della shell: niente processi)
    if [ "${tick:-0}" = 0 ]; then
      for fx in /data/gbos-linux/debian/home/droid/.local/share/flatpak/exports/share/applications \
                /data/gbos-linux/debian/var/lib/flatpak/exports/share/applications; do
        if [ -d "$fx" ] && [ "$fx" -nt /data/gbos-linux/debian/var/lib/gbos/catalog-stamp ]; then
          touch /data/gbos-linux/debian/var/lib/gbos/catalog-dirty
        fi
      done
    fi
    if [ -f /data/gbos-linux/debian/var/lib/gbos/catalog-dirty ] && [ -x /vendor/bin/gbos-linux.sh ] && \
       ! pgrep -f "gbos-linux.sh apps" >/dev/null 2>&1; then
      (GBOS_APPDIR=$d setsid /vendor/bin/gbos-linux.sh apps </dev/null >/dev/null 2>&1 &)
    fi
    # root facoltativo (Settings for tablet > Sistema): root_cmd = on | off, stato in root_status
    if [ -f "$d/root_cmd" ]; then
      rc=$(cat "$d/root_cmd"); rm -f "$d/root_cmd"
      case $rc in on|off) root_err=; root_apply "$rc" || root_err=1 ;; esac
    fi
    root_state; rs=$RS; [ -n "${root_err:-}" ] && rs=error
    rd "$d/root_status"
    if [ "$R" != "$rs" ]; then
      echo "$rs" > "$d/root_status.tmp"; chown "$($TB/stat -c %u:%g "$d")" "$d/root_status.tmp"
      chcon "$($TB/ls -Zd "$d" | cut -d' ' -f1)" "$d/root_status.tmp" 2>/dev/null; mv "$d/root_status.tmp" "$d/root_status"
    fi
    # riavvio chiesto da "Settings for tablet" (microfono non disponibile in questo avvio)
    if [ -f "$d/reboot_now" ]; then
      rm -f "$d/reboot_now"
      setprop sys.powerctl reboot
    fi
    if [ -f "$d/reboot" ]; then
      rm -f "$d/reboot"
      grep -q '^state=done' "$d/status" 2>/dev/null && setprop sys.powerctl reboot
    fi
  done
  if [ "$want_ls" != "$last_ls" ]; then light_standby "$want_ls"; last_ls=$want_ls; fi
  if [ "$want_wfd" = on ]; then
    if [ "${last_wfd:-off}" != on ] || [ "${tick:-0}" = 0 ]; then wfd_apply on; last_wfd=$WS; fi
  elif [ "${last_wfd:-off}" != off ]; then
    wfd_apply off; last_wfd=off
  fi
  # ogni 5 secondi (o subito se la modalità cambia): pochi processi in più a schermo acceso
  tick=$(( (${tick:-0} + 1) % 5 ))
  qtick=$(( (${qtick:-0} + 1) % 60 ))      # ogni minuto, finché non è fatto per l'utente attuale
  [ $qtick = 1 ] && booted && { qs_tiles; cast_tile; gterm_off; }
  [ $tick = 0 ] && vpn_user0
  # 1.0.16: a schermo spento niente filtri colore (cmd settings + pidof svegliavano anche system_server) né
  # controllo periodico del governor, e un giro ogni 5 s invece che ogni secondo
  son=1; scr_on || son=0
  [ $son = 1 ] && [ $(( tick % 2 )) = 0 ] && booted && cm_check   # filtri colore: ogni ~2 secondi
  [ -z "${root_checked:-}" ] && booted && { root_boot_check; root_checked=1; }
  if [ "$mode" != "${last_mode:-}" ] || { [ $tick = 0 ] && [ $son = 1 ]; }; then
    booted && power_enforce "$mode" && last_mode=$mode
  fi
  if [ $son = 1 ]; then sleep 1; else sleep 5; fi
done
