#!/usr/bin/env python3
"""Sostituisce il DTB in un vendor_boot.img con header v3 (ramdisk, cmdline e indirizzi invariati).
Uso: vendor_boot_dtb.py <vendor_boot.img> <nuovo.dtb> <uscita.img>
Layout v3: header (header_size) | vendor ramdisk | dtb, ogni sezione allineata a page_size."""
import struct, sys

src, dtb_path, out = sys.argv[1:4]
d = bytearray(open(src, "rb").read())
assert d[:8] == b"VNDRBOOT", "non è un vendor_boot"
ver, page, _kaddr, _raddr, rsize = struct.unpack("<5I", d[8:28])
assert ver == 3, f"header v{ver}: gestito solo v3"
o = 28 + 2048 + 4 + 16                                  # cmdline, tags_addr, name
hsize, dtbsize = struct.unpack("<2I", d[o:o + 8])
al = lambda x: (x + page - 1) // page * page
dtb_off = al(hsize) + al(rsize)
old = bytes(d[dtb_off:dtb_off + dtbsize])
assert old[:4] == b"\xd0\x0d\xfe\xed", "DTB non trovato dove atteso"
new = open(dtb_path, "rb").read()
assert new[:4] == b"\xd0\x0d\xfe\xed", "il file nuovo non è un DTB"
img = d[:dtb_off] + new
img += b"\0" * (al(len(img)) - len(img))
struct.pack_into("<I", img, o + 4, len(new))
open(out, "wb").write(img)
print(f"DTB sostituito: {dtbsize} -> {len(new)} byte ({out}, {len(img)} byte)")
