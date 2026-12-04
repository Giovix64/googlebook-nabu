#!/usr/bin/env bash
# Aggiornamento dal tablet: mette in vendor il servizio gbos-ota (ponte app <-> update_engine), lo strumento
# gbos-slot (slot attivo nelle flag GPT lette dal bootloader) e l'etichetta SELinux di vbmeta_system.
# Uso: install_ota.sh <cartella vendor estratta>      (da build_nabu.sh e dagli hook di patch_release)
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../.." && pwd); V=$1
aarch64-linux-gnu-gcc -static -O2 -o "$V/bin/gbos-slot" "$ROOT/scripts/update/gbos-slot.c" 2>&1 | grep -v "warning: Using" || true
chmod 755 "$V/bin/gbos-slot"
install -m 755 "$ROOT/scripts/update/gbos-ota.sh" "$V/bin/gbos-ota.sh"
cat > "$V/etc/init/gbos-ota.rc" <<'EOR'
service gbos_ota /vendor/bin/gbos-ota.sh
    class main
    user root
    group root
    seclabel u:r:vendor_qti_init_shell:s0
EOR
chmod 644 "$V/etc/init/gbos-ota.rc"
# avvio riuscito: conferma lo slot nella GPT (successful + tentativi 7), come l'HAL boot control Qualcomm;
# senza conferma il bootloader scala i tentativi a ogni avvio e a 0 passa da solo all'altro slot
cat > "$V/etc/init/gbos-slot.rc" <<'EOR'
on property:sys.boot_completed=1
    exec_background u:r:vendor_qti_init_shell:s0 root root -- /vendor/bin/gbos-slot mark-successful ${ro.boot.slot_suffix}
EOR
chmod 644 "$V/etc/init/gbos-slot.rc"
FC=$V/etc/selinux/vendor_file_contexts
grep -q vbmeta_system "$FC" || \
  printf '/dev/block/by-name/vbmeta_system_[ab]           u:object_r:update_ab_block_device:s0\n' >> "$FC"
