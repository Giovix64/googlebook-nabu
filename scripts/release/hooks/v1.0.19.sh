#!/usr/bin/env bash
# v1.0.19NT, base 1.0.18NT:
#   - Spegnimenti/riavvii spontanei (GitHub #16 e segnalazioni su 1.0.18NT), vendor_boot (moduli in
#     work/suspend-fix/1.0.19/, sorgente in work/kernel-flathub, patch in patches/kernel/0072-0074):
#       wcd934x.ko     interrupt del codec spento durante sospensione/ripresa: con SLIMbus sospeso la lettura dello
#                      stato falliva (-13) e l'interrupt a livello si ripeteva all'infinito (tempesta, tablet bloccato)
#       fastrpc.ko     prima di ogni sospensione chiude hexagonrpcd e aspetta 2,5 s (idea di Harshit Jain, nabu-ack):
#                      il sensor_process dello SLPI non va piu' in crash a ripetizione; + correzione double free
#                      upstream in fastrpc_map_attach
#       rtc-pm8xxx.ko  stato dell'allarme RTC azzerato davvero (write-1-to-clear, da nabu-ack): niente risvegli
#                      immediati dalla sospensione
#     vendor: gbos-sensors.sh riavvia hexagonrpcd dopo 6 s di tempo sveglio e tiene un wakelock di 12 s all'avvio.
#   - Wi-Fi, vendor_boot: ath10k_core.ko forza SINGLE_CHAN_INFO_PER_CHANNEL sul WCN3990 (da nabu-ack): il gestore a
#     coppie accoppiava male gli eventi della scansione ("chan info: invalid frequency 0" a ogni scansione, dati dei
#     canali sbagliati). ath10k_snoc.ko e ath10k_pci.ko ricompilati insieme: le firme (CRC) dei simboli esportati da
#     ath10k_core non coincidono con quelle dei moduli della 1.0.18 (provato: il vecchio snoc non si carica).
#   - system_ext: Device helper 2.6.12 (schermata di benvenuto con le novita' 1.0.19; la 1.0.18 non aveva
#     ricompilato l'app e le sue note non comparivano).
#   - Crepitio degli altoparlanti, vendor:
#       build.prop ro.hardware.audio.tinyalsa.period_size_multiplier=4: buffer ALSA dell'HAL da 4096 a 16384 campioni (~340 ms).
#         Con un solo periodo di riserva l'avvio del DSP (che all'inizio assorbe piu' in fretta del tempo reale)
#         svuotava il buffer: underrun e ripartenza della scheda ogni 60-150 ms (25 in 3 s), cioe' il crepitio sui
#         suoni brevi. Con 3 restava qualche raro underrun a meta' riproduzione.
#       etc/default_volume_tables.xml + audio_policy_volumes.xml: curve degli altoparlanti fermate a -8,5 dB
#         (work/volcap/), niente clipping ad alto volume
#       gbos-audio-route.sh: guadagni degli amplificatori 847 / 18 (Harshit Jain), prima 817 / 10
#   VB_DROP="+lib/modules/wcd934x.ko=work/suspend-fix/1.0.19/wcd934x.ko \
#            +lib/modules/fastrpc.ko=work/suspend-fix/1.0.19/fastrpc.ko \
#            +lib/modules/rtc-pm8xxx.ko=work/suspend-fix/1.0.19/rtc-pm8xxx.ko \
#            +lib/modules/ath10k_core.ko=work/suspend-fix/1.0.19/ath10k_core.ko \
#            +lib/modules/ath10k_snoc.ko=work/suspend-fix/1.0.19/ath10k_snoc.ko \
#            +lib/modules/ath10k_pci.ko=work/suspend-fix/1.0.19/ath10k_pci.ko" \
#   GBOS_VER=1.0.19NT PARTS="vendor system_ext product" bash scripts/release/patch_release.sh \
#     release/googlebook-nabu-v1.0.18NT googlebook-nabu-v1.0.19NT scripts/release/hooks/v1.0.19.sh
set -euo pipefail
D=$1
H=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$H/../../.." && pwd)
export GBOS_VER=${GBOS_VER:-1.0.19NT}
bash "$H/version.sh" "$@"
case $2 in
  vendor)
    for f in bin/gbos-sensors.sh bin/gbos-audio-route.sh etc/default_volume_tables.xml etc/audio_policy_volumes.xml; do
      [ -f "$D/$f" ] || { echo "manca $f in vendor"; exit 1; }
    done
    install -m 755 "$ROOT/scripts/sensors/gbos-sensors.sh" "$D/bin/gbos-sensors.sh"
    install -m 755 "$ROOT/scripts/audio/gbos-audio-route.sh" "$D/bin/gbos-audio-route.sh"
    install -m 644 "$ROOT/work/volcap/default_volume_tables.xml" "$D/etc/default_volume_tables.xml"
    install -m 644 "$ROOT/work/volcap/audio_policy_volumes.xml" "$D/etc/audio_policy_volumes.xml"
    sed -i '/^ro.hardware.audio.tinyalsa.period_size_multiplier=/d' "$D/build.prop"
    echo "ro.hardware.audio.tinyalsa.period_size_multiplier=4" >> "$D/build.prop" ;;
  system_ext)
    [ -f "$D/priv-app/GbosPenStatus/GbosPenStatus.apk" ] || { echo "manca GbosPenStatus.apk in system_ext"; exit 1; }
    install -m 644 "$ROOT/apps/penstatus/GbosPenStatus.apk" "$D/priv-app/GbosPenStatus/GbosPenStatus.apk" ;;
esac
