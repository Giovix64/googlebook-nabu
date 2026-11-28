#!/usr/bin/env bash
# Compila rmtfs e tqftpserv (linux-msm) per Android arm64 con l'NDK, statici con libqrtr.
# Output: work/tools/qcom/{rmtfs,tqftpserv}
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
S=$ROOT/work/src/qcom-userspace; O=$ROOT/work/tools/qcom; mkdir -p "$S" "$O"
for r in qrtr rmtfs tqftpserv; do [ -d "$S/$r" ] || git -C "$S" clone -q --depth 1 "https://github.com/linux-msm/$r.git"; done
[ -x "$O/rmtfs" ] && [ -x "$O/tqftpserv" ] && exit 0
CC=$ROOT/work/toolchain/android-ndk-r27c/toolchains/llvm/prebuilt/linux-x86_64/bin/aarch64-linux-android34-clang
cd "$S"
F=(-O2 -DANDROID -D_GNU_SOURCE -Iqrtr/include -Wno-everything)
L=(qrtr/lib/logging.c qrtr/lib/qmi.c qrtr/lib/qrtr.c)
"$CC" "${F[@]}" -o "$O/rmtfs" rmtfs/{qmi_rmtfs,rmtfs,rproc,sharedmem,storage,util}.c "${L[@]}"
"$CC" "${F[@]}" -o "$O/tqftpserv" tqftpserv/tqftpserv.c tqftpserv/translate.c "${L[@]}"
