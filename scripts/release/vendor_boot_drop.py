#!/usr/bin/env python3
"""Toglie moduli dall'elenco di caricamento del primo stadio (lib/modules/modules.load) nel ramdisk di
vendor_boot, senza estrarlo (i file .ko restano: si possono caricare dopo).
Uso: vendor_boot_drop.py <ramdisk> <uscita .cpio> [modulo.ko ...] [+percorso/nel/ramdisk=file/sul/pc ...]
     le voci "+..." aggiungono (o sostituiscono) file nel ramdisk, es. +lib/firmware/regulatory.db=regulatory.db"""
import gzip, sys

src, out = sys.argv[1], sys.argv[2]
drop = {a for a in sys.argv[3:] if not a.startswith("+")}
add = dict(a[1:].split("=", 1) for a in sys.argv[3:] if a.startswith("+"))
raw = open(src, "rb").read()
if raw[:2] == b"\x1f\x8b": raw = gzip.decompress(raw)
entries, i = [], 0
while True:
    h = raw[i:i + 110]
    f = [int(h[6 + 8 * k:14 + 8 * k], 16) for k in range(13)]
    name = raw[i + 110:i + 110 + f[11] - 1].decode()
    i = (i + 110 + f[11] + 3) & ~3
    data = raw[i:i + f[6]]; i = (i + f[6] + 3) & ~3
    if name == "TRAILER!!!": break
    entries.append([name, f, data])
removed = 0
for e in entries:
    if e[0] == "lib/modules/modules.load":
        lines = e[2].decode().splitlines()
        keep = [l for l in lines if l.strip().split("/")[-1] not in drop]
        removed = len(lines) - len(keep)
        e[2] = ("\n".join(keep) + "\n").encode()
for path, local in add.items():
    data = open(local, "rb").read()
    old = [e for e in entries if e[0] == path]
    if old: old[0][2] = data
    else:
        assert any(e[0] == path.rsplit("/", 1)[0] for e in entries), f"manca la cartella di {path}"
        entries.append([path, [0, 0o100644, 0, 0, 1, 0, len(data), 0, 0, 0, 0, len(path) + 1, 0], data])
    print(f"vendor_boot: {'sostituito' if old else 'aggiunto'} {path}")
entries.sort(key=lambda e: e[0])
buf = bytearray(); ino = 500000
for name, f, data in entries + [["TRAILER!!!", [0] * 13, b""]]:
    f = list(f); ino += 1
    f[0] = 0 if name == "TRAILER!!!" else ino
    f[6] = len(data); f[11] = len(name) + 1
    if name == "TRAILER!!!": f[4] = 1
    buf += b"070701" + b"".join(b"%08X" % v for v in f) + name.encode() + b"\0"
    buf += b"\0" * (-len(buf) % 4); buf += data; buf += b"\0" * (-len(buf) % 4)
open(out, "wb").write(bytes(buf))
if drop and removed != len(drop): raise SystemExit(f"tolti {removed} moduli invece di {len(drop)}: controlla i nomi")
if drop: print(f"vendor_boot: tolti dal primo stadio {sorted(drop)}")
