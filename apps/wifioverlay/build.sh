#!/usr/bin/env bash
# Compila l'overlay Wi-Fi (RRO statico per /vendor/overlay) -> apps/wifioverlay/GbosWifiOverlay.apk
set -euo pipefail
cd "$(dirname "$0")"
SDK=${SDK:-$HOME/Android/googlebook-nabu/work/toolchain/android-sdk}
BT=$(ls -d "$SDK"/build-tools/* | sort -V | tail -1); AJ=$(ls -d "$SDK"/platforms/android-* | sort -V | tail -1)/android.jar
KS=$HOME/.config/googlebook-nabu/apk.keystore
rm -rf build && mkdir -p build
"$BT/aapt2" compile --dir res -o build/res.zip
"$BT/aapt2" link -I "$AJ" --manifest AndroidManifest.xml -o build/unsigned.apk build/res.zip
"$BT/zipalign" -f 4 build/unsigned.apk build/aligned.apk
"$BT/apksigner" sign --ks "$KS" --ks-pass pass:gbosgbos --out GbosWifiOverlay.apk build/aligned.apk
ls -l GbosWifiOverlay.apk
