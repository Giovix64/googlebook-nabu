#!/vendor/bin/sh
# Instradamento audio del Xiaomi Pad 5 (scheda "Xiaomi Pad 5", sm8150 q6/APR) per l'HAL audio
# (scheda 0, PCM 0 = MultiMedia1):
#   MultiMedia1 -> QUAT_TDM_RX_0 -> 4 amplificatori CS35L41 (BR, TR, BL, TL) con DSP di protezione
#   (firmware cirrus/cs35l41-dsp1-spk-prot.wmfw/.bin dalla ROM Xiaomi).
# Uso: gbos-audio-route.sh [on|off|watch]
#   watch: servizio sempre attivo. La scheda può arrivare minuti dopo l'avvio (SLIMbus/ADSP) o sparire e
#   tornare (riavvio dell'ADSP): ogni volta che c'è la scheda con l'uscita spenta, ricollega gli altoparlanti.
M=/vendor/bin/tinymix
C=0
set_ctl() { $M -D $C set "$1" "$2" >/dev/null 2>&1 || echo "gbos-audio: controllo non impostato: $1 = $2" >&2; }

# aspetta la scheda (ADSP avviato da gbos-dsp-start.sh, poi probe di q6 e amplificatori)
wait_card() {
  i=0
  while ! grep -q "Xiaomi Pad 5" /proc/asound/cards 2>/dev/null; do
    i=$((i + 1)); [ $i -gt "$1" ] && return 1
    sleep 1
  done
}
if [ "$1" = watch ]; then
  # schermo acceso? (letto senza processi; se il file manca si considera acceso)
  scr_on() { _s=; read -r _s < /sys/class/drm/card0-DSI-1/dpms 2>/dev/null; [ "$_s" != Off ]; }
  # NIENTE riavvio dell'ADSP a ogni avvio (era nella 0.4.17): se il codec WCD9340 ha già cominciato ad accendersi,
  # fermare l'ADSP risveglia SoundWire, il cui clock si comanda via SLIMbus; SLIMbus è proprio in riavvio
  # ("HW wakeup attempt during SSR") e la scrittura resta appesa tenendo il lock globale dei clock del kernel:
  # si bloccano UFS (/data), GPU, CPU e l'avvio non finisce più. Solo il riavvio di riserva qui sotto, quando la
  # scheda manca (codec mai acceso, quindi niente SoundWire da risvegliare).
  restarted=0; t=0
  while true; do
    if grep -q "Xiaomi Pad 5" /proc/asound/cards 2>/dev/null; then
      if ! $M -D $C get "QUAT_TDM_RX_0 Audio Mixer MultiMedia1" 2>/dev/null | grep -q On; then
        sleep 3                                   # lascia finire il probe di q6 e degli amplificatori
        if "$0" on; then
          echo "gbos-audio: altoparlanti collegati" >&2
          # l'HAL audio e audioserver partono prima della scheda (che arriva ~3 minuti dopo l'avvio) e non
          # riprovano: senza riavvio le app (YouTube...) restano mute. La scheda è appena arrivata, quindi
          # nessuno sta usando l'audio e il riavvio è sicuro.
          stop audioserver; stop vendor.audio-hal-aidl; sleep 1
          start vendor.audio-hal-aidl; sleep 1; start audioserver
          echo "gbos-audio: servizio audio di Android riavviato" >&2
        fi
      fi
    elif [ $restarted -lt 2 ] && [ $t -ge $((180 + restarted * 120)) ]; then
      # 0.4.21: con slim-qcom-ngd-ctrl corretto (attesa dell'ADSP fino a 30 s) la scheda arriva da sola; un
      # riavvio dell'ADSP mentre il codec si accende lasciava SLIMbus a metà (blocchi, reset in sospensione).
      # Solo come ultima risorsa: dopo 3 minuti senza scheda, al massimo 2 volte.
      # scheda non arrivata: il controller SLIMbus ha interrogato l'ADSP troppo presto (QMI -110) e non riprova.
      # Riavviare l'ADSP la fa comparire in pochi secondi (provato: 2 s); prima si faceva una volta sola a 2 minuti
      # e se andava male l'audio restava assente fino al riavvio del tablet. Ora dopo 60 s e poi ogni 45 s, fino a
      # 5 volte. Senza scheda nessuno usa l'audio, quindi è sicuro.
      for r in /sys/class/remoteproc/remoteproc*; do
        [ "$(cat $r/name)" = 17300000.remoteproc ] && { setprop debug.gbos.mic restart; echo stop > $r/state; sleep 2; echo start > $r/state; }
      done
      restarted=$((restarted + 1)); echo "gbos-audio: scheda assente, riavvio ADSP ($restarted)" >&2
    fi
    # 1.0.16: dopo i primi 10 minuti, a schermo spento ogni 30 s (grep + tinymix a ogni giro)
    if [ $t -lt 600 ] || scr_on; then sleep 5; t=$((t + 5)); else sleep 30; t=$((t + 30)); fi
  done
