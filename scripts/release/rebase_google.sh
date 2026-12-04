#!/usr/bin/env bash
# Nuova versione ufficiale di Googlebook OS (mica) sopra una release nabu esistente, senza l'ambiente
# completo di build_nabu.sh. Riapplica alle immagini Google nuove le stesse modifiche di build_nabu.sh:
#   system      Google nuovo + certificato OTA del progetto (otacerts.zip)
#   system_ext  Google nuovo + Device helper + proprietà di debug (adb)
#   product     Google nuovo + animazione di avvio Googlebook (presa dalla release) + modello Xiaomi Pad 5
#   boot        kernel della release (abbinato ai moduli di vendor_boot/system_dlkm) + ramdisk generico
#               NUOVO di Google (init_boot) + i nostri file del ramdisk (pre-init, adb_keys)
#   vendor, vendor_dlkm, system_dlkm, vendor_boot   dalla release (parte nabu, moduli del kernel)
#
# Uso: rebase_google.sh <release base> <cartella immagini Google (extract_payload.py)> <nuovo nome> <versione>
#      es. rebase_google.sh release/googlebook-nabu-v0.1.7 work/google-16833189 googlebook-nabu-v0.2.0 0.2.0
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
SRC=$(cd "$1" && pwd); G=$(cd "$2" && pwd); NAME=$3; VER=$4
W=$ROOT/work/rebase; rm -rf "$W"; mkdir -p "$W/parts"
I=$SRC; [ -d "$SRC/images" ] && I=$SRC/images
X() { fsck.erofs --extract="$2" "$1" >/dev/null 2>&1; }           # estrae un'immagine EROFS
B() { python3 -I "$ROOT/scripts/build_erofs.py" --root "$1" --meta "$2" --out "$3" | tail -1; }
M() { python3 -I "$ROOT/scripts/erofs_meta.py" "$1" > "$2"; }

echo "== partizioni della release base"
simg2img "$I"/super.img.[0-9][0-9][0-9] "$W/super.raw"
lpunpack "$W/super.raw" "$W/parts/" >/dev/null; rm "$W/super.raw"

echo "== system (Google + certificato OTA)"
M "$G/system.img" "$W/system_meta.json"; X "$G/system.img" "$W/system"
C=$W/system/system/etc/security/otacerts.zip; [ -f "$C" ] || C=$W/system/etc/security/otacerts.zip
bash "$ROOT/scripts/update/otacerts.sh" "$C"; chmod 644 "$C"
B "$W/system" "$W/system_meta.json" "$W/system.img"

echo "== system_ext (Google + Device helper + debug)"
M "$G/system_ext.img" "$W/system_ext_meta.json"; X "$G/system_ext.img" "$W/system_ext"
SE=$W/system_ext
mkdir -p "$SE/app/GbosPenStatus" && install -m 644 "$ROOT/apps/penstatus/GbosPenStatus.apk" "$SE/app/GbosPenStatus/GbosPenStatus.apk"
cat >> "$SE/etc/build.prop" <<'EOF'

# --- gbos-nabu debug ---
persist.sys.usb.config=adb
# adb anche via rete USB (gadget NCM del pre-init, tablet 172.16.42.1): adb connect 172.16.42.1:5555
service.adb.listen_addrs=tcp:5555
# DEBUG: adb senza autorizzazione (il dialogo "Consenti debug USB" serve lo schermo, che è spento)
ro.adb.secure=0
# DEBUG: log del kernel dentro logcat (logcat -b kernel), dmesg non è leggibile dalla shell
ro.logd.kernel=true
EOF
B "$SE" "$W/system_ext_meta.json" "$W/system_ext.img"

echo "== product (Google + animazione di avvio + modello)"
M "$G/product.img" "$W/product_meta.json"; X "$G/product.img" "$W/product"
PR=$W/product; mkdir -p "$W/oldproduct"; X "$W/parts/product_b.img" "$W/oldproduct"
install -m 644 "$W/oldproduct/media/bootanimation.zip" "$PR/media/bootanimation.zip"
printf '\n# --- gbos-nabu ---\nro.bootanim.set_orientation_0=ORIENTATION_90\n' >> "$PR/etc/build.prop"
sed -i -e 's/^ro.product.product.model=.*/ro.product.product.model=Xiaomi Pad 5/' \
       -e 's/^ro.product.product.manufacturer=.*/ro.product.product.manufacturer=Xiaomi/' "$PR/etc/build.prop"
printf 'ro.product.marketname=Xiaomi Pad 5 (nabu)\n' >> "$PR/etc/build.prop"
B "$PR" "$W/product_meta.json" "$W/product.img"

