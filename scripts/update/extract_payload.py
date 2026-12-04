#!/usr/bin/env python3
"""Estrae le immagini delle partizioni da un payload.bin COMPLETO di update_engine (OTA ufficiale Google).

Uso: extract_payload.py <payload.bin | ota.zip> <cartella di uscita> [partizione ...]
     senza nomi estrae tutte le partizioni.
Operazioni supportate (pacchetti completi): REPLACE, REPLACE_BZ, REPLACE_XZ, ZSTD, ZERO, DISCARD.
Verifica lo SHA-256 di ogni operazione e di ogni partizione intera.
"""
import bz2, hashlib, lzma, os, struct, sys, zipfile

try:
    from compression import zstd            # Python 3.14+
except ImportError:
    zstd = None

REPLACE, REPLACE_BZ, ZERO, DISCARD, REPLACE_XZ, ZSTD = 0, 1, 6, 7, 8, 14


def pb(buf):
    """Protobuf minimale: {campo: [valori]} (varint -> int, length-delimited -> bytes)."""
    out, i = {}, 0
    while i < len(buf):
        key, i = varint(buf, i)
        f, wt = key >> 3, key & 7
        if wt == 0: v, i = varint(buf, i)
        elif wt == 2:
            n, i = varint(buf, i); v = buf[i:i + n]; i += n
        elif wt == 5: v = struct.unpack_from("<I", buf, i)[0]; i += 4
        elif wt == 1: v = struct.unpack_from("<Q", buf, i)[0]; i += 8
        else: raise ValueError(f"wire type {wt}")
        out.setdefault(f, []).append(v)
    return out


def varint(b, i):
    r = s = 0
    while True:
        c = b[i]; i += 1; r |= (c & 0x7F) << s; s += 7
        if c < 0x80: return r, i


def one(d, f, default=None):
    return d.get(f, [default])[0]


def open_payload(path):
    if zipfile.is_zipfile(path):
        z = zipfile.ZipFile(path)
        info = z.getinfo("payload.bin")
        if info.compress_type != zipfile.ZIP_STORED: raise SystemExit("payload.bin compresso nello zip")
        f = open(path, "rb")
        f.seek(info.header_offset)
        h = f.read(30)
        n, m = struct.unpack("<HH", h[26:30])
        return f, info.header_offset + 30 + n + m
    return open(path, "rb"), 0


def main():
    src, out = sys.argv[1], sys.argv[2]
    want = set(sys.argv[3:])
    f, base = open_payload(src)
    f.seek(base)
    hdr = f.read(24)
    if hdr[:4] != b"CrAU": raise SystemExit("non è un payload di update_engine")
    ver, msize, sigsize = struct.unpack(">QQI", hdr[4:])
    man = pb(f.read(msize))
    data = base + 24 + msize + sigsize
    bs = one(man, 3, 4096)
    os.makedirs(out, exist_ok=True)
    for praw in man.get(13, []):
        p = pb(praw)
        name = one(p, 1).decode()
        if want and name not in want: continue
        info = pb(one(p, 7, b""))
        size, phash = one(info, 1, 0), one(info, 2, b"")
        ops = p.get(8, [])
        if any(pb(o).get(4) for o in ops):
            raise SystemExit(f"{name}: pacchetto incrementale (SOURCE_*), serve quello completo")
        dst = os.path.join(out, name + ".img")
        with open(dst, "wb") as w:
            w.truncate(size)
            for oraw in ops:
                o = pb(oraw)
                typ = one(o, 1, 0)
                exts = [pb(e) for e in o.get(6, [])]
                if typ in (ZERO, DISCARD):
                    for e in exts:
                        w.seek(one(e, 1, 0) * bs); w.write(b"\0" * (one(e, 2, 0) * bs))
                    continue
                f.seek(data + one(o, 2, 0)); blob = f.read(one(o, 3, 0))
                h = one(o, 8)
                if h and hashlib.sha256(blob).digest() != h: raise SystemExit(f"{name}: hash di un'operazione errato")
                if typ == REPLACE: raw = blob
                elif typ == REPLACE_XZ: raw = lzma.decompress(blob)
                elif typ == REPLACE_BZ: raw = bz2.decompress(blob)
                elif typ == ZSTD and zstd: raw = zstd.decompress(blob)
                else: raise SystemExit(f"{name}: operazione {typ} non supportata")
                pos = 0
                for e in exts:
                    n = one(e, 2, 0) * bs
                    w.seek(one(e, 1, 0) * bs); w.write(raw[pos:pos + n]); pos += n
        hh = hashlib.sha256()
        with open(dst, "rb") as r:
            for b in iter(lambda: r.read(1 << 22), b""): hh.update(b)
        ok = (not phash) or hh.digest() == phash
        print(f"  {name:16} {size >> 20:6} MiB  {'ok' if ok else 'HASH ERRATO'}", flush=True)
        if not ok: raise SystemExit(1)


if __name__ == "__main__":
    main()
