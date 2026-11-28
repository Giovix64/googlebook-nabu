#!/usr/bin/env bash
# Piccoli fix senza ricostruire tutto: prende una release esistente (cartella con super.img.NNN),
# estrae la partizione vendor, esegue uno script di modifica su di essa, ricompone super e crea una
# nuova release (cartella + manifest + SHA256SUMS + 2 zip). Servono solo android-tools ed erofs-utils.
#
# Uso: patch_release.sh <cartella release> <nuovo nome, es. googlebook-nabu-v0.1.2> <script.sh>
#      lo script riceve in $1 la cartella estratta di vendor (es. aggiunge righe a etc/selinux/...)
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
SRC=$(cd "$1" && pwd); NAME=$2; HOOK=$(realpath "$3")
W=$ROOT/work/repack; rm -rf "$W"; mkdir -p "$W/parts"
I=$SRC; [ -d "$SRC/images" ] && I=$SRC/images
echo "== super dai pezzi"; simg2img "$I"/super.img.[0-9][0-9][0-9] "$W/super.raw"
lpunpack "$W/super.raw" "$W/parts/" >/dev/null
echo "== vendor"; python3 -I "$ROOT/scripts/erofs_meta.py" "$W/parts/vendor_b.img" > "$W/vendor_meta.json"
fsck.erofs --extract="$W/vendor" "$W/parts/vendor_b.img" >/dev/null 2>&1
bash "$HOOK" "$W/vendor"
python3 -I "$ROOT/scripts/build_erofs.py" --root "$W/vendor" --meta "$W/vendor_meta.json" --out "$W/vendor_new.img" | tail -1
echo "== super"
SIZE=$((0x220000000)); GRP=$((SIZE - 4*1024*1024))
args=(--metadata-size 65536 --super-name super --metadata-slots 3 --virtual-ab --sparse --device "super:$SIZE"
      --group "google_dynamic_partitions_a:$GRP" --group "google_dynamic_partitions_b:$GRP")
for p in system system_ext product vendor system_dlkm vendor_dlkm; do
  f=$W/parts/${p}_b.img; [ $p = vendor ] && f=$W/vendor_new.img
  args+=(--partition "${p}_b:readonly:$(stat -c %s "$f"):google_dynamic_partitions_b" --image "${p}_b=$f"
         --partition "${p}_a:readonly:0:google_dynamic_partitions_a")
done
lpmake "${args[@]}" --output "$W/super_new.img" >/dev/null 2>&1
echo "== release"
O=$ROOT/release/$NAME; rm -rf "$O"; mkdir -p "$O/assets"
cp "$I/boot.img" "$I/vendor_boot.img" "$O/"; cp -r "$SRC/assets/." "$O/assets/"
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
zip -q -0 -r "$NAME-part1.zip" "$NAME"/installer.html "$NAME"/README.md "$NAME"/SHA256SUMS "$NAME"/assets \
  "$NAME"/manifest.json "$NAME"/boot.img "$NAME"/vendor_boot.img "$NAME"/super.img.00[0-3]
zip -q -0 -r "$NAME-part2.zip" "$NAME"/super.img.00[4-9]
ls -l "$NAME"-part*.zip
