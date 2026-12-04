#!/usr/bin/env bash
# Wi-Fi a 5 GHz: il paese preso dalla lingua di sistema (persist.sys.locale, es. es-ES -> ES), impostato
# DOPO la registrazione della scheda Wi-Fi (vedi lo script). Il chip parte già da "IT" (scripts/wifi/
# board_country.py) e regulatory.db è nel ramdisk di vendor_boot, così le regole valgono da subito.
# Uso: install_wifi_country.sh <cartella vendor estratta>
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../.." && pwd); V=$1
aarch64-linux-gnu-gcc -static -O2 -o "$V/bin/gbos-regdom" "$ROOT/scripts/wifi/gbos-regdom.c" 2>&1 | grep -v "warning: Using" || true
chmod 755 "$V/bin/gbos-regdom"
cat > "$V/bin/gbos-wifi-country.sh" <<'EOS'
#!/vendor/bin/sh
# Paese del Wi-Fi dalla lingua di sistema. NON prima che il driver registri la scheda: il chip (dati di
# calibrazione) chiede già "IT" e, se il kernel ha già un paese impostato dall'utente, unisce le regole
# invece di sostituirle e i 5 GHz restano in solo ascolto.
i=0
while [ $i -lt 180 ]; do
  ls /sys/class/ieee80211/ 2>/dev/null | grep -q phy && break
  sleep 1; i=$((i + 1))
done
sleep 5
l=$(getprop persist.sys.locale); [ -n "$l" ] || l=$(getprop ro.product.locale)
c=${l##*-}; c=${c%%_*}
case $c in [A-Z][A-Z]) ;; *) exit 0 ;; esac
[ "$c" = IT ] && exit 0          # stesso paese del chip: le regole sono già quelle giuste
/vendor/bin/gbos-regdom "$c"
EOS
chmod 755 "$V/bin/gbos-wifi-country.sh"
cat > "$V/etc/init/gbos-wifi-country.rc" <<'EOR'
on property:sys.boot_completed=1
    exec_background u:r:vendor_qti_init_shell:s0 root root -- /vendor/bin/gbos-wifi-country.sh

on property:persist.sys.locale=*
    exec_background u:r:vendor_qti_init_shell:s0 root root -- /vendor/bin/gbos-wifi-country.sh
EOR
chmod 644 "$V/etc/init/gbos-wifi-country.rc"
