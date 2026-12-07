#!/usr/bin/env bash
# Rebase di una release nabu su una nuova build Google, riportando TUTTE le nostre modifiche (build_nabu + hook):
#   system, system_ext, product = Google nuovo + (nostra release - Google vecchio)   (carry_changes.py)
#   boot = kernel della release + ramdisk generico nuovo di Google (init_boot) + i nostri file del ramdisk
#   vendor, vendor_dlkm, system_dlkm, vendor_boot = dalla release (parte nabu)
# Uso: rebase_carry.sh <release base> <immagini Google vecchie> <immagini Google nuove> <nuovo nome>
#   es. rebase_carry.sh release/googlebook-nabu-v1.0.6 work/google-ota/nov-286/img work/google-ota/dec-301/img \
#         googlebook-nabu-v1.0.6-dec
#   Poi la versione si cambia con patch_release.sh (hook vX.sh) come sempre.
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
SRC=$(cd "$1" && pwd); G0=$(cd "$2" && pwd); G1=$(cd "$3" && pwd); NAME=$4
W=$ROOT/work/rebase-carry; rm -rf "$W"; mkdir -p "$W/parts"
I=$SRC; [ -d "$SRC/images" ] && I=$SRC/images
X() { fsck.erofs --extract="$2" "$1" >/dev/null 2>&1; }
M() { python3 -I "$ROOT/scripts/erofs_meta.py" "$1" > "$2"; }

echo "== partizioni della release base"
simg2img "$I"/super.img.[0-9][0-9][0-9] "$W/super.raw"
lpunpack "$W/super.raw" "$W/parts/" >/dev/null; rm "$W/super.raw"

for p in system system_ext product; do
  echo "== $p"
  M "$G0/$p.img" "$W/$p.g0.json"; X "$G0/$p.img" "$W/$p.g0"
  M "$W/parts/${p}_b.img" "$W/$p.us.json"; X "$W/parts/${p}_b.img" "$W/$p.us"
  M "$G1/$p.img" "$W/$p.g1.json"; X "$G1/$p.img" "$W/$p.g1"
  python3 -I "$ROOT/scripts/release/carry_changes.py" "$W/$p.g0" "$W/$p.g0.json" "$W/$p.us" "$W/$p.us.json" \
    "$W/$p.g1" "$W/$p.g1.json" "$W/$p.json"
  python3 -I "$ROOT/scripts/build_erofs.py" --root "$W/$p.g1" --meta "$W/$p.json" --out "$W/$p.img" | head -1
  rm -rf "$W/$p.g0" "$W/$p.us"
done

echo "== boot (kernel della release + ramdisk generico nuovo)"
mkdir -p "$W/oldboot" "$W/newboot"
unpack_bootimg --boot_img "$I/boot.img" --out "$W/oldboot" >/dev/null
unpack_bootimg --boot_img "$G1/init_boot.img" --out "$W/newboot" >/dev/null
python3 -I "$ROOT/scripts/release/merge_ramdisk.py" "$W/newboot/ramdisk" "$W/oldboot/ramdisk" "$W/ramdisk.cpio"
gzip -9 -n -c "$W/ramdisk.cpio" > "$W/ramdisk.cpio.gz"
PATCH=$(grep -m1 '^ro.build.version.security_patch=' "$W/system.g1/system/build.prop" | cut -d= -f2 | cut -c1-7)
mkbootimg --header_version 3 --kernel "$W/oldboot/kernel" --ramdisk "$W/ramdisk.cpio.gz" \
  --os_version 17.0.0 --os_patch_level "$PATCH" -o "$W/boot.img"
echo "   patch level $PATCH"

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
cp "$SRC/installer.html" "$SRC/README.md" "$O/"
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
rm -rf "$W"
echo "== fatto: release/$NAME"
