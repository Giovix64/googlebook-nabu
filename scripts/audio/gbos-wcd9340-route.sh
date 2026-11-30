#!/vendor/bin/sh
# Instradamento WCD9340 (microfoni interni, microfono cuffie e cuffie) su Xiaomi Pad 5 (nabu)
# Estratto da mixer_paths.xml di una ROM funzionante su nabu (SLIMbus -> WCD9340).
# Uso: gbos-wcd9340-route.sh [mic-on|mic-off|headset-on|headset-off]
M=/vendor/bin/tinymix
C=0
set_ctl() { $M -D $C set "$1" "$2" >/dev/null 2>&1 || echo "gbos-wcd9340: controllo non impostato: $1 = $2" >&2; }

case "$1" in
  mic-on)
    # Doppio microfono analogico interno (ADC1 -> DEC6 -> SLIM TX6, ADC3 -> DEC5 -> SLIM TX5)
    set_ctl "SLIM_0_TX Channels" "Two"
    set_ctl "AIF1_CAP Mixer SLIM TX6" 1
    set_ctl "CDC_IF TX6 MUX" "DEC6"
    set_ctl "ADC MUX6" "AMIC"
    set_ctl "AMIC MUX6" "ADC1"
    set_ctl "AIF1_CAP Mixer SLIM TX5" 1
    set_ctl "CDC_IF TX5 MUX" "DEC5"
    set_ctl "ADC MUX5" "AMIC"
    set_ctl "AMIC MUX5" "ADC3"
    set_ctl "IIR0 INP0 MUX" "DEC5"
    set_ctl "ADC1 Volume" 13
    set_ctl "ADC3 Volume" 13
    ;;
  mic-off)
    set_ctl "AIF1_CAP Mixer SLIM TX6" 0
    set_ctl "AIF1_CAP Mixer SLIM TX5" 0
    ;;
  headset-on)
    # Riproduzione cuffie (AIF4_PB -> SLIM RX2/RX3 -> HPHL/HPHR)
    set_ctl "SLIM RX2 MUX" "AIF4_PB"
    set_ctl "SLIM RX3 MUX" "AIF4_PB"
    set_ctl "SLIM_6_RX Channels" "Two"
    set_ctl "RX INT1_2 MUX" "RX2"
    set_ctl "RX INT2_2 MUX" "RX3"
    set_ctl "COMP1 Switch" 0
    set_ctl "COMP2 Switch" 0
    set_ctl "HPHL Volume" 18
    set_ctl "HPHR Volume" 18
    # Microfono cuffie (ADC2 -> DEC0 -> SLIM TX0)
    set_ctl "AIF1_CAP Mixer SLIM TX0" 1
    set_ctl "SLIM_0_TX Channels" "One"
    set_ctl "CDC_IF TX0 MUX" "DEC0"
    set_ctl "ADC MUX0" "AMIC"
    set_ctl "AMIC MUX0" "ADC2"
    set_ctl "IIR0 INP0 MUX" "DEC0"
    set_ctl "External AMIC2 Mux" "default"
    set_ctl "ADC2 Volume" 7
    set_ctl "DEC1 Volume" 94
    ;;
  headset-off)
    set_ctl "SLIM RX2 MUX" "ZERO"
    set_ctl "SLIM RX3 MUX" "ZERO"
    set_ctl "AIF1_CAP Mixer SLIM TX0" 0
    ;;
  *)
    echo "Uso: $0 [mic-on|mic-off|headset-on|headset-off]" >&2
    exit 1
    ;;
esac
