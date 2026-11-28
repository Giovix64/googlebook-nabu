#!/usr/bin/env bash
# Compila Turnip (Vulkan Mesa per Adreno) per Android arm64 con backend kernel msm DRM.
# Output: work/mesa-build-android/src/freedreno/vulkan/libvulkan_freedreno.so (HAL Android, simbolo HMI)
# Dipendenze dinamiche solo LLNDK (libhardware, liblog, libnativewindow, libsync): libc++, zlib e
# libdrm sono statiche, perché dal namespace dell'APEX Vulkan libz.so/libc++_shared.so non si vedono.
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
export PATH=$ROOT/work/toolchain/mesa-venv/bin:$PATH   # mako, pyyaml, packaging
B=$ROOT/work/mesa-build-android
cd "$ROOT/work/src/mesa"
[ -f "$B/build.ninja" ] || PKG_CONFIG_LIBDIR=/nonexistent meson setup "$B" \
  --cross-file "$ROOT/scripts/gpu/android-arm64.cross" -Dbuildtype=release \
  -Dplatforms=android -Dandroid-stub=true -Dplatform-sdk-version=34 -Dandroid-libbacktrace=disabled \
  -Dvulkan-drivers=freedreno -Dfreedreno-kmds=msm -Dgallium-drivers= -Dopengl=false \
  -Dgles1=disabled -Dgles2=disabled -Degl=disabled -Dglx=disabled -Dgbm=disabled -Dllvm=disabled \
  -Dvulkan-beta=true -Dallow-fallback-for=libdrm --force-fallback-for=zlib,expat \
  -Dzlib:default_library=static -Dlibdrm:default_library=static \
  -Dcpp_link_args=-static-libstdc++ -Dc_link_args=-static-libstdc++
command ninja -C "$B" src/freedreno/vulkan/libvulkan_freedreno.so
ls -l "$B/src/freedreno/vulkan/libvulkan_freedreno.so"
