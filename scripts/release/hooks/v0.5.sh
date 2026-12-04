#!/usr/bin/env bash
set -euo pipefail
D=$1
H=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$H/../../.." && pwd)
export GBOS_VER=0.5NT
bash "$H/version.sh" "$@"
case $2 in
  vendor)
    install -m 755 "$ROOT/scripts/linux/gbos-linux.sh" "$D/bin/gbos-linux.sh"
    P=$D/etc/gbos-linux
    install -m 755 "$ROOT/scripts/linux/gbos-audio.sh" "$P/"
    install -m 644 "$ROOT/scripts/linux/pulse.pa" "$P/"
    "${CC_AARCH64:-aarch64-linux-gnu-gcc}" -Wall -Wextra -Werror -O2 -static \
      "$ROOT/scripts/linux/gbos-audio-relay.c" -o "$P/gbos-audio-relay" ;;
  system_ext)
    install -m 644 "${GBOS_DEVICE_HELPER_APK:?}" "$D/priv-app/GbosPenStatus/GbosPenStatus.apk" ;;
esac
