#!/usr/bin/env python3
"""Ricompone un firmware Qualcomm diviso (.mdt + .b00..bNN) in un unico .mbn.

Stessa logica di pil-squasher (Linaro): il .mdt contiene header ELF e program header;
ogni segmento i con dati sta nel file .bII e va scritto al suo p_offset.

Uso: pil_squash.py uscita.mbn ingresso.mdt
"""
import os
import struct
import sys


def main():
    out, mdt = sys.argv[1], sys.argv[2]
    base = mdt[:-4]
    hdr = open(mdt, "rb").read()
    assert hdr[:4] == b"\x7fELF", "non è un ELF"
    cls = hdr[4]
    if cls == 2:   # ELF64
        phoff, = struct.unpack_from("<Q", hdr, 0x20)
        phentsize, phnum = struct.unpack_from("<HH", hdr, 0x36)
        fmt, off_i, filesz_i = "<IIQQQQQQ", 2, 5
    else:          # ELF32
        phoff, = struct.unpack_from("<I", hdr, 0x1C)
        phentsize, phnum = struct.unpack_from("<HH", hdr, 0x2A)
        fmt, off_i, filesz_i = "<IIIIIIII", 1, 4
    buf = bytearray(hdr)
    for i in range(phnum):
        ph = struct.unpack_from(fmt, hdr, phoff + i * phentsize)
        p_offset, p_filesz = ph[off_i], ph[filesz_i]
        if not p_filesz:
            continue
        seg = f"{base}.b{i:02d}"
        if not os.path.exists(seg):
            # il segmento di hash sta anche dentro il .mdt
            if p_offset + p_filesz <= len(hdr):
                continue
            sys.exit(f"manca {seg}")
        data = open(seg, "rb").read()
        if len(buf) < p_offset + len(data):
            buf.extend(bytes(p_offset + len(data) - len(buf)))
        buf[p_offset:p_offset + len(data)] = data
    open(out, "wb").write(buf)
    print(f"{os.path.basename(out)}: {len(buf) / 2**20:.1f} MiB, {phnum} segmenti")


if __name__ == "__main__":
    main()
