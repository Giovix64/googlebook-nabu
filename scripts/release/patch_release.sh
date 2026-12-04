#!/usr/bin/env bash
# Piccoli fix senza ricostruire tutto: prende una release esistente (cartella con super.img.NNN),
# estrae la partizione vendor, esegue uno script di modifica su di essa, ricompone super e crea una
# nuova release (cartella + manifest + SHA256SUMS + 2 zip). Servono solo android-tools ed erofs-utils.
#
# Uso: patch_release.sh <cartella release> <nuovo nome, es. googlebook-nabu-v0.1.2> <script.sh>
#      lo script riceve in $1 la cartella estratta di una partizione e in $2 il suo nome
#      PARTS="vendor system_ext" (variabile d'ambiente, predefinito: vendor) sceglie le partizioni da modificare
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
SRC=$(cd "$1" && pwd); NAME=$2; HOOK=$(realpath "$3")
if [ -n "${GBOS_REPACK_DIR:-}" ]; then
  W=$GBOS_REPACK_DIR
  mkdir -- "$W"
  mkdir -- "$W/parts"
else
  W=$ROOT/work/repack; rm -rf "$W"; mkdir -p "$W/parts"
fi
I=$SRC; [ -d "$SRC/images" ] && I=$SRC/images
echo "== super dai pezzi"; simg2img "$I"/super.img.[0-9][0-9][0-9] "$W/super.raw"
lpunpack "$W/super.raw" "$W/parts/" >/dev/null
PARTS=${PARTS:-vendor}
for p in $PARTS; do
  echo "== $p"; python3 -I "$ROOT/scripts/erofs_meta.py" "$W/parts/${p}_b.img" > "$W/${p}_meta.json"
  fsck.erofs --extract="$W/$p" "$W/parts/${p}_b.img" >/dev/null 2>&1
  bash "$HOOK" "$W/$p" "$p"
  python3 -I "$ROOT/scripts/build_erofs.py" --root "$W/$p" --meta "$W/${p}_meta.json" --out "$W/${p}_new.img" | tail -1
done
echo "== super"
SIZE=$((0x220000000)); GRP=$((SIZE - 4*1024*1024))
args=(--metadata-size 65536 --super-name super --metadata-slots 3 --virtual-ab --sparse --device "super:$SIZE"
      --group "google_dynamic_partitions_a:$GRP" --group "google_dynamic_partitions_b:$GRP")
for p in system system_ext product vendor system_dlkm vendor_dlkm; do
  f=$W/parts/${p}_b.img; [ -f "$W/${p}_new.img" ] && f=$W/${p}_new.img
  args+=(--partition "${p}_b:readonly:$(stat -c %s "$f"):google_dynamic_partitions_b" --image "${p}_b=$f"
         --partition "${p}_a:readonly:0:google_dynamic_partitions_a")
done
lpmake "${args[@]}" --output "$W/super_new.img" >/dev/null 2>&1
echo "== release"
O=$ROOT/release/$NAME
if [ -n "${GBOS_REPACK_DIR:-}" ]; then mkdir -- "$O"; else rm -rf "$O"; fi
mkdir -p "$O/assets"
cp "$I/boot.img" "$I/vendor_boot.img" "$O/"; cp -r "$SRC/assets/." "$O/assets/"
# VB_DROP="mod.ko ... +percorso=file ...": nel ramdisk di vendor_boot toglie moduli dal primo stadio e/o
# aggiunge file (stesso DTB e cmdline), vedi vendor_boot_drop.py
if [ -n "${VB_DROP:-}" ]; then
  mkdir -p "$W/vb"
  eval "VBARGS=($(unpack_bootimg --boot_img "$I/vendor_boot.img" --out "$W/vb" --format=mkbootimg))"
  python3 -I "$ROOT/scripts/release/vendor_boot_drop.py" "$W/vb/vendor_ramdisk" "$W/vb/ramdisk.cpio" $VB_DROP
  gzip -9 -n -c "$W/vb/ramdisk.cpio" > "$W/vb/ramdisk.cpio.gz"
  for k in "${!VBARGS[@]}"; do [ "${VBARGS[$k]}" = --vendor_ramdisk ] && VBARGS[$((k + 1))]=$W/vb/ramdisk.cpio.gz; done
  mkbootimg "${VBARGS[@]}" --vendor_boot "$O/vendor_boot.img"
fi
# BOOT_KERNEL=<Image>: kernel nuovo in boot.img (gzip come build_nabu.sh), ramdisk e parametri invariati
if [ -n "${BOOT_KERNEL:-}" ]; then
  mkdir -p "$W/bootk"
  eval "BKARGS=($(unpack_bootimg --boot_img "$I/boot.img" --out "$W/bootk" --format=mkbootimg))"
  gzip -9 -n -c "$BOOT_KERNEL" > "$W/bootk/Image.gz"
  for k in "${!BKARGS[@]}"; do [ "${BKARGS[$k]}" = --kernel ] && BKARGS[$((k + 1))]=$W/bootk/Image.gz; done
  mkbootimg "${BKARGS[@]}" -o "$O/boot.img"
fi
# VB_DTB=<file.dtb>: sostituisce il DTB di vendor_boot (ramdisk e cmdline invariati), vedi vendor_boot_dtb.py
if [ -n "${VB_DTB:-}" ]; then
  python3 -I "$ROOT/scripts/release/vendor_boot_dtb.py" "$O/vendor_boot.img" "$VB_DTB" "$W/vb_dtb.img"
  mv "$W/vb_dtb.img" "$O/vendor_boot.img"
fi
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
cd "$ROOT/release"
if [ -n "${GBOS_REPACK_DIR:-}" ]; then
  for z in "$NAME"-part1.zip "$NAME"-part2.zip; do
    [ ! -e "$z" ] && [ ! -L "$z" ] || { printf 'Archivio già presente: %s\n' "$z" >&2; exit 1; }
  done
else
  rm -f "$NAME"-part1.zip "$NAME"-part2.zip
fi
zip -q -0 -r "$NAME-part1.zip" "$NAME"/installer.html "$NAME"/README.md "$NAME"/SHA256SUMS "$NAME"/assets \
  "$NAME"/manifest.json "$NAME"/boot.img "$NAME"/vendor_boot.img "$NAME"/super.img.00[0-3]
zip -q -0 -r "$NAME-part2.zip" "$NAME"/super.img.00[4-9]
ls -l "$NAME"-part*.zip
