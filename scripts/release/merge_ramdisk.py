#!/usr/bin/env python3
"""Unisce due ramdisk cpio (newc) senza estrarli (conserva i nodi di dispositivo, che senza root non si
possono ricreare): parte dal ramdisk generico NUOVO di Google e ci aggiunge i nostri file dal vecchio.

Uso: merge_ramdisk.py <ramdisk nuovo> <ramdisk vecchio> <uscita .cpio>   (ingressi gzip, lz4 o non compressi)
  - se il vecchio ha init.real (pre-init di debug): init nuovo -> init.real, init <- pre-init del vecchio
  - dal vecchio si copiano anche gbos/ (busybox ecc.) e adb_keys
"""
import gzip, subprocess, sys


def load(path):
    raw = open(path, "rb").read()
    if raw[:2] == b"\x1f\x8b": raw = gzip.decompress(raw)
    elif raw[:4] in (b"\x02\x21\x4c\x18", b"\x04\x22\x4d\x18"):
        raw = subprocess.run(["lz4", "-dc", path], check=True, capture_output=True).stdout
    entries, i = [], 0
    while True:
        h = raw[i:i + 110]
        assert h[:6] in (b"070701", b"070702"), "non è un cpio newc"
        f = [int(h[6 + 8 * k:14 + 8 * k], 16) for k in range(13)]
        namesize, filesize = f[11], f[6]
        name = raw[i + 110:i + 110 + namesize - 1].decode()
        i = (i + 110 + namesize + 3) & ~3
        data = raw[i:i + filesize]; i = (i + filesize + 3) & ~3
        if name == "TRAILER!!!": break
        entries.append([name, f, data])
    return entries


def dump(entries, out):
    buf = bytearray(); ino = 300000
    for name, f, data in entries + [["TRAILER!!!", [0] * 13, b""]]:
        f = list(f); ino += 1
        f[0] = ino if name != "TRAILER!!!" else 0     # inode univoci
        f[6] = len(data); f[11] = len(name) + 1
        if name == "TRAILER!!!": f[4] = 1
        buf += b"070701" + b"".join(b"%08X" % v for v in f) + name.encode() + b"\0"
        buf += b"\0" * (-len(buf) % 4); buf += data; buf += b"\0" * (-len(buf) % 4)
    open(out, "wb").write(bytes(buf))


new, old = load(sys.argv[1]), load(sys.argv[2])
oldmap = {e[0]: e for e in old}
names = {e[0] for e in new}
if "init.real" in oldmap:
    for e in new:
        if e[0] == "init": e[0] = "init.real"
    new.append(list(oldmap["init"]))
for e in old:
    if (e[0] == "gbos" or e[0].startswith("gbos/") or e[0] == "adb_keys") and e[0] not in names:
        new.append(list(e))
new.sort(key=lambda e: e[0])
dump(new, sys.argv[3])
print(f"ramdisk: {len(new)} voci ({'pre-init di debug, ' if 'init.real' in oldmap else ''}adb_keys: {'adb_keys' in oldmap})")
