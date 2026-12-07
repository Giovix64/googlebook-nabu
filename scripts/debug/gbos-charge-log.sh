#!/system/bin/sh
# Googlebook OS (Xiaomi Pad 5): charging log for bug reports.
#
# Records for 60 seconds, every 5 seconds: charger type, USB-C / PD contract (voltage and current), input current
# limit, input current and voltage, battery current, voltage, level and temperature, plus the kernel's charging
# messages. Writes Download/gbos-charge-log-<time>.txt on the tablet (send it from the Files app).
#
# How to run it (computer with adb, USB debugging on, the charger you want to test plugged into the tablet):
#   adb push gbos-charge-log.sh /data/local/tmp/
#   adb shell sh /data/local/tmp/gbos-charge-log.sh
# Keep the tablet on the charger, ideally with the battery below 80%, and wait about 1 minute.
# The cable to the computer is only needed to start it: you can then swap it for the charger within 15 seconds
# (the log starts after a 15 s pause), or use a USB-C hub/charger with data.
set -u
ME=/data/local/tmp/gbos-charge-log.sh
DONE=/data/local/tmp/gbos-charge-log.done

# Not root: start Googlebook OS's root shell (localhost only) and run this script there, then wait for it.
if [ "$(id -u)" != 0 ]; then
  rm -f $DONE
  setprop debug.gbos.rootshell 1
  sleep 2
  echo "Recording the charging log (about 75 seconds)..."
  echo "If you want to test a charger that has no data, swap the cable for it now (15 s)."
  (sleep 2; printf 'setsid sh %s </dev/null >/dev/null 2>&1 &\r\n' "$ME"; sleep 2; printf 'exit\r\n') | \
    nc 127.0.0.1 2323 >/dev/null 2>&1
  for i in $(seq 120); do [ -s $DONE ] && break; sleep 1; done
  cat $DONE 2>/dev/null || echo "ERROR: root shell not reachable (Googlebook OS 1.0 or later is required)"
  exit 0
fi

U=$(am get-current-user 2>/dev/null); [ -n "$U" ] || U=10
OUT=/data/media/$U/Download/gbos-charge-log-$(date +%Y%m%d-%H%M%S).txt
P=/sys/class/power_supply
TC=$(ls -d $P/tcpm-source-psy-* 2>/dev/null | head -1)
r() { cat "$1" 2>/dev/null || echo "-"; }
sleep 15
{
  echo "== Googlebook OS charging log"
  echo "build: $(getprop ro.build.display.id)"
  echo "date:  $(date)"
  echo
  echo "== charger"
  echo "charger type (usb_type): $(r $P/pm8150b-charger/usb_type)"
  echo "USB-C / PD type:         $(r $TC/usb_type)"
  echo "USB-C contract:          $(r $TC/voltage_now) uV, $(r $TC/current_max) uA max"
  echo "LN8000 (fast charge):    $(r $P/ln8000-charger/status), input limit $(r $P/ln8000-charger/input_current_limit) uA"
  echo
  echo "== samples every 5 s (battery: negative = charging; input_mA is not reliable on this hardware)"
  echo "time      input_mA  vbus_mV  limit_mA  battery_mA  vbat_mV  level  temp_C  status"
  for i in $(seq 12); do
    printf '%s  %8s  %7s  %8s  %10s  %7s  %5s  %6s  %s\n' "$(date +%T)" \
      $(( $(r $P/pm8150b-charger/current_now) / 1000 )) $(( $(r $P/pm8150b-charger/voltage_now) / 1000 )) \
      $(( $(r $P/pm8150b-charger/current_max) / 1000 )) $(( $(r $P/qcom-battery/current_now) / 1000 )) \
      $(( $(r $P/qcom-battery/voltage_now) / 1000 )) "$(r $P/qcom-battery/capacity)" \
      $(( $(r $P/qcom-battery/temp) / 10 )) "$(r $P/qcom-battery/status)"
    sleep 5
  done
  echo
  echo "== Android battery service"
  dumpsys battery 2>/dev/null
  echo
  echo "== kernel messages (charger, USB-C, PD, fuel gauge)"
  dmesg 2>/dev/null | grep -iE "smbx|smb5|pm8150b|ln8000|tcpm|typec|pd |pdo|qcom-fg|fuel|battery|charg" | \
    grep -v "psy_chg_get_ti_alarm_status" | tail -80
} > "$OUT" 2>&1
chown "$(stat -c %u:%g /data/media/$U/Download)" "$OUT" 2>/dev/null
echo "Done: the log is in Download/$(basename "$OUT") on the tablet. Send that file." > $DONE
chmod 644 $DONE   # readable by "adb shell" (the root shell creates files readable only by root)