echo "== vendor (versione $VER)"
M "$W/parts/vendor_b.img" "$W/vendor_meta.json"; X "$W/parts/vendor_b.img" "$W/vendor"
sed -i '/^ro.vendor.gbos.version=/d' "$W/vendor/build.prop"; echo "ro.vendor.gbos.version=$VER" >> "$W/vendor/build.prop"
[ -n "${HOOK:-}" ] && bash "$HOOK" "$W/vendor" vendor
B "$W/vendor" "$W/vendor_meta.json" "$W/vendor.img"

echo "== boot (kernel della release + ramdisk generico nuovo)"
mkdir -p "$W/oldboot" "$W/newboot"
unpack_bootimg --boot_img "$I/boot.img" --out "$W/oldboot" >/dev/null
unpack_bootimg --boot_img "$G/init_boot.img" --out "$W/newboot" >/dev/null
# unione senza estrarre (il ramdisk di Google contiene nodi /dev che senza root non si ricreano)
python3 -I "$ROOT/scripts/release/merge_ramdisk.py" "$W/newboot/ramdisk" "$W/oldboot/ramdisk" "$W/ramdisk.cpio"
gzip -9 -n -c "$W/ramdisk.cpio" > "$W/ramdisk.cpio.gz"
PATCH=$(grep -m1 '^ro.build.version.security_patch=' "$W/system/system/build.prop" 2>/dev/null | cut -d= -f2 | cut -c1-7)
mkbootimg --header_version 3 --kernel "$W/oldboot/kernel" --ramdisk "$W/ramdisk.cpio.gz" \
  --os_version 17.0.0 --os_patch_level "${PATCH:-2026-11}" -o "$W/boot.img"

echo "== super"
SIZE=$((0x220000000)); GRP=$((SIZE - 4*1024*1024))
args=(--metadata-size 65536 --super-name super --metadata-slots 3 --virtual-ab --sparse --device "super:$SIZE"
      --group "google_dynamic_partitions_a:$GRP" --group "google_dynamic_partitions_b:$GRP")
for p in system system_ext product vendor system_dlkm vendor_dlkm; do
  f=$W/parts/${p}_b.img; [ -f "$W/$p.img" ] && f=$W/$p.img
  args+=(--partition "${p}_b:readonly:$(stat -c %s "$f"):google_dynamic_partitions_b" --image "${p}_b=$f"
         --partition "${p}_a:readonly:0:google_dynamic_partitions_a")
done
lpmake "${args[@]}" --output "$W/super_new.img" >/dev/null 2>&1

echo "== release $NAME"
O=$ROOT/release/$NAME; rm -rf "$O"; mkdir -p "$O/assets"
cp "$W/boot.img" "$O/boot.img"; cp "$I/vendor_boot.img" "$O/"; cp -r "$SRC/assets/." "$O/assets/"
cp "$ROOT/scripts/release/installer.html" "$ROOT/scripts/release/README.md" "$O/"
python3 -I "$ROOT/scripts/release/sparse_split.py" "$W/super_new.img" 480 "$O/super.img" >/dev/null
python3 -I - "$O" "$NAME" <<'PY'
import hashlib, json, os, sys
out, name = sys.argv[1], sys.argv[2]; files = {}
for f in sorted(os.listdir(out)):
    if not (f.endswith(".img") or f.startswith("super.img.")): continue
    h = hashlib.sha256()
    with open(os.path.join(out, f), "rb") as fh:
        for b in iter(lambda: fh.read(1 << 22), b""): h.update(b)
    files[f] = {"size": os.path.getsize(os.path.join(out, f)), "sha256": h.hexdigest()}
json.dump({"name": name, "boot": "boot.img", "vendor_boot": "vendor_boot.img",
           "super": sorted(f for f in files if f.startswith("super.img.")), "files": files},
          open(os.path.join(out, "manifest.json"), "w"), indent=1)
open(os.path.join(out, "SHA256SUMS"), "w").writelines(f"{v['sha256']}  {f}\n" for f, v in files.items())
PY
cd "$ROOT/release"; rm -f "$NAME"-part1.zip "$NAME"-part2.zip
pieces=("$NAME"/super.img.[0-9][0-9][0-9])
zip -q -0 -r "$NAME-part1.zip" "$NAME"/installer.html "$NAME"/README.md "$NAME"/SHA256SUMS "$NAME"/assets \
  "$NAME"/manifest.json "$NAME"/boot.img "$NAME"/vendor_boot.img "${pieces[@]:0:4}"
zip -q -0 -r "$NAME-part2.zip" "${pieces[@]:4}"
ls -l "$NAME"-part*.zip
