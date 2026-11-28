#!/usr/bin/env bash
# Prepara la release di Googlebook OS per Xiaomi Pad 5 (nabu):
#   release/googlebook-nabu-<data>/{installer.html, assets/, images/, README.md}  (solo installer web)
# images/: boot.img, vendor_boot.img, super.img.NNN (super sparse diviso in pezzi < 480 MiB: sotto
# max-download-size del bootloader e sotto i 2 GB per file di GitHub), manifest.json (dimensioni + sha256).
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
SRC=$ROOT/work/nabu-android
NAME=googlebook-nabu-$(date +%Y%m%d)
OUT=$ROOT/release/$NAME
rm -rf "$OUT"; mkdir -p "$OUT/images" "$OUT/assets"
cp "$SRC/boot.img" "$SRC/vendor_boot.img" "$OUT/images/"
python3 -I "$ROOT/scripts/release/sparse_split.py" "$SRC/super.img" 480 "$OUT/images/super.img" >/dev/null
cp "$ROOT/scripts/release/installer.html" "$OUT/"
cp "$ROOT/scripts/release/README.md" "$OUT/"
python3 -I - "$(ls "$ROOT"/work/wallpaper/cache/b41976fa*.bin)" "$OUT/assets/spark.jpg" <<'PY'
import sys; from PIL import Image
im = Image.open(sys.argv[1]); im.thumbnail((1920, 1920)); im.save(sys.argv[2], quality=85)
PY
python3 -I - "$OUT" "$NAME" <<'PY'
import hashlib, json, os, sys
out, name = sys.argv[1], sys.argv[2]
img = os.path.join(out, "images")
files = {}
for f in sorted(os.listdir(img)):
    h = hashlib.sha256()
    with open(os.path.join(img, f), "rb") as fh:
        for b in iter(lambda: fh.read(1 << 22), b""): h.update(b)
    files[f] = {"size": os.path.getsize(os.path.join(img, f)), "sha256": h.hexdigest()}
m = {"name": name, "boot": "boot.img", "vendor_boot": "vendor_boot.img",
     "super": sorted(f for f in files if f.startswith("super.img.")), "files": files}
json.dump(m, open(os.path.join(img, "manifest.json"), "w"), indent=1)
with open(os.path.join(out, "SHA256SUMS"), "w") as s:
    for f, v in files.items(): s.write(f"{v['sha256']}  images/{f}\n")
print(name, len(files), "file")
PY
du -sh "$OUT"
