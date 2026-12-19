#!/usr/bin/env bash
# Compila lo shim gbos_audiopos (posizione di riproduzione vera e niente scarto di blocchi nell'HAL audio).
# Uscita: work/audiopos/libgbos_audiopos.so, installato in /system_ext/lib64 dall'hook della release.
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../../.." && pwd)
N=$ROOT/work/toolchain/android-ndk-r27c/toolchains/llvm/prebuilt/linux-x86_64/bin
mkdir -p "$ROOT/work/audiopos"
"$N/aarch64-linux-android31-clang" -O2 -Wall -Wextra -Werror -fPIC -shared -mbranch-protection=standard \
  -o "$ROOT/work/audiopos/libgbos_audiopos.so" "$ROOT/scripts/audio/audiopos/gbos_audiopos.c" \
  -ldl -llog -Wl,-z,max-page-size=16384 -Wl,--build-id
"$N/llvm-strip" --strip-unneeded "$ROOT/work/audiopos/libgbos_audiopos.so"
ls -l "$ROOT/work/audiopos/libgbos_audiopos.so"
