#!/bin/sh
# Compila gbos-sysv.so (aarch64, per la glibc di Debian) con il clang dell'NDK, senza libc dell'NDK.
set -e
cd "$(dirname "$0")"
CC=$(ls -d ../../../work/toolchain/android-ndk-*/toolchains/llvm/prebuilt/linux-x86_64/bin/clang | tail -1)
"$CC" --target=aarch64-linux-gnu -O2 -fPIC -shared -nostdlib -ffreestanding -fno-stack-protector \
  -Wl,--allow-shlib-undefined -Wl,-soname,gbos-sysv.so -o gbos-sysv.so gbos-sysv.c
echo "ok: $(pwd)/gbos-sysv.so"
