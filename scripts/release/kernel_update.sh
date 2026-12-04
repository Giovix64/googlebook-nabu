#!/usr/bin/env bash
# Kernel Google nuovo (stessa KMI) sopra una release nabu:
#   boot         kernel nuovo (estratto dalla boot.img di Google, ricompresso gzip come in build_nabu.sh)
#                + ramdisk della release
#   system_dlkm  quello nuovo di Google (moduli GKI firmati per il kernel nuovo)
#   vendor_boot  stesso DTB e cmdline; nel ramdisk le copie dei moduli GKI sostituite con le nuove e la
#                cartella lib/modules/<versione> rinominata (scripts/release/swap_gki_modules.py)
#   resto        dalla release
# Prima di usarlo: confrontare la KMI (CRC dei simboli dei moduli GKI vecchi e nuovi devono coincidere).
#
# Uso: kernel_update.sh <release base> <cartella immagini Google> <nuovo nome> <versione>
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
SRC=$(cd "$1" && pwd); G=$(cd "$2" && pwd); NAME=$3; VER=$4
W=$ROOT/work/kernel-update; rm -rf "$W"; mkdir -p "$W/parts"
I=$SRC; [ -d "$SRC/images" ] && I=$SRC/images

echo "== partizioni della release base"
simg2img "$I"/super.img.[0-9][0-9][0-9] "$W/super.raw"
lpunpack "$W/super.raw" "$W/parts/" >/dev/null; rm "$W/super.raw"
cp "$G/system_dlkm.img" "$W/system_dlkm.img"
mkdir -p "$W/dlkm"; fsck.erofs --extract="$W/dlkm" "$G/system_dlkm.img" >/dev/null 2>&1

echo "== vendor (versione $VER)"
python3 -I "$ROOT/scripts/erofs_meta.py" "$W/parts/vendor_b.img" > "$W/vendor_meta.json"
fsck.erofs --extract="$W/vendor" "$W/parts/vendor_b.img" >/dev/null 2>&1
sed -i '/^ro.vendor.gbos.version=/d' "$W/vendor/build.prop"; echo "ro.vendor.gbos.version=$VER" >> "$W/vendor/build.prop"
[ -n "${HOOK:-}" ] && bash "$HOOK" "$W/vendor" vendor
python3 -I "$ROOT/scripts/build_erofs.py" --root "$W/vendor" --meta "$W/vendor_meta.json" --out "$W/vendor.img" | tail -1

echo "== kernel"
mkdir -p "$W/oldboot" "$W/gboot"
unpack_bootimg --boot_img "$I/boot.img" --out "$W/oldboot" >/dev/null
unpack_bootimg --boot_img "$G/boot.img" --out "$W/gboot" >/dev/null
{ lz4 -dc "$W/gboot/kernel" 2>/dev/null || gzip -dc "$W/gboot/kernel" 2>/dev/null || cat "$W/gboot/kernel"; } > "$W/Image"
head -c 64 "$W/Image" | grep -aq "ARMd" || { echo "kernel Google non decompresso"; exit 1; }
{ gzip -dc "$W/oldboot/kernel" 2>/dev/null || lz4 -dc "$W/oldboot/kernel" 2>/dev/null || cat "$W/oldboot/kernel"; } > "$W/Image.old"
OLDREL=$(grep -a -o -m1 -E "Linux version [^ ]+" "$W/Image.old" | head -1 | cut -d" " -f3 || true)
NEWREL=$(grep -a -o -m1 -E "Linux version [^ ]+" "$W/Image" | head -1 | cut -d" " -f3 || true)
echo "   $OLDREL -> $NEWREL"
[ -n "$OLDREL" ] && [ -n "$NEWREL" ] || { echo "versione del kernel non trovata"; exit 1; }
gzip -9 -n -c "$W/Image" > "$W/Image.gz"
mkbootimg --header_version 3 --kernel "$W/Image.gz" --ramdisk "$W/oldboot/ramdisk" \
  --os_version 17.0.0 --os_patch_level "${PATCH:-2026-11}" -o "$W/boot.img"

echo "== vendor_boot (moduli GKI nuovi)"
mkdir -p "$W/vb"
eval "VBARGS=($(unpack_bootimg --boot_img "$I/vendor_boot.img" --out "$W/vb" --format=mkbootimg))"
python3 -I "$ROOT/scripts/release/swap_gki_modules.py" "$W/vb/vendor_ramdisk" "$W/dlkm" "$OLDREL" "$NEWREL" "$W/vendor_ramdisk.cpio"
gzip -9 -n -c "$W/vendor_ramdisk.cpio" > "$W/vendor_ramdisk.cpio.gz"
# stessi parametri di prima (DTB, cmdline, indirizzi), cambia solo il ramdisk
for k in "${!VBARGS[@]}"; do [ "${VBARGS[$k]}" = --vendor_ramdisk ] && VBARGS[$((k + 1))]=$W/vendor_ramdisk.cpio.gz; done
mkbootimg "${VBARGS[@]}" --vendor_boot "$W/vendor_boot.img"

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
cp "$W/boot.img" "$W/vendor_boot.img" "$O/"; cp -r "$SRC/assets/." "$O/assets/"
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
