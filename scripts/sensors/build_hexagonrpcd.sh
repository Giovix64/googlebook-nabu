#!/usr/bin/env bash
# hexagonrpcd e qrtr-lookup statici per ARM64 (servizio gbos-sensors, vedi gbos-sensors.sh).
# Sorgenti: https://github.com/linux-msm/hexagonrpc (da7a374) e https://github.com/linux-msm/qrtr (29e36ae),
# clonati in work/src/. Output: work/sensors/{hexagonrpcd,qrtr-lookup}
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../.." && pwd); O=$ROOT/work/sensors; mkdir -p "$O"
H=$ROOT/work/src/hexagonrpc; Q=$ROOT/work/src/qrtr
aarch64-linux-gnu-gcc -static -O2 -Wall -Wno-unused-parameter -I"$H/include" -I"$H/hexagonrpcd" -o "$O/hexagonrpcd" \
  "$H"/hexagonrpcd/*.c "$H"/hexagonrpcd/interface/*.c "$H"/libhexagonrpc/*.c "$H"/libhexagonrpc/interface/*.c
aarch64-linux-gnu-gcc -static -O2 -I"$Q/include" -I"$Q/lib" -o "$O/qrtr-lookup" "$Q/src/lookup.c" "$Q"/lib/*.c
ls -l "$O"