fi

# A volte all'avvio il controller SLIMbus interroga l'ADSP troppo presto (QMI -110) e non riprova:
# la scheda resta in attesa del codec WCD9340. Senza scheda nessuno usa l'audio, quindi riavviare
# l'ADSP una volta è sicuro (con l'audio in uso invece può bloccare il sistema).
if ! wait_card 40; then
  for r in /sys/class/remoteproc/remoteproc*; do
    if [ "$(cat $r/name)" = 17300000.remoteproc ]; then
      echo "gbos-audio: scheda assente, riavvio ADSP" >&2
      setprop debug.gbos.mic restart
      echo stop > $r/state; sleep 2; echo start > $r/state
    fi
  done
  wait_card 60 || { echo "gbos-audio: scheda ancora assente" >&2; exit 1; }
fi

if [ "$1" = off ]; then
  set_ctl "QUAT_TDM_RX_0 Audio Mixer MultiMedia1" 0
  set_ctl "MultiMedia1 Mixer SLIMBUS_0_TX" 0
  for a in BR TR BL TL; do set_ctl "$a DSP1 Preload Switch" 0; done
  exit 0
fi

set_ctl "QUAT_TDM_RX_0 Audio Mixer MultiMedia1" 1
# Microfoni interni (ricetta di MIUI, mixer_paths "handset-mic"): ADC3 -> DEC5 -> SLIM TX5 e ADC1 -> DEC6 -> SLIM TX6,
# SLIMBUS_0_TX -> MultiMedia1 (cattura del PCM 0, quello che apre l'HAL anche per il microfono; il kernel, patch
# q6asm-dai/q6routing, usa per la cattura una sessione del DSP separata da quella degli altoparlanti). Sempre entrambe le porte: con una sola,
# cambiando porte fra due catture, l'ADM del DSP rifiuta la sessione (I/O error). DAPM accende ADC e MIC BIAS solo
# durante la registrazione. Prima (DEC0/TX0) si registrava solo rumore.
mic_on() {
  for p in "3 5" "1 6"; do
    set -- $p
    set_ctl "AMIC MUX$2" "ADC$1"
    set_ctl "ADC MUX$2" AMIC
    set_ctl "CDC_IF TX$2 MUX" "DEC$2"
    set_ctl "AIF1_CAP Mixer SLIM TX$2" 1
    set_ctl "ADC$1 Volume" 16
  done
  set_ctl "MultiMedia1 Mixer SLIMBUS_0_TX" 1
}
mic_on
# Dopo un riavvio dell'ADSP il codec WCD934x non riapre le porte di cattura (driver senza gestione del riavvio):
# altoparlanti sì, microfono muto fino al prossimo avvio. Settings for tablet > Microphone lo dice a richiesta.
[ "$(getprop debug.gbos.mic)" = restart ] || setprop debug.gbos.mic ok
# Volume (impostato dopo aver scelto la modalità, DSP o diretta). 1.0.19: digitale 847 (+3,75 dB, passi da 0,125 dB
# sopra 817 = 0 dB) e analogico 18 (18,5 dB, come Xiaomi), i valori indicati da Harshit Jain (nabu-ack) per non
# crepitare: prima 817 / 10. Il volume massimo resta come prima perche' la curva degli altoparlanti di Android ora si
# ferma a -8,5 dB (default_volume_tables.xml in vendor, 1.0.19): il clipping ad alto volume spariva solo cosi'.
set_volume() {
  for a in BR TR BL TL; do
    set_ctl "$a Digital PCM Volume" 847
    set_ctl "$a Analog PCM Volume" 18
  done
}

