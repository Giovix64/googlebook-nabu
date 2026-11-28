#!/usr/bin/env python3
"""Legge la tabella GPT di un'immagine disco e, a richiesta, estrae partizioni.

Uso:
  gpt.py IMG                        # stampa la tabella
  gpt.py IMG --extract a,b,c OUTDIR # estrae le partizioni nominate in OUTDIR/<nome>.img
"""
import argparse
import os
import struct
import sys
import uuid

CHUNK = 16 * 1024 * 1024


def read_gpt(f):
    for lba_size in (512, 4096):
        f.seek(lba_size)
        hdr = f.read(92)
        if hdr[:8] == b"EFI PART":
            break
    else:
        sys.exit("Nessun header GPT trovato (provati LBA 512 e 4096)")
    (part_lba, n_parts, part_size) = struct.unpack_from("<QII", hdr, 72)
    f.seek(part_lba * lba_size)
    raw = f.read(n_parts * part_size)
    parts = []
    for i in range(n_parts):
        e = raw[i * part_size:(i + 1) * part_size]
        type_guid = uuid.UUID(bytes_le=e[0:16])
        if type_guid.int == 0:
            continue
        first, last, attrs = struct.unpack_from("<QQQ", e, 32)
        name = e[56:128].decode("utf-16-le").rstrip("\x00")
        parts.append(dict(idx=i + 1, name=name, type=str(type_guid),
                          start=first * lba_size, size=(last - first + 1) * lba_size,
                          attrs=attrs))
    return lba_size, parts


def human(n):
    for unit in ("B", "KiB", "MiB", "GiB"):
        if n < 1024:
            return f"{n:.1f} {unit}" if unit != "B" else f"{n} B"
        n /= 1024
    return f"{n:.1f} TiB"


def extract(f, part, out_path):
    """Copia la partizione lasciando buchi (sparse) dove ci sono blocchi a zero."""
    f.seek(part["start"])
    remaining = part["size"]
    zero = bytes(CHUNK)
    with open(out_path, "wb") as o:
        while remaining:
            n = min(CHUNK, remaining)
            buf = f.read(n)
            if buf == zero[:n]:
                o.seek(n, os.SEEK_CUR)
            else:
                o.write(buf)
            remaining -= n
        o.truncate(part["size"])


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("image")
    ap.add_argument("--extract", metavar="NOMI")
    ap.add_argument("outdir", nargs="?")
    a = ap.parse_args()
    with open(a.image, "rb") as f:
        lba, parts = read_gpt(f)
        if not a.extract:
            print(f"LBA {lba} byte, {len(parts)} partizioni")
            print(f"{'#':>3}  {'nome':<28} {'inizio':>14} {'dimensione':>12}  tipo")
            for p in parts:
                print(f"{p['idx']:>3}  {p['name']:<28} {p['start']:>14} {human(p['size']):>12}  {p['type']}")
            return
        if not a.outdir:
            sys.exit("Serve OUTDIR con --extract")
        os.makedirs(a.outdir, exist_ok=True)
        by_name = {p["name"]: p for p in parts}
        for name in a.extract.split(","):
            if name not in by_name:
                print(f"!! {name}: non trovata", file=sys.stderr)
                continue
            out = os.path.join(a.outdir, name + ".img")
            extract(f, by_name[name], out)
            print(f"{name} -> {out} ({human(by_name[name]['size'])})")


if __name__ == "__main__":
    main()
