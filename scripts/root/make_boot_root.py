#!/usr/bin/env python3
"""boot-root.img per il root facoltativo (KernelSU Next, modulo LKM) da un boot.img di release.

Uso: make_boot_root.py <boot.img> <ksuinit> <kernelsu.ko> <boot-root.img>
Ramdisk (newc, senza estrarlo):
  init        = ksuinit (carica /kernelsu.ko risolvendo i simboli non esportati, poi passa a init.real)
  init.real   = il nostro pre-init (se c'è), che ora finisce con exec /init.google
  init.google = init di Google
  kernelsu.ko
Kernel, header e patch level restano quelli del boot.img (stesso kernel: il modulo è compilato per lui).
"""
import gzip, os, re, shutil, subprocess, sys, tempfile


def load(raw):
    if raw[:2] == b"\x1f\x8b": raw = gzip.decompress(raw)
    elif raw[:4] in (b"\x02\x21\x4c\x18", b"\x04\x22\x4d\x18"):
        raw = subprocess.run(["lz4", "-dc"], input=raw, check=True, capture_output=True).stdout
    entries, i = [], 0
    while True:
        h = raw[i:i + 110]
        assert h[:6] in (b"070701", b"070702"), "non è un cpio newc"
        f = [int(h[6 + 8 * k:14 + 8 * k], 16) for k in range(13)]
        namesize, filesize = f[11], f[6]
        name = raw[i + 110:i + 110 + namesize - 1].decode()
        i = (i + 110 + namesize + 3) & ~3
        data = raw[i:i + filesize]; i = (i + filesize + 3) & ~3
        if name == "TRAILER!!!": break
        entries.append([name, f, data])
    return entries


def dump(entries):
    buf = bytearray(); ino = 300000
    for name, f, data in entries + [["TRAILER!!!", [0] * 13, b""]]:
        f = list(f); ino += 1
        f[0] = ino if name != "TRAILER!!!" else 0
        f[6] = len(data); f[11] = len(name) + 1
        if name == "TRAILER!!!": f[4] = 1
        buf += b"070701" + b"".join(b"%08X" % v for v in f) + name.encode() + b"\0"
        buf += b"\0" * (-len(buf) % 4); buf += data; buf += b"\0" * (-len(buf) % 4)
    return bytes(buf)


def main():
    boot, ksuinit, ko, out = sys.argv[1:5]
    t = tempfile.mkdtemp()
    try:
        args = subprocess.run(["unpack_bootimg", "--boot_img", boot, "--out", t, "--format=mkbootimg"],
                              check=True, capture_output=True, text=True).stdout
        rd = os.path.join(t, "ramdisk")
        ent = load(open(rd, "rb").read())
        m = {e[0]: e for e in ent}
        assert "kernelsu.ko" not in m, "boot.img già con root"
        init = m["init"]
        if "init.real" in m:                      # nostro pre-init: init -> init.real, Google: init.real -> init.google
            m["init.real"][0] = "init.google"
            src = init[2]
            assert src.startswith(b"#!") and b"exec /init.real" in src, "pre-init inatteso"
            init[0] = "init.real"; init[2] = src.replace(b"exec /init.real", b"exec /init.google")
        else:
            init[0] = "init.real"
        reg = list(init[1]); reg[1] = 0o100750   # file regolare rwxr-x---
        ent.append(["init", reg, open(ksuinit, "rb").read()])
        reg = list(init[1]); reg[1] = 0o100644
        ent.append(["kernelsu.ko", reg, open(ko, "rb").read()])
        names = [e[0] for e in ent]
        assert all(names.count(n) == 1 for n in ("init", "init.real", "init.google", "kernelsu.ko"))
        ent.sort(key=lambda e: e[0])
        open(rd, "wb").write(gzip.compress(dump(ent), 9, mtime=0))
        cmd = ["mkbootimg"] + re.findall(r"'[^']*'|\S+", args)
        cmd = [c.strip("'") for c in cmd] + ["-o", out]
        subprocess.run(cmd, check=True)
        print(f"{out}: init=ksuinit, kernelsu.ko {os.path.getsize(ko)} byte")
    finally:
        shutil.rmtree(t)


if __name__ == "__main__":
    main()
