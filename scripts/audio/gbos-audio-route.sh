#!/vendor/bin/sh
# Instradamento audio del Xiaomi Pad 5 (scheda "Xiaomi Pad 5", sm8150 q6/APR) per l'HAL audio
# (scheda 0, PCM 0 = MultiMedia1):
#   MultiMedia1 -> QUAT_TDM_RX_0 -> 4 amplificatori CS35L41 (BR, TR, BL, TL) con DSP di protezione
#   (firmware cirrus/cs35l41-dsp1-spk-prot.wmfw/.bin dalla ROM Xiaomi).
# Uso: gbos-audio-route.sh [on|off]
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

set_ctl "QUAT_TDM_RX_0 Audio Mixer MultiMedia1" 1
# Modalità diretta (ASP), DSP di protezione escluso: col DSP (firmware Xiaomi caricato, ma calibrazione
# BR usata per tutti e 4 e senza i file "delta" per scenario) il suono gracchia anche a volume basso.
# Volume digitale -24 dB (817 = 0 dB, passi da 0,125 dB): senza protezione si resta bassi.
# TODO: calibrazione per altoparlante (BL/BR/TL/TR-*-spk-prot.bin + cali) e tornare in DSP.
for a in BR TR BL TL; do
  set_ctl "$a DSP1 Preload Switch" 0
  set_ctl "$a PCM Source" ASP
  set_ctl "$a Digital PCM Volume" 625
done
