#!/usr/bin/env bash
# libcamera v0.7.0 per Android arm64 (NDK r27c): pipeline "simple" + IPA simple (ISP software), più gbos-libcam.
# Sorgenti: work/src/libcamera (git.libcamera.org, tag v0.7.0) con:
#   - patch nabu-camera libcamera-0.7.0-ov8856-ov13b10-sensor-helper.patch
#   - thread.cpp: sched_setaffinity(pthread_gettid_np) al posto di pthread_setaffinity_np (bionic)
#   - process.cpp: clone3 senza CLONE_NEWUSER|CLONE_NEWNET (niente user namespace nel GKI)
# Sul tablet: LIBCAMERA_SOFTISP_MODE=cpu (l'ISP su GPU usa EGL_PLATFORM_SURFACELESS_MESA, non disponibile su Android).
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../.." && pwd); SRC=$ROOT/work/src/libcamera; B=$ROOT/work/src/libcamera-build
export PATH=$ROOT/work/toolchain/pyvenv/bin:$PATH        # pyyaml, jinja2, ply per la generazione del codice
X=$ROOT/work/src/libcamera-extra/include                  # drm_fourcc.h/drm.h/drm_mode.h dal kernel (uapi)
[ -d "$B" ] || meson setup "$B" "$SRC" --cross-file "$ROOT/scripts/gpu/android-arm64.cross" --buildtype=release \
  -Dprefix=/vendor -Dlibdir=lib64 -Dpipelines=simple -Dipas=simple -Dcam=disabled -Dqcam=disabled -Dgstreamer=disabled \
  -Dpycamera=disabled -Dv4l2=false -Dtracing=disabled -Ddocumentation=disabled -Dtest=false -Dlc-compliance=disabled \
  -Dudev=disabled -Dandroid=disabled -Dlibunwind=disabled \
  -Dcpp_args="-I$X -I$X/libdrm" -Dc_args="-I$X" -Dcpp_link_args="-lEGL -lGLESv2"
ninja -C "$B"
NDK=$ROOT/work/toolchain/android-ndk-r27c/toolchains/llvm/prebuilt/linux-x86_64
mkdir -p "$ROOT/work/camera/libcamera"
"$NDK/bin/aarch64-linux-android34-clang++" -std=c++17 -O2 -I"$SRC/include" -I"$B/include" \
  -o "$ROOT/work/camera/libcamera/gbos-libcam" "$ROOT/scripts/camera/gbos-libcam.cpp" \
  -L"$B/src/libcamera" -L"$B/src/libcamera/base" -lcamera -lcamera-base
ls -l "$B/src/libcamera/libcamera.so" "$B/src/ipa/simple/ipa_soft_simple.so" "$ROOT/work/camera/libcamera/gbos-libcam"
