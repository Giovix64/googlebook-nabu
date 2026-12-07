#!/usr/bin/env python3
"""Applica un OTA INCREMENTALE ufficiale (payload.bin di update_engine) a immagini di partizione sul PC.

Uso: apply_incremental.py <ota.zip | payload.bin> <immagini vecchie> <uscita> <uepatch> [partizione ...]
  <immagini vecchie>/<nome>.img = partizioni della build di partenza (es. system.img, init_boot.img).
  <uepatch> = work/ue-tools/uepatch (bspatch, puffpatch e lz4patch di AOSP per BROTLI_BSDIFF, PUFFDIFF, LZ4DIFF_*).
Verifica: hash della partizione di partenza, dei dati di ogni operazione, delle sorgenti e della partizione finale
(gli hash vengono dal manifest firmato da Google): se l'uscita è stata scritta, è identica a quella di Google.
"""
import bz2, hashlib, lzma, os, subprocess, sys, tempfile

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from extract_payload import pb, one, open_payload  # noqa: E402
import struct

REPLACE, REPLACE_BZ, SOURCE_COPY, SOURCE_BSDIFF, ZERO, DISCARD, REPLACE_XZ, PUFFDIFF, BROTLI_BSDIFF, ZSTD = \
    0, 1, 4, 5, 6, 7, 8, 9, 10, 14
LZ4DIFF_BSDIFF, LZ4DIFF_PUFFDIFF = 12, 13
HELPER = {SOURCE_BSDIFF: "bsdiff", BROTLI_BSDIFF: "bsdiff", PUFFDIFF: "puffdiff",
          LZ4DIFF_BSDIFF: "lz4diff", LZ4DIFF_PUFFDIFF: "lz4diff"}


def exts(o, f):
    return [(one(e, 1, 0), one(e, 2, 0)) for e in map(pb, o.get(f, []))]


def read_ext(fh, ex, bs):
    out = bytearray()
    for s, n in ex:
        fh.seek(s * bs); out += fh.read(n * bs)
    return bytes(out)


def write_ext(fh, ex, bs, data):
    p = 0
    for s, n in ex:
        chunk = data[p:p + n * bs]; p += n * bs
        fh.seek(s * bs); fh.write(chunk.ljust(n * bs, b"\0"))


def sha(path, size):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        left = size
        while left:
            b = f.read(min(left, 1 << 22)); h.update(b); left -= len(b)
    return h.digest()


def write_hash_tree(path, p, bs):
    """Hash tree di dm-verity come update_engine/avbtool: sha256(salt + blocco), livelli dal basso, salvati dal più
    alto al più basso, ognuno riempito di zeri fino al blocco. FEC non gestito (assente nei pacchetti di mica)."""
    if one(p, 15) is not None: raise SystemExit("FEC non supportato")
    if one(p, 12, b"sha256") != b"sha256": raise SystemExit("hash tree non sha256")
    salt = one(p, 13, b"")
    d, t = pb(one(p, 10)), pb(one(p, 11))
    dstart, dcount, tstart, tcount = one(d, 1, 0), one(d, 2, 0), one(t, 1, 0), one(t, 2, 0)
    with open(path, "r+b") as fh:
        fh.seek(dstart * bs)
        level = bytearray()
        for _ in range(dcount):
            level += hashlib.sha256(salt + fh.read(bs)).digest()
        levels = []
        while True:
            if len(level) % bs: level += b"\0" * (bs - len(level) % bs)
            levels.append(bytes(level))
            if len(level) == bs: break
            nxt = bytearray()
            for i in range(0, len(level), bs):
                nxt += hashlib.sha256(salt + level[i:i + bs]).digest()
            level = nxt
        tree = b"".join(reversed(levels))
        if len(tree) > tcount * bs: raise SystemExit("hash tree più grande della sua zona")
        fh.seek(tstart * bs); fh.write(tree.ljust(tcount * bs, b"\0"))


def main():
    src, old, out, helper = sys.argv[1:5]
    want = set(sys.argv[5:])
    f, base = open_payload(src)
    f.seek(base); hdr = f.read(24)
    if hdr[:4] != b"CrAU": raise SystemExit("non è un payload di update_engine")
    _, msize, sigsize = struct.unpack(">QQI", hdr[4:])
    man = pb(f.read(msize)); data = base + 24 + msize + sigsize; bs = one(man, 3, 4096)
    os.makedirs(out, exist_ok=True)
    tmp = tempfile.mkdtemp(prefix="uepatch-")
    for praw in man.get(13, []):
        p = pb(praw); name = one(p, 1).decode()
        if want and name not in want: continue
        oi, ni = pb(one(p, 6, b"")), pb(one(p, 7, b""))
        osize, ohash, nsize, nhash = one(oi, 1, 0), one(oi, 2, b""), one(ni, 1, 0), one(ni, 2, b"")
        oldp = os.path.join(old, name + ".img")
        if sha(oldp, osize) != ohash: raise SystemExit(f"{name}: la partizione di partenza non è quella attesa")
        dst = os.path.join(out, name + ".img")
        with open(oldp, "rb") as o, open(dst, "wb") as w:
            w.truncate(nsize)
            for k, oraw in enumerate(p.get(8, [])):
                op = pb(oraw); typ = one(op, 1, 0)
                se, de = exts(op, 4), exts(op, 6)
                if typ in (ZERO, DISCARD):
                    for s, n in de: w.seek(s * bs); w.write(b"\0" * (n * bs))
                    continue
                if typ == SOURCE_COPY:
                    write_ext(w, de, bs, read_ext(o, se, bs)); continue
                f.seek(data + one(op, 2, 0)); blob = f.read(one(op, 3, 0))
                h = one(op, 8)
                if h and hashlib.sha256(blob).digest() != h: raise SystemExit(f"{name} op {k}: dati corrotti")
                if typ == REPLACE: raw = blob
                elif typ == REPLACE_XZ: raw = lzma.decompress(blob)
                elif typ == REPLACE_BZ: raw = bz2.decompress(blob)
                elif typ in HELPER:
                    sdata = read_ext(o, se, bs)
                    sh = one(op, 9)
                    if sh and hashlib.sha256(sdata).digest() != sh: raise SystemExit(f"{name} op {k}: sorgente diversa")
                    a, b, c = (os.path.join(tmp, x) for x in ("s", "p", "o"))
                    open(a, "wb").write(sdata); open(b, "wb").write(blob)
                    r = subprocess.run([helper, HELPER[typ], a, b, c], capture_output=True, text=True)
                    if r.returncode: raise SystemExit(f"{name} op {k} ({typ}): {r.stderr.strip()[-400:]}")
                    raw = open(c, "rb").read()
                else:
                    raise SystemExit(f"{name} op {k}: operazione {typ} non supportata")
                write_ext(w, de, bs, raw)
        if one(p, 11) is not None:   # hash tree di dm-verity: lo calcola update_engine, non è nelle operazioni
            write_hash_tree(dst, p, bs)
        ok = sha(dst, nsize) == nhash
        print(f"{name}: {len(p.get(8, []))} operazioni, {nsize} byte, hash finale {'OK' if ok else 'DIVERSO'}", flush=True)
        if not ok: raise SystemExit(f"{name}: l'immagine finale non corrisponde a quella di Google")


if __name__ == "__main__":
    main()
