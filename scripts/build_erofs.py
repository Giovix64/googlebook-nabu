#!/usr/bin/env python3
"""Ricostruisce un'immagine EROFS Android da una cartella, mantenendo i metadati.

I file che esistevano nell'immagine originale riprendono uid/gid/mode/xattr
(etichetta SELinux, capability) dal JSON prodotto da erofs_meta.py.
I file nuovi prendono l'etichetta dalla prima regola --label che li descrive,
altrimenti quella della cartella che li contiene.

Uso:
  build_erofs.py --root DIR --meta meta.json --out vendor.img \\
      [--label 'REGEX=u:object_r:tipo:s0' ...] [--mode 'REGEX=0755' ...]
"""
import argparse
import base64
import io
import json
import os
import re
import stat
import subprocess
import tarfile

MTIME = 1230768000  # 2009-01-01, come le build Android


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--root", required=True)
    ap.add_argument("--meta", required=True)
    ap.add_argument("--out", required=True)
    ap.add_argument("--label", action="append", default=[])
    ap.add_argument("--mode", action="append", default=[])
    a = ap.parse_args()

    meta = json.load(open(a.meta))
    labels = [(re.compile(r.split("=", 1)[0]), r.split("=", 1)[1]) for r in a.label]
    modes = [(re.compile(r.split("=", 1)[0]), int(r.split("=", 1)[1], 8)) for r in a.mode]
    root = os.path.abspath(a.root)
    tar_path = a.out + ".tar"
    new_files, total = [], 0
    resolved = {}

    def entry_meta(rel, st):
        if rel in meta:
            m = meta[rel]
            return m["uid"], m["gid"], stat.S_IMODE(m["mode"]), {
                k: base64.b64decode(v) for k, v in m["xattrs"].items()}
        new_files.append(rel)
        label = next((l for rx, l in labels if rx.search(rel)), None)
        if label is None:
            parent = os.path.dirname(rel) or "/"
            label = resolved[parent][3]["security.selinux"].rstrip(b"\0").decode()
        mode = next((m for rx, m in modes if rx.search(rel)), None)
        if mode is None:
            mode = 0o755 if stat.S_ISDIR(st.st_mode) or st.st_mode & 0o111 else 0o644
        return 0, 0 if not stat.S_ISDIR(st.st_mode) else 2000, mode, {
            "security.selinux": label.encode()}

    with tarfile.open(tar_path, "w", format=tarfile.PAX_FORMAT) as tar:
        for dirpath, dirnames, filenames in os.walk(root):
            dirnames.sort()
            rel_dir = "/" + os.path.relpath(dirpath, root) if dirpath != root else "/"
            rel_dir = rel_dir.replace("/.", "/") if rel_dir == "/." else rel_dir
            for name in [None] + sorted(filenames) + [d for d in dirnames if os.path.islink(os.path.join(dirpath, d))]:
                full = dirpath if name is None else os.path.join(dirpath, name)
                rel = rel_dir if name is None else (rel_dir.rstrip("/") + "/" + name)
                st = os.lstat(full)
                uid, gid, mode, xattrs = entry_meta(rel, st)
                resolved[rel] = (uid, gid, mode, xattrs)
                ti = tarfile.TarInfo("." + rel if rel != "/" else ".")
                ti.uid, ti.gid, ti.mode, ti.mtime = uid, gid, mode, MTIME
                ti.uname = ti.gname = ""
                ti.pax_headers = {"SCHILY.xattr." + k: v.decode("utf-8", "surrogateescape")
                                  for k, v in xattrs.items()}
                if os.path.islink(full):
                    ti.type, ti.linkname = tarfile.SYMTYPE, os.readlink(full)
                    tar.addfile(ti)
                elif stat.S_ISDIR(st.st_mode):
                    ti.type = tarfile.DIRTYPE
                    tar.addfile(ti)
                else:
                    ti.size = st.st_size
                    with open(full, "rb") as f:
                        tar.addfile(ti, f)
                total += 1

    if os.path.exists(a.out):
        os.remove(a.out)
    subprocess.run(["mkfs.erofs", "-zlz4hc", "-b4096", f"-T{MTIME}", "-Uclear",
                    "--tar=f", a.out, tar_path], check=True, stdout=subprocess.DEVNULL)
    os.remove(tar_path)
    missing = sorted(set(meta) - set(resolved))
    print(f"{a.out}: {total} voci, {len(new_files)} nuove, {len(missing)} rimosse, "
          f"{os.path.getsize(a.out) / 2**20:.1f} MiB")
    for p in new_files:
        print("  +", p, resolved[p][3]["security.selinux"].rstrip(b"\0").decode())
    for p in missing:
        print("  -", p)


if __name__ == "__main__":
    main()