# Calibrazione di fabbrica di ogni altoparlante (diversa per ogni tablet), dalla partizione persist:
#   status = 1, Impedance = 7.07, cal_r = 9887, ambient = 23, checksum = 9888
P=/mnt/vendor/persist/audio
cal_field() { sed -n "s/.*$2 = \([0-9]*\).*/\1/p" "$P/cs35l41_cal_$1.txt" 2>/dev/null; }
cal_ok=1
for a in br tr bl tl; do
  st=$(cal_field $a status); r=$(cal_field $a cal_r); am=$(cal_field $a ambient); ck=$(cal_field $a checksum)
  if [ "$st" != 1 ] || [ -z "$r" ] || [ "$r" -lt 4000 ] || [ "$r" -gt 20000 ] || [ -z "$am" ] || [ "$ck" != $((r + st)) ]; then
    cal_ok=0; echo "gbos-audio: calibrazione $a assente o non valida" >&2
  fi
done
b4() { echo $(( ($1 >> 24) & 255 )) $(( ($1 >> 16) & 255 )) $(( ($1 >> 8) & 255 )) $(( $1 & 255 )); }

if [ $cal_ok = 1 ]; then
  # DSP di protezione Cirrus (firmware Xiaomi cirrus/cs35l41-dsp1-spk-prot.wmfw/.bin) con la calibrazione:
  # limita i picchi e protegge gli altoparlanti (senza, ai volumi alti gracchia)
  for a in BR TR BL TL; do set_ctl "$a DSP1 Preload Switch" 1; done
  i=0
  while ! $M -D $C get "TL DSP1 Protection cd CAL_R" >/dev/null 2>&1; do
    i=$((i + 1)); [ $i -gt 30 ] && break; sleep 1
  done
  ok=1
  for a in BR TR BL TL; do
    l=$(echo $a | tr A-Z a-z); r=$(cal_field $l cal_r); am=$(cal_field $l ambient); ck=$(cal_field $l checksum)
    $M -D $C set "$a DSP1 Protection cd CAL_R" $(b4 $r) >/dev/null 2>&1 &&
    $M -D $C set "$a DSP1 Protection cd CAL_AMBIENT" $(b4 $am) >/dev/null 2>&1 &&
    $M -D $C set "$a DSP1 Protection cd CAL_STATUS" $(b4 1) >/dev/null 2>&1 &&
    $M -D $C set "$a DSP1 Protection cd CAL_CHECKSUM" $(b4 $ck) >/dev/null 2>&1 || ok=0
  done
  if [ $ok = 1 ]; then
    for a in BR TR BL TL; do set_ctl "$a PCM Source" DSP; done
    echo "gbos-audio: DSP di protezione attivo con calibrazione" >&2
    set_volume
    exit 0
  fi
  echo "gbos-audio: DSP non pronto, modalità diretta" >&2
fi
# Ripiego: modalità diretta (ASP), DSP escluso
for a in BR TR BL TL; do
  set_ctl "$a PCM Source" ASP
  set_ctl "$a DSP1 Preload Switch" 0
done
set_volume
