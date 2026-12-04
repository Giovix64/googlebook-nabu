#!/usr/bin/env bash
# Compila l'app delle finestre Linux (com.gbos.linuxwindows) senza Gradle -> apps/linuxwin/GbosLinuxWindows.apk
# Stessa chiave del Device helper (permesso com.gbos.linuxwindows.BIND di firma).
set -euo pipefail
cd "$(dirname "$0")"
SDK=${SDK:-$HOME/Android/googlebook-nabu/work/toolchain/android-sdk}
BT=$(ls -d "$SDK"/build-tools/* | sort -V | tail -1); AJ=$(ls -d "$SDK"/platforms/android-* | sort -V | tail -1)/android.jar
KS=$HOME/.config/googlebook-nabu/apk.keystore
[ -f "$KS" ] || { echo "manca $KS"; exit 1; }
rm -rf build && mkdir -p build/gen build/classes build/dex
"$BT/aapt2" compile --dir res -o build/res.zip
"$BT/aapt2" link -I "$AJ" --manifest AndroidManifest.xml -o build/base.apk --java build/gen build/res.zip
javac -source 11 -target 11 -nowarn -classpath "$AJ" -d build/classes $(find src build/gen -name '*.java')
"$BT/d8" --min-api 31 --lib "$AJ" --output build/dex $(find build/classes -name '*.class')
cp build/base.apk build/unsigned.apk && (cd build/dex && zip -q ../unsigned.apk classes.dex)
"$BT/zipalign" -f 4 build/unsigned.apk build/aligned.apk
"$BT/apksigner" sign --ks "$KS" --ks-pass pass:gbosgbos --out GbosLinuxWindows.apk build/aligned.apk
ls -l GbosLinuxWindows.apk
