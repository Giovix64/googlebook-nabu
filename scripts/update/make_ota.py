#!/usr/bin/env python3
"""Crea un pacchetto OTA completo (payload.bin + payload_properties.txt) per update_engine.

Uso: make_ota.py --key ota_key.pem --out DIR --group-size N [--source nome=immagine ...] nome=immagine [...]
     nome con il prefisso "super:" = partizione dinamica (es. super:system=system_b.img)
     --source: immagini della versione installata -> pacchetto incrementale: i blocchi uguali (stessa
     posizione) diventano SOURCE_COPY dalla versione installata, si scaricano solo i blocchi cambiati.

Formato: payload "CrAU" versione 2, aggiornamento completo (minor_version 0), operazioni
REPLACE_XZ/REPLACE/ZERO a blocchi di 2 MiB, Virtual A/B compresso (lz4, COW v3) per le partizioni
dinamiche. Firma RSA-SHA256 (PKCS#1 v1.5) dei metadati e del payload, verificata dal tablet con il
certificato in /system/etc/security/otacerts.zip.
Nessuna dipendenza esterna: protobuf scritto a mano, openssl per la firma.
"""
import argparse, base64, hashlib, lzma, os, struct, subprocess, sys, tempfile, time
from multiprocessing import Pool

BS = 4096
CHUNK = 2 << 20
REPLACE, SOURCE_COPY, ZERO, REPLACE_XZ = 0, 4, 6, 8


# --- protobuf minimale ---
def varint(n):
    out = bytearray()
    while True:
        b = n & 0x7F; n >>= 7
        out.append(b | (0x80 if n else 0))
        if not n: return bytes(out)

def fv(f, v): return varint(f << 3) + varint(v)                      # varint
def fb(f, b): return varint(f << 3 | 2) + varint(len(b)) + b          # bytes / messaggio
def fs(f, s): return fb(f, s.encode())
def f32(f, v): return varint(f << 3 | 5) + struct.pack("<I", v)      # fixed32

def extent(start, num): return fv(1, start) + fv(2, num)


# --- compressione dei blocchi (in parallelo) ---
def work(job):
    path, off, length = job
    with open(path, "rb") as f:
        f.seek(off); d = f.read(length)
    d += b"\0" * (length - len(d))
    if not d.strip(b"\0"): return ZERO, b""
    x = lzma.compress(d, format=lzma.FORMAT_XZ, check=lzma.CHECK_CRC32, preset=6)
    return (REPLACE_XZ, x) if len(x) < len(d) else (REPLACE, d)


