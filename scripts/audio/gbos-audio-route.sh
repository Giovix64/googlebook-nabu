#!/vendor/bin/sh
# Instradamento audio del Xiaomi Pad 5 (scheda "Xiaomi Pad 5", sm8150 q6/APR) per l'HAL audio
# (scheda 0, PCM 0 = MultiMedia1):
#   MultiMedia1 -> QUAT_TDM_RX_0 -> 4 amplificatori CS35L41 (BR, TR, BL, TL) con DSP di protezione
#   (firmware cirrus/cs35l41-dsp1-spk-prot.wmfw/.bin dalla ROM Xiaomi).
# Uso: gbos-audio-route.sh [on|dsp|off]
#   on  : modalità diretta (ASP) sicura a -24 dB (default, senza DSP di protezione)
#   dsp : attiva i controlli mixer completi da mixer_paths.xml + DSP di protezione (richiede calibrazione/delta per speaker)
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
# A volte all'avvio il controller SLIMbus interroga l'ADSP troppo presto (QMI -110) e non riprova:
# la scheda resta in attesa del codec WCD9340. Senza scheda nessuno usa l'audio, quindi riavviare
# l'ADSP una volta è sicuro (con l'audio in uso invece può bloccare il sistema).
if ! wait_card 40; then
  for r in /sys/class/remoteproc/remoteproc*; do
    if [ "$(cat $r/name)" = 17300000.remoteproc ]; then
      echo "gbos-audio: scheda assente, riavvio ADSP" >&2
      echo stop > $r/state; sleep 2; echo start > $r/state
    fi
  done
  wait_card 60 || { echo "gbos-audio: scheda ancora assente" >&2; exit 1; }
fi

if [ "$1" = off ]; then
  set_ctl "QUAT_TDM_RX_0 Audio Mixer MultiMedia1" 0
  for a in BR TR BL TL; do set_ctl "$a DSP1 Preload Switch" 0; done
  exit 0
fi

# Configurazione TDM e controlli hardware comuni CS35L41 (da mixer_paths.xml di nabu)
set_ctl "QUAT_TDM_RX_0 SampleRate" "KHZ_48"
set_ctl "QUAT_TDM_RX_0 Channels" "Four"
set_ctl "QUAT_TDM_RX_0 Format" "S24_LE"
set_ctl "QUAT_TDM_RX_0 Audio Mixer MultiMedia1" 1

configure_amp_common() {
  a="$1"; ch_swap="$2"; tx_slot="$3"
  set_ctl "$a DRE DRE Switch" 1
  set_ctl "$a PCM Soft Ramp" "4ms"
  set_ctl "$a AMP PCM Gain" 18
  set_ctl "$a ASP TX1 Source" "DSPTX1"
  set_ctl "$a ASP TX2 Source" "Zero"
  set_ctl "$a ASP TX3 Source" "Zero"
  set_ctl "$a ASP TX4 Source" "Zero"
  set_ctl "$a ASPTX1 Slot Position" "$tx_slot"
  set_ctl "$a ASPTX2 Slot Position" "$tx_slot"
  set_ctl "$a ASPTX3 Slot Position" "$tx_slot"
  set_ctl "$a ASPTX4 Slot Position" "$tx_slot"
  set_ctl "$a DSP RX1 Source" "ASPRX1"
  set_ctl "$a DSP RX2 Source" "ASPRX2"
  set_ctl "$a ASPRX1 Slot Position" 4
  set_ctl "$a ASPRX2 Slot Position" 5
  set_ctl "$a Boost Class-H Tracking Enable" 1
  set_ctl "$a Boost Target Voltage" 0
  set_ctl "$a Channel Swap" "$ch_swap"
  set_ctl "$a VPBR Config" 33575688
  set_ctl "$a Noise Gate Config" 16245
}

configure_amp_common BR On  0
configure_amp_common TR On  4
configure_amp_common BL Off 5
configure_amp_common TL Off 0

if [ "$1" = dsp ] || [ "${GBOS_AUDIO_DSP:-0}" = 1 ]; then
  for a in BR TR BL TL; do
    set_ctl "$a DSP1 Firmware" "Protection"
    set_ctl "$a DSP1 Preload Switch" 1
    set_ctl "$a ASPTX Ref" "Ref"
    set_ctl "$a PCM Source" "DSP"
    set_ctl "$a Digital PCM Volume" 817
  done
  exit 0
fi

# Modalità diretta (ASP), DSP di protezione escluso: col DSP (senza calibrazione per speaker
# e file delta per scenario) il suono gracchia. Volume digitale -24 dB (817 = 0 dB, passi 0,125 dB).
for a in BR TR BL TL; do
  set_ctl "$a DSP1 Preload Switch" 0
  set_ctl "$a PCM Source" ASP
  set_ctl "$a Digital PCM Volume" 625
done
