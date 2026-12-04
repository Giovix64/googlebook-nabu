#!/usr/bin/env python3
"""Aggiorna i moduli GKI dentro il ramdisk di vendor_boot per un nuovo kernel Google (stessa KMI):
  - ogni .ko che esiste anche nel nuovo system_dlkm (copia firmata di Google) viene sostituito con quello nuovo
    (le firme dei moduli GKI sono legate alla build del kernel: le vecchie verrebbero rifiutate);
  - la cartella lib/modules/<versione vecchia> diventa lib/modules/<versione nuova>;
  - i moduli di mica e i nostri (nabu) restano: la KMI è la stessa e con MODVERSIONS il kernel non
    confronta la stringa di versione.
Lavora sull'archivio cpio senza estrarlo.

Uso: swap_gki_modules.py <ramdisk vendor_boot> <cartella system_dlkm nuovo estratto> <vecchia versione> <nuova versione> <uscita .cpio>
"""
import gzip, os, sys

src, dlkm, old, new, out = sys.argv[1:6]
raw = open(src, "rb").read()
if raw[:2] == b"\x1f\x8b": raw = gzip.decompress(raw)
gki = {}
for dp, _, fs in os.walk(dlkm):
    for f in fs:
        if f.endswith(".ko"): gki[f] = os.path.join(dp, f)

entries, i = [], 0
while True:
    h = raw[i:i + 110]
    assert h[:6] in (b"070701", b"070702")
    f = [int(h[6 + 8 * k:14 + 8 * k], 16) for k in range(13)]
    name = raw[i + 110:i + 110 + f[11] - 1].decode()
    i = (i + 110 + f[11] + 3) & ~3
    data = raw[i:i + f[6]]; i = (i + f[6] + 3) & ~3
    if name == "TRAILER!!!": break
    entries.append([name, f, data])

swapped = renamed = 0
for e in entries:
    if old in e[0]: e[0] = e[0].replace(old, new); renamed += 1
    b = os.path.basename(e[0])
    is_file = (e[1][1] & 0o170000) == 0o100000           # solo file normali: i symlink restano symlink
    if b.endswith(".ko") and b in gki and is_file:
        e[2] = open(gki[b], "rb").read(); swapped += 1
    elif is_file and b in ("modules.dep", "modules.alias", "modules.symbols", "modules.load", "modules.softdep") and old.encode() in e[2]:
        e[2] = e[2].replace(old.encode(), new.encode())

buf = bytearray(); ino = 400000
for name, f, data in entries + [["TRAILER!!!", [0] * 13, b""]]:
    f = list(f); ino += 1
    f[0] = 0 if name == "TRAILER!!!" else ino
    f[6] = len(data); f[11] = len(name) + 1
    if name == "TRAILER!!!": f[4] = 1
    buf += b"070701" + b"".join(b"%08X" % v for v in f) + name.encode() + b"\0"
    buf += b"\0" * (-len(buf) % 4); buf += data; buf += b"\0" * (-len(buf) % 4)
open(out, "wb").write(bytes(buf))
# controllo: i symlink devono puntare a percorsi brevi, come prima
bad = [n for n, f, d in entries if (f[1] & 0o170000) == 0o120000 and len(d) > 4096]
if bad: raise SystemExit(f"symlink rovinati: {bad[:3]}")
print(f"vendor_boot: {swapped} moduli GKI sostituiti con quelli nuovi, {renamed} percorsi rinominati")
