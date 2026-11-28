#!/usr/bin/env python3
"""Divide un'immagine Android sparse in più immagini sparse, ognuna sotto una dimensione massima.

Ogni pezzo descrive l'intera partizione (le parti che non contiene sono DONT_CARE), quindi i pezzi si
flashano uno dopo l'altro sulla stessa partizione: è ciò che fa `fastboot flash` quando l'immagine supera
max-download-size. Serve all'installer web (WebUSB non ha fastboot) e alla release su GitHub (file < 2 GB).

Uso: sparse_split.py <immagine sparse> <dimensione massima in MiB> <prefisso uscita>
     -> <prefisso>.000, <prefisso>.001, ...
"""
import struct
import sys

MAGIC = 0xED26FF3A
RAW, FILL, DONT_CARE, CRC = 0xCAC1, 0xCAC2, 0xCAC3, 0xCAC4
FHDR, CHDR = 28, 12


def read_chunks(f):
    h = f.read(FHDR)
    magic, major, minor, fhs, chs, blk, total_blks, total_chunks, _ = struct.unpack("<IHHHHIIII", h)
    assert magic == MAGIC and fhs == FHDR and chs == CHDR, "non è un'immagine sparse"
    chunks, blk_pos = [], 0
    for _ in range(total_chunks):
        ctype, _, nblk, tot = struct.unpack("<HHII", f.read(CHDR))
        off = f.tell()
        f.seek(tot - CHDR, 1)
        if ctype != CRC:
            chunks.append((ctype, blk_pos, nblk, off, tot - CHDR))
            blk_pos += nblk
    return blk, total_blks, chunks


def split(src, limit, prefix):
    with open(src, "rb") as f:
        blk, total_blks, chunks = read_chunks(f)
        # spezza i RAW troppo grandi
        pieces = []
        max_raw = (limit - FHDR - 4 * CHDR) // blk
        for c in chunks:
            ctype, pos, nblk, off, size = c
            if ctype == RAW and nblk > max_raw:
                done = 0
                while done < nblk:
                    n = min(max_raw, nblk - done)
                    pieces.append((RAW, pos + done, n, off + done * blk, n * blk))
                    done += n
            elif ctype != DONT_CARE:
                pieces.append(c)
        # raggruppa i pezzi in file sotto il limite
        groups, cur, cur_size = [], [], FHDR + 2 * CHDR
        for p in pieces:
            psize = CHDR + p[4]
            if cur and cur_size + psize > limit:
                groups.append(cur); cur, cur_size = [], FHDR + 2 * CHDR
            cur.append(p); cur_size += psize
        if cur:
            groups.append(cur)
        names = []
        for i, g in enumerate(groups):
            name = "%s.%03d" % (prefix, i)
            with open(name, "wb") as o:
                out, pos = [], 0
                for p in g:
                    if p[1] > pos:
                        out.append((DONT_CARE, pos, p[1] - pos, None, 0))
                    out.append(p); pos = p[1] + p[2]
                if pos < total_blks:
                    out.append((DONT_CARE, pos, total_blks - pos, None, 0))
                o.write(struct.pack("<IHHHHIIII", MAGIC, 1, 0, FHDR, CHDR, blk, total_blks, len(out), 0))
                for ctype, pos, nblk, off, size in out:
                    o.write(struct.pack("<HHII", ctype, 0, nblk, CHDR + size))
                    if size:
                        f.seek(off)
                        left = size
                        while left:
                            buf = f.read(min(left, 16 << 20)); o.write(buf); left -= len(buf)
            names.append(name)
        return names


if __name__ == "__main__":
    for n in split(sys.argv[1], int(sys.argv[2]) << 20, sys.argv[3]):
        print(n)