def delta_plan(new, old, size, old_size):
    """Divide la partizione in tratti: ("copy", inizio, n, inizio_sorgente) blocchi già presenti nella
    versione installata (stessa posizione o spostati: le partizioni ricostruite spostano i file),
    ("data", inizio, n) blocchi da scaricare (max 2 MiB). I blocchi di zeri vanno sempre in "data"
    (diventano operazioni ZERO, senza dati)."""
    index = {}
    with open(old, "rb") as fo:
        pos = 0
        while pos < old_size:
            b = fo.read(CHUNK)
            if not b: break
            for i in range(0, len(b) - BS + 1, BS):
                blk = b[i:i + BS]
                if blk.count(0) != BS:
                    index.setdefault(hashlib.blake2b(blk, digest_size=16).digest(), (pos + i) // BS)
            pos += len(b)
    plan = []
    with open(new, "rb") as fn, open(old, "rb") as fo:
        for o in range(0, size, CHUNK):
            ln = min(CHUNK, size - o)
            fn.seek(o); a = fn.read(ln); a += b"\0" * (ln - len(a))
            for i in range(0, ln, BS):
                blk, n = a[i:i + BS], (o + i) // BS
                src = None
                if blk.count(0) != BS:
                    src = index.get(hashlib.blake2b(blk, digest_size=16).digest())
                    if src is not None and n < old_size // BS:
                        fo.seek(n * BS)
                        if fo.read(BS) == blk: src = n          # preferisce la stessa posizione
                last = plan[-1] if plan else None
                if src is not None:
                    if last and last[0] == "copy" and last[1] + last[2] == n and last[3] + last[2] == src:
                        plan[-1] = ("copy", last[1], last[2] + 1, last[3])
                    else:
                        plan.append(("copy", n, 1, src))
                else:
                    if last and last[0] == "data" and last[1] + last[2] == n and (last[2] + 1) * BS <= CHUNK:
                        plan[-1] = ("data", last[1], last[2] + 1)
                    else:
                        plan.append(("data", n, 1))
    return plan


def file_hash(path, size):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        rem = size
        while rem:
            b = f.read(min(rem, 1 << 22))
            if not b: break
            h.update(b); rem -= len(b)
    h.update(b"\0" * rem)
    return h.digest()


def sign(key, digest):
    with tempfile.NamedTemporaryFile() as t:
        t.write(digest); t.flush()
        return subprocess.run(["openssl", "pkeyutl", "-sign", "-inkey", key, "-pkeyopt", "digest:sha256",
                               "-in", t.name], check=True, capture_output=True).stdout

def signatures(sig): return fb(1, fb(2, sig) + f32(3, len(sig)))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--key", required=True); ap.add_argument("--out", required=True)
    ap.add_argument("--group", default="google_dynamic_partitions")
    ap.add_argument("--group-size", type=int, required=True)
    ap.add_argument("--source", action="append", default=[])
    ap.add_argument("parts", nargs="+")
    a = ap.parse_args()
    src = dict(x.split(":")[-1].split("=", 1) if "=" in x else (x, "") for x in a.source)
    os.makedirs(a.out, exist_ok=True)
    siglen = len(sign(a.key, b"\0" * 32))

    blobs = open(os.path.join(a.out, "blobs.tmp"), "w+b")
    parts, dyn = [], []
    with Pool() as pool:
        for spec in a.parts:
            name, path = spec.split("=", 1)
            is_dyn = name.startswith("super:"); name = name.split(":")[-1]
            size = (os.path.getsize(path) + BS - 1) // BS * BS
            newhash = file_hash(path, size)
            t0 = time.time(); ops = b""; data_bytes = 0
            if name in src:
                old = src[name]
                old_size = (os.path.getsize(old) + BS - 1) // BS * BS
                plan = delta_plan(path, old, size, old_size)
                jobs = [(path, k[1] * BS, k[2] * BS) for k in plan if k[0] == "data"]
                results = pool.imap(work, jobs, chunksize=4)
                with open(old, "rb") as fo:
                    for k in plan:
                        kind, start, n = k[:3]
                        if kind == "copy":
                            fo.seek(k[3] * BS); sh = hashlib.sha256(fo.read(n * BS)).digest()
                            op = (fv(1, SOURCE_COPY) + fb(4, extent(k[3], n)) + fb(6, extent(start, n))
                                  + fb(9, sh))
                        else:
                            typ, data = next(results)
                            op = fv(1, typ)
                            if data:
                                op += fv(2, blobs.tell()) + fv(3, len(data)); blobs.write(data); data_bytes += n * BS
                            op += fb(6, extent(start, n))
                            if data: op += fb(8, hashlib.sha256(data).digest())
                        ops += fb(8, op)
                nops = len(plan)
                pu = fs(1, name) + fb(6, fv(1, old_size) + fb(2, file_hash(old, old_size))) \
                    + fb(7, fv(1, size) + fb(2, newhash)) + ops
            else:
                jobs = [(path, o, min(CHUNK, size - o)) for o in range(0, size, CHUNK)]
                for (o, ln), (typ, data) in zip([(j[1], j[2]) for j in jobs], pool.imap(work, jobs, chunksize=4)):
                    op = fv(1, typ)
                    if data:
                        op += fv(2, blobs.tell()) + fv(3, len(data)); blobs.write(data); data_bytes += ln
                    op += fb(6, extent(o // BS, ln // BS))
                    if data: op += fb(8, hashlib.sha256(data).digest())
                    ops += fb(8, op)
                nops = len(jobs)
                pu = fs(1, name) + fb(7, fv(1, size) + fb(2, newhash)) + ops
            if is_dyn:
                # stime COW: abbondanti (le copie possono finire nel COW come dati)
                pu += fv(19, size + size // 64 + (8 << 20)) + fv(20, size // BS + 1024)
                dyn.append(name)
            parts.append(pu)
            print(f"  {name:14} {size >> 20:6} MiB  {nops} op  nuovi {data_bytes >> 20} MiB  {time.time() - t0:5.1f}s",
                  flush=True)

    blob_len = blobs.tell()
    dpm = fb(1, fs(1, a.group) + fv(2, a.group_size) + b"".join(fs(3, n) for n in dyn))
    dpm += fv(2, 1) + fv(3, 1) + fs(4, "lz4") + fv(5, 3) + fv(7, 65536)   # snapshot, VABC lz4, COW v3, blocchi 64K
    sig_size = len(signatures(b"\0" * siglen))
    minor = 8 if src else 0                          # 0 = completo; 8 = delta (SOURCE_COPY con hash)
    manifest = (fv(3, BS) + fv(4, blob_len) + fv(5, sig_size) + fv(12, minor)
                + b"".join(fb(13, p) for p in parts) + fv(14, int(time.time())) + fb(15, dpm))
    # intestazione: magia, versione 2, dimensione del manifest, dimensione della firma dei metadati
    header = b"CrAU" + struct.pack(">QQI", 2, len(manifest), len(signatures(b"\0" * siglen)))
    meta = header + manifest
    meta_sig = signatures(sign(a.key, hashlib.sha256(meta).digest()))

    out = os.path.join(a.out, "payload.bin")
    ph = hashlib.sha256()
    with open(out, "wb") as f:
        # la firma del payload copre intestazione+manifest e i dati, NON la firma dei metadati
        f.write(meta); ph.update(meta); f.write(meta_sig)
        blobs.seek(0)
        for b in iter(lambda: blobs.read(1 << 22), b""): f.write(b); ph.update(b)
        psig = signatures(sign(a.key, ph.digest()))
        assert len(psig) == sig_size
        f.write(psig)
    blobs.close(); os.unlink(os.path.join(a.out, "blobs.tmp"))

    fh = hashlib.sha256()
    with open(out, "rb") as f:
        for b in iter(lambda: f.read(1 << 22), b""): fh.update(b)
    props = {"FILE_HASH": base64.b64encode(fh.digest()).decode(), "FILE_SIZE": os.path.getsize(out),
             "METADATA_HASH": base64.b64encode(hashlib.sha256(meta).digest()).decode(),
             "METADATA_SIZE": len(meta)}
    with open(os.path.join(a.out, "payload_properties.txt"), "w") as f:
        f.writelines(f"{k}={v}\n" for k, v in props.items())
    print(f"== {out}: {os.path.getsize(out) >> 20} MiB")


if __name__ == "__main__":
    sys.exit(main())
