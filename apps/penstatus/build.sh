#!/usr/bin/env bash
# Compila l'app Device helper (com.gbos.penstatus) con gli strumenti dell'SDK, senza Gradle.
#   SDK=<android-sdk> apps/penstatus/build.sh   ->  apps/penstatus/GbosPenStatus.apk
# Aggiornamenti: la chiave pubblica (scripts/update/update_pub.pem) e le credenziali di sola lettura
# (~/.config/googlebook-nabu/storagebox.conf + storagebox-read.conf) finiscono negli asset dell'APK,
# mai nel repository.
set -euo pipefail
cd "$(dirname "$0")"
SDK=${SDK:-$HOME/Android/googlebook-nabu/work/toolchain/android-sdk}
BT=$(ls -d "$SDK"/build-tools/* | sort -V | tail -1); AJ=$(ls -d "$SDK"/platforms/android-* | sort -V | tail -1)/android.jar
CONF=$HOME/.config/googlebook-nabu
mkdir -p assets
openssl pkey -pubin -in ../../scripts/update/update_pub.pem -outform DER -out assets/update_pub.der
if [ -f "$CONF/storagebox-read.conf" ]; then
  # shellcheck disable=SC1091
  . "$CONF/storagebox.conf"; . "$CONF/storagebox-read.conf"
  printf 'url=%s\nuser=%s\npass=%s\n' "$SB_READ_URL" "$SB_READ_USER" "$SB_READ_PASS" > assets/update.conf
else
  echo "ATTENZIONE: manca $CONF/storagebox-read.conf: l'app non controllerà gli aggiornamenti"; : > assets/update.conf
fi
[ -f debug.keystore ] || keytool -genkeypair -keystore debug.keystore -storepass gbosgbos -keypass gbosgbos \
  -alias gbos -keyalg RSA -keysize 2048 -validity 10000 -dname "CN=gbos-nabu" >/dev/null 2>&1
rm -rf build && mkdir -p build/gen build/classes build/dex
"$BT/aapt2" compile --dir res -o build/res.zip
"$BT/aapt2" link -I "$AJ" --manifest AndroidManifest.xml -A assets -o build/base.apk --java build/gen build/res.zip
javac -source 11 -target 11 -classpath "$AJ" -d build/classes $(find src build/gen -name '*.java') 2>&1 | grep -v warning || true
"$BT/d8" --min-api 31 --lib "$AJ" --output build/dex $(find build/classes -name '*.class')
cp build/base.apk build/unsigned.apk && (cd build/dex && zip -q ../unsigned.apk classes.dex)
"$BT/zipalign" -f 4 build/unsigned.apk build/aligned.apk
"$BT/apksigner" sign --ks debug.keystore --ks-pass pass:gbosgbos --out GbosPenStatus.apk build/aligned.apk
ls -l GbosPenStatus.apk
