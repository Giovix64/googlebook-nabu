#!/bin/sh
# Runs as droid, under the Debian root. Android never opens this FIFO.
set -eu
umask 077
run=/run/user/5900
export XDG_RUNTIME_DIR=$run PULSE_RUNTIME_PATH=$run/gbos-pulse-runtime
fifo=$run/gbos-pcm
[ -p "$fifo" ] || mkfifo -m 600 "$fifo"
mkdir -p "$PULSE_RUNTIME_PATH"
while :; do
  if ! pulseaudio --check; then
    rm -f "$run/gbos-pulse"
    pulseaudio -nF /usr/local/lib/gbos/pulse.pa --daemonize=yes --exit-idle-time=-1 || { sleep 5; continue; }
  fi
  /usr/local/lib/gbos/gbos-audio-relay "$fifo" "gbos-linux-audio-$1" "$1" || :
  sleep 2
done
