#!/usr/bin/env bash
# Kernel GKI con namespace utente/PID e SysV IPC (Flatpak/Flathub) + tutti i moduli (GKI di Google e nabu) firmati
# con la nostra chiave. Sorgente: work/kernel-flathub = kernel/common 2bc1fb49 (kernel di Google sul tablet) +
# patches/kernel (tranne 0060-0064, annullate). Config: config del kernel di Google + nabu_gki.fragment +
# flathub.fragment (+ db845c_gki.fragment: driver Qualcomm come in build_modules.sh). Strumenti come Google: Clang r536225, Rust Android 1.82.0, bindgen 0.69.5 (libclang di r536225).
# Uso: build_flathub_kernel.sh [obiettivi make]   (predefinito: Image modules dtb)
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../.." && pwd); W=$ROOT/work
K=$W/kernel-flathub; O=$W/kernel-flathub-out; R=$W/toolchain/rust-1.82.0
export PATH=$R/bin:$W/toolchain/clang-r536225/bin:$W/toolchain/hostbin:$PATH LIBCLANG_PATH=$W/toolchain/clang-r536225/lib
MK=(make -C "$K" O="$O" ARCH=arm64 LLVM=1 LLVM_IAS=1 RUSTC="$R/bin/rustc" RUSTFMT="$R/bin/rustfmt"
    BINDGEN="$W/toolchain/clang-tools/bindgen" RUST_LIB_SRC="$R/lib/rustlib/src/rust/library" KBUILD_GENDWARFKSYMS_STABLE=1)
if [ ! -f "$O/.config" ]; then
  mkdir -p "$O"; cp "$W/kernel/config" "$O/.config"
  "$K/scripts/kconfig/merge_config.sh" -m -O "$O" "$O/.config" "$K/arch/arm64/configs/db845c_gki.fragment" \
    "$ROOT/scripts/kernel/nabu_gki.fragment" \
    "$ROOT/scripts/kernel/flathub.fragment" >/dev/null
fi
# stessa versione del kernel di Google: cartelle dei moduli (lib/modules/<versione>) e vermagic invariati
KREL_SUFFIX=-android16-6-g2bc1fb49dca3-ab16594713-4k
"$K/scripts/config" --file "$O/.config" --set-str LOCALVERSION "$KREL_SUFFIX" -d LOCALVERSION_AUTO
MK+=(LOCALVERSION=)
"${MK[@]}" olddefconfig >/dev/null
for c in USER_NS PID_NS SYSVIPC RUST ANDROID_BINDER_IPC; do grep -q "^CONFIG_$c=y" "$O/.config" || { echo "manca CONFIG_$c"; exit 1; }; done
if [ $# -eq 0 ]; then set -- Image modules qcom/sm8150-xiaomi-nabu.dtb; fi
"${MK[@]}" -j"$(nproc)" "$@"
echo "versione: $(cat "$O/include/config/kernel.release")"
# moduli firmati (MODULE_SIG_ALL, chiave certs/signing_key.pem generata nella build) e senza simboli di debug
rm -rf "$O/staging"
"${MK[@]}" INSTALL_MOD_PATH="$O/staging" INSTALL_MOD_STRIP=1 modules_install >/dev/null
# firma esplicita (MODULE_SIG_ALL non resta attivo nella config risultante): stessa chiave inclusa nel kernel
n=0
while IFS= read -r m; do
  tail -c 28 "$m" | grep -q "Module signature appended" && continue
  "$O/scripts/sign-file" sha1 "$O/certs/signing_key.pem" "$O/certs/signing_key.x509" "$m"; n=$((n + 1))
done < <(find "$O/staging" -name '*.ko')
echo "moduli installati: $(find "$O/staging" -name '*.ko' | wc -l), firmati ora: $n"
