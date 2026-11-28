#!/gbos/busybox sh
# Pre-init di debug per Googlebook OS su nabu: gira come PID 1 per un attimo, lancia un
# aiutante in background e poi cede a Android con exec /init.real (resta PID 1).
# L'aiutante, appena Android ha caricato i moduli USB, accende un gadget NCM e manda
# tutto il log del kernel al PC: sul PC  ->  python3 scripts/nabu/kmsg_listen.py
# Usa solo percorsi propri (/gbos/...): /proc, /sys e /dev li monta Android.
B=/gbos/busybox
$B mkdir -p /gbos/proc /gbos/sys /gbos/cfg
$B mount -t proc proc /gbos/proc
$B mount -t sysfs sysfs /gbos/sys
$B mount -t configfs configfs /gbos/cfg
echo "[gbos-preinit] avvio, aiutante log in background" > /gbos/kmsg-note

# moduli minimi per l'USB, caricati QUI (prima di Android) così il log parte subito
# (lista ordinata generata da build_nabu.sh: insmod diretto, niente modprobe/albero busybox)
$B mount -t proc proc /proc   # serve a modprobe; smontato subito dopo
for m in cmd_db qcom_rpmh clk_rpmh rpmhpd qcom_pdc qnoc_sm8150 icc_rpmh icc_bcm_voter gcc_sm8150 \
         pinctrl_sm8150 arm_smmu spmi_pmic_arb qcom_spmi_pmic qcom_rpmh_regulator \
         phy_qcom_snps_femto_v2 phy_qcom_qmp_combo qcom_usb_vbus_regulator qcom_pmic_tcpm; do
  $B modprobe -q $m 2>/dev/null
done
$B umount /proc
helper() {
  # aspetta il controller USB (i moduli li carica il primo stadio di Android)
  i=0
  while [ $i -lt 300 ]; do
    UDC=$($B ls /gbos/sys/class/udc 2>/dev/null | $B head -n1)
    [ -n "$UDC" ] && break
    $B sleep 0.2; i=$((i+1))
  done
  [ -z "$UDC" ] && exit 0
  G=/gbos/cfg/usb_gadget/gbos
  $B mkdir -p $G/strings/0x409 $G/configs/c.1/strings/0x409 $G/functions/acm.gs0 $G/functions/ncm.usb0
  echo 0x18d1 > $G/idVendor; echo 0x4ee7 > $G/idProduct
  echo gbos-nabu > $G/strings/0x409/serialnumber
  echo "Googlebook OS port" > $G/strings/0x409/manufacturer
  echo "Xiaomi Pad 5 log" > $G/strings/0x409/product
  echo "acm+ncm" > $G/configs/c.1/strings/0x409/configuration
  $B ln -s $G/functions/acm.gs0 $G/configs/c.1/
  $B ln -s $G/functions/ncm.usb0 $G/configs/c.1/
  echo "$UDC" > $G/UDC
  $B sleep 1
  $B ifconfig usb0 172.16.42.1 netmask 255.255.255.0 up
  # streaming del log del kernel (da inizio avvio: /proc/kmsg restituisce tutto il non letto)
  # il PC si collega a noi (UFW sul PC blocca le connessioni in ingresso)
  # /proc/kmsg aperto UNA volta (fd 3): resta valido anche dopo lo smontaggio di /gbos/proc
  exec 3< /gbos/proc/kmsg
  while true; do
    $B cat <&3 | $B nc -l -p 6000
    $B sleep 0.3
  done
}
helper </dev/null >/dev/null 2>&1 &
# aspetta (max ~20 s) che il PC si colleghi: connessione TCP stabilita sulla porta 6000 (0x1770)
# dal PC 172.16.42.2 (022A10AC), stato 01 - così il log copre tutto l'avvio di Android
i=0
while [ $i -lt 100 ]; do
  $B grep -q ':1770 022A10AC:[0-9A-F]* 01' /gbos/proc/net/tcp 2>/dev/null && break
  $B sleep 0.2; i=$((i+1))
done
$B sleep 1
# via i nostri mount prima di Android: il primo stadio sposta TUTTI i mount nel cambio di radice
# (lazy: il cat su /gbos/proc/kmsg già aperto continua a funzionare)
$B umount -l /gbos/cfg /gbos/sys /gbos/proc 2>/dev/null
# via anche l'albero busybox dei moduli: Android deve usare il suo modules.load
$B rm -rf "/lib/modules/$($B uname -r)"
exec /init.real "$@"
