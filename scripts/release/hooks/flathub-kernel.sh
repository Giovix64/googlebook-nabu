#!/usr/bin/env bash
# Kernel per Flatpak/Flathub (scripts/kernel/build_flathub_kernel.sh): moduli di system_dlkm e vendor_dlkm sostituiti
# con quelli compilati e firmati con la nostra chiave (stessi nomi; i collegamenti restano). boot.img e vendor_boot
# li aggiorna patch_release (BOOT_KERNEL, VB_DROP, VB_DTB); vedi scripts/kernel/flathub_release.sh.
set -euo pipefail
D=$1; ROOT=$(cd "$(dirname "$0")/../../.." && pwd)
S=${GBOS_KMOD_DIR:?cartella dei moduli firmati}
case $2 in
  system_dlkm|vendor_dlkm)
    n=0
    while IFS= read -r f; do
      m=$(find "$S" -name "$(basename "$f")" -type f | head -1)
      [ -n "$m" ] || { echo "manca $(basename "$f") tra i moduli nuovi"; exit 1; }
      install -m 644 "$m" "$f"; n=$((n + 1))
    done < <(find "$D" -name '*.ko' -type f)
    echo "$2: $n moduli sostituiti" ;;
esac
