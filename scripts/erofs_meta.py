#!/usr/bin/env python3
"""Legge i metadati di un'immagine EROFS (Android) senza montarla.

Per ogni file/cartella/link stampa (JSON) uid, gid, mode, tipo e xattr
(in particolare security.selinux e security.capability), che fsck.erofs
--extract non conserva quando gira senza root.

Uso: erofs_meta.py IMMAGINE > meta.json
Formato: { "/percorso": {"uid":0,"gid":2000,"mode":33261,"type":"f",
                        "xattrs": {"security.selinux": "<base64>"}} }
"""
import base64
import json
import stat
import struct
import sys

EROFS_MAGIC = 0xE0F5E1E2
PREFIXES = {1: "user.", 2: "system.posix_acl_access", 3: "system.posix_acl_default",
            4: "trusted.", 6: "security."}
FT = {1: "f", 2: "d", 3: "c", 4: "b", 5: "p", 6: "s", 7: "l"}


class Erofs:
    def __init__(self, path):
        self.f = open(path, "rb")
        sb = self.read(1024, 128)
        magic, = struct.unpack_from("<I", sb, 0)
        if magic != EROFS_MAGIC:
            sys.exit("non è un'immagine EROFS")
        self.blkszbits = sb[12]
        self.blksz = 1 << self.blkszbits
        self.root_nid, = struct.unpack_from("<H", sb, 14)
        self.meta_blkaddr, self.xattr_blkaddr = struct.unpack_from("<II", sb, 40)

    def read(self, off, n):
        self.f.seek(off)
        return self.f.read(n)

    def inode(self, nid):
        off = self.meta_blkaddr * self.blksz + nid * 32
        raw = self.read(off, 64)
        fmt, xcount, mode = struct.unpack_from("<HHH", raw, 0)
        extended = fmt & 1
        layout = (fmt >> 1) & 7
        if extended:
            size, = struct.unpack_from("<Q", raw, 8)
            raw_blkaddr, = struct.unpack_from("<I", raw, 16)
            uid, gid = struct.unpack_from("<II", raw, 24)
            isize = 64
        else:
            size, = struct.unpack_from("<I", raw, 8)
            raw_blkaddr, = struct.unpack_from("<I", raw, 16)
            uid, gid = struct.unpack_from("<HH", raw, 24)
            isize = 32
        xsize = 0 if xcount == 0 else 12 + (xcount - 1) * 4
        return dict(off=off, isize=isize, xsize=xsize, layout=layout, mode=mode,
                    size=size, blkaddr=raw_blkaddr, uid=uid, gid=gid)

    def _entry(self, buf, pos):
        name_len, index, vsize = struct.unpack_from("<BBH", buf, pos)
        pos += 4
        name = buf[pos:pos + name_len]
        pos += name_len
        value = buf[pos:pos + vsize]
        pos += vsize
        pos = (pos + 3) & ~3
        if index & 0x80:
            prefix = f"<long-prefix-{index & 0x7f}>"
        else:
            prefix = PREFIXES.get(index, f"<idx{index}>")
        full = prefix if index in (2, 3) else prefix + name.decode(errors="replace")
        return full, value, pos

    def xattrs(self, ino):
        if not ino["xsize"]:
            return {}
        buf = self.read(ino["off"] + ino["isize"], ino["xsize"])
        shared_count = buf[4]
        out = {}
        for i in range(shared_count):
            xid, = struct.unpack_from("<I", buf, 12 + 4 * i)
            sbuf = self.read(self.xattr_blkaddr * self.blksz + xid * 4, 512)
            k, v, _ = self._entry(sbuf, 0)
            out[k] = v
        pos = 12 + 4 * shared_count
        while pos + 4 <= len(buf):
            k, v, pos = self._entry(buf, pos)
            out[k] = v
        return out

    def data(self, ino):
        """Contenuto di file non compressi (layout 0 flat plain, 2 flat inline)."""
        size, layout = ino["size"], ino["layout"]
        if layout == 0:
            return self.read(ino["blkaddr"] * self.blksz, size)
        if layout == 2:
            full = size // self.blksz * self.blksz
            head = self.read(ino["blkaddr"] * self.blksz, full) if full else b""
            tail_off = ino["off"] + ino["isize"] + ino["xsize"]
            return head + self.read(tail_off, size - full)
        raise ValueError(f"layout {layout} non gestito per le cartelle")

    def readdir(self, ino):
        data = self.data(ino)
        for b in range(0, len(data), self.blksz):
            blk = data[b:b + self.blksz]
            nameoff0, = struct.unpack_from("<H", blk, 8)
            n = nameoff0 // 12
            for i in range(n):
                nid, nameoff, ftype = struct.unpack_from("<QHB", blk, i * 12)
                if i + 1 < n:
                    end, = struct.unpack_from("<H", blk, (i + 1) * 12 + 8)
                else:
                    end = len(blk)
                name = blk[nameoff:end].split(b"\0", 1)[0].decode(errors="surrogateescape")
                yield name, nid, ftype


def walk(fs):
    out = {}
    stack = [("/", fs.root_nid)]
    while stack:
        path, nid = stack.pop()
        ino = fs.inode(nid)
        typ = "d" if stat.S_ISDIR(ino["mode"]) else "l" if stat.S_ISLNK(ino["mode"]) else "f"
        out[path] = dict(uid=ino["uid"], gid=ino["gid"], mode=ino["mode"], type=typ,
                         xattrs={k: base64.b64encode(v).decode() for k, v in fs.xattrs(ino).items()})
        if typ == "d":
            for name, cnid, _ in fs.readdir(ino):
                if name in (".", ".."):
                    continue
                stack.append((path.rstrip("/") + "/" + name, cnid))
    return out


if __name__ == "__main__":
    json.dump(walk(Erofs(sys.argv[1])), sys.stdout, indent=0, sort_keys=True)
