#!/vendor/bin/sh
# Wi-Fi: niente "BSS Transition Management" (802.11v) per tutte le reti.
# I router con band steering (es. WINDTRE) mandano al tablet "Disassociation Imminent" ogni minuto; il WCN3991 si
# ricollega allo stesso access point e il router blocca l'handshake o il traffico ("Nessun accesso a Internet").
# Con disable_btm=1 il tablet non dichiara il supporto 802.11v e il router smette di spostarlo (come molti telefoni).
# Android crea le reti in wpa_supplicant a ogni connessione: le si controlla ogni 2 secondi quando l'elenco cambia,
# ogni 10 quando è fermo (meno risvegli a schermo spento).
# 1.0.16: a schermo spento ogni 60 s se l'elenco è fermo.
# schermo acceso? (letto senza processi; se il file manca si considera acceso)
scr_on() { _s=; read -r _s < /sys/class/drm/card0-DSI-1/dpms 2>/dev/null; [ "$_s" != Off ]; }
C="/vendor/bin/wpa_cli -p /data/vendor/wifi/wpa/sockets -i wlan0"
last=
while true; do
  nets=
  if [ -S /data/vendor/wifi/wpa/sockets/wlan0 ]; then
    nets=$($C list_networks 2>/dev/null | awk 'NR>1 && $1 ~ /^[0-9]+$/ {print $1}' | tr '\n' ' ')
    if [ "$nets" != "$last" ]; then
      for n in $nets; do
        [ "$($C get_network "$n" disable_btm 2>/dev/null)" = 1 ] || $C set_network "$n" disable_btm 1 >/dev/null 2>&1
      done
    fi
  fi
  if [ "$nets" != "$last" ]; then last=$nets; sleep 2; elif scr_on; then sleep 10; else sleep 60; fi
done
