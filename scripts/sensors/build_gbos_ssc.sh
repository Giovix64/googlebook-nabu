#!/usr/bin/env bash
# gbos-ssc statico per ARM64 (client SSC: accelerometro -> rotazione automatica). Output: work/sensors/gbos-ssc
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../.." && pwd); mkdir -p "$ROOT/work/sensors"
aarch64-linux-gnu-gcc -static -O2 -Wall -Wno-unused-parameter -o "$ROOT/work/sensors/gbos-ssc" "$ROOT/scripts/sensors/gbos-ssc.c" -lm
ls -l "$ROOT/work/sensors/gbos-ssc"
