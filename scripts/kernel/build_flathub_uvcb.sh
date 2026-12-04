#!/usr/bin/env bash
# usb_f_uvcb (scripts/camera/uvcb, gadget UVC bulk delle fotocamere) compilato per il kernel Flathub e installato
# firmato fra i moduli in staging (extra/), così flathub-kernel.sh lo trova come gli altri.
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../.." && pwd); W=$ROOT/work
K=$W/kernel-flathub; O=$W/kernel-flathub-out; R=$W/toolchain/rust-1.82.0
export PATH=$R/bin:$W/toolchain/clang-r536225/bin:$W/toolchain/hostbin:$PATH
B=$W/kernel-flathub-uvcb; rm -rf "$B"; cp -r "$ROOT/scripts/camera/uvcb" "$B"
MK=(make -C "$K" O="$O" ARCH=arm64 LLVM=1 LLVM_IAS=1 LOCALVERSION= M="$B")
"${MK[@]}" -j"$(nproc)" modules
"${MK[@]}" INSTALL_MOD_PATH="$O/staging" INSTALL_MOD_STRIP=1 modules_install >/dev/null
m=$(find "$O/staging" -name usb_f_uvcb.ko | head -1)
tail -c 28 "$m" | grep -q "Module signature appended" || \
  "$O/scripts/sign-file" sha1 "$O/certs/signing_key.pem" "$O/certs/signing_key.x509" "$m"
echo "$m"; strings "$m" | grep -m1 vermagic
