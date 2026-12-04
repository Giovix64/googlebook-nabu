#!/usr/bin/env bash
# Wi-Fi veloce: PMF (protezione dei frame di controllo) solo dove è obbligatoria (reti solo WPA3).
# Con la PMF facoltativa (pmf=1, l'impostazione di mica) il WCN3991/ath10k del Pad 5 scende a ~20-35 Mbit/s con
# latenze di centinaia di ms sulle reti che la offrono (tutte le WPA3+WPA2); senza, ~190+ Mbit/s.
#  - modello del supplicant in vendor: pmf=0
#  - copia già creata in /data (tablet aggiornati): corretta a ogni avvio
# Uso: install_wifi_pmf.sh <cartella vendor estratta>
set -euo pipefail
V=$1
sed -i 's/^pmf=1$/pmf=0/' "$V/etc/wifi/wpa_supplicant.conf"
grep -qx "pmf=0" "$V/etc/wifi/wpa_supplicant.conf" || { echo "pmf=0 non impostato"; exit 1; }
cat > "$V/bin/gbos-wifi-pmf.sh" <<'EOS'
#!/vendor/bin/sh
F=/data/vendor/wifi/wpa/wpa_supplicant.conf
[ -f "$F" ] && grep -q '^pmf=1$' "$F" || exit 0
sed 's/^pmf=1$/pmf=0/' "$F" > "$F.gbos" && cat "$F.gbos" > "$F"     # stesso file: proprietario/permessi/etichetta restano
rm -f "$F.gbos"
EOS
chmod 755 "$V/bin/gbos-wifi-pmf.sh"
cat > "$V/etc/init/gbos-wifi-pmf.rc" <<'EOR'
on post-fs-data
    exec u:r:vendor_qti_init_shell:s0 root root -- /vendor/bin/gbos-wifi-pmf.sh
EOR
chmod 644 "$V/etc/init/gbos-wifi-pmf.rc"
