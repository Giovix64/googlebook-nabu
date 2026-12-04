#!/usr/bin/env bash
# Ripristino: flasha il firmware Qualcomm della ROM ufficiale Xiaomi su ENTRAMBI gli slot (_a e _b), così
# gli slot A e B hanno lo stesso firmware e non conta quale il bootloader scelga. Non tocca super, userdata,
# boot, vendor_boot, dtbo, vbmeta né misc: il sistema Googlebook e i dati restano.
#
#   flash_firmware_ab.sh <cartella della ROM fastboot nabu, es. nabu_eea_global_images_OS1.0.6.0...>
# Stessi file di flash_all.sh della ROM Xiaomi; ogni slot è indicato per nome (_a, _b), senza "_ab".
set -euo pipefail
I=$1/images
[ -f "$I/xbl.elf" ] || { echo "$I non sembra una ROM fastboot di nabu"; exit 1; }

echo "== controllo che il tablet risponda in fastboot"
if ! timeout 10 fastboot getvar current-slot 2>&1 | grep -q "current-slot"; then
  echo "Il tablet non risponde: riavvia il bootloader (accensione + volume giù), ricollega il cavo e riprova."
  exit 1
fi

n=0
for p in xbl:xbl.elf xbl_config:xbl_config.elf abl:abl.elf tz:tz.mbn hyp:hyp.mbn devcfg:devcfg.mbn \
         aop:aop.mbn keymaster:km41.mbn cmnlib:cmnlib.mbn cmnlib64:cmnlib64.mbn qupfw:qupv3fw.elf \
         uefisecapp:uefi_sec.mbn imagefv:imagefv.elf multiimgoem:multi_image.mbn modem:NON-HLOS.bin \
         dsp:dspso.bin bluetooth:BTFM.bin; do
  part=${p%%:*}; file=${p#*:}
  for s in a b; do
    n=$((n + 1))
    echo "== [$n/34] ${part}_$s"
    fastboot flash "${part}_$s" "$I/$file"
  done
done
echo
echo "== firmware uguale sui due slot. Ora:"
echo "   fastboot --set-active=b && fastboot reboot"
