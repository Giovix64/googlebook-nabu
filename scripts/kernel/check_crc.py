#!/usr/bin/env python3
"""Verifica che i CRC dei simboli del nostro build coincidano con quelli del kernel di Google.

Ogni modulo Google registra, per ogni simbolo del kernel che usa, il CRC atteso
(sezioni __versions, oppure __version_ext_crcs/__version_ext_names con
EXTENDED_MODVERSIONS). Se il nostro Module.symvers dà lo stesso CRC, il nostro
build è ABI-compatibile con il kernel di mica e i nostri moduli si caricheranno.

Uso: check_crc.py Module.symvers modulo_google.ko [...]
"""
import struct
import sys


def sections(path):
    d = open(path, "rb").read()
    shoff, = struct.unpack_from("<Q", d, 0x28)
    shentsize, shnum, shstrndx = struct.unpack_from("<HHH", d, 0x3A)
    hdrs = [struct.unpack_from("<IIQQQQIIQQ", d, shoff + i * shentsize) for i in range(shnum)]
    strtab = hdrs[shstrndx]
    names = d[strtab[4]:strtab[4] + strtab[5]]
    out = {}
    for h in hdrs:
        nm = names[h[0]:names.index(b"\0", h[0])].decode()
        out[nm] = d[h[4]:h[4] + h[5]]
    return out


def crcs(path):
    s = sections(path)
    res = {}
    if "__version_ext_crcs" in s and "__version_ext_names" in s:
        c = s["__version_ext_crcs"]
        names = s["__version_ext_names"].split(b"\0")
        for i in range(len(c) // 4):
            res[names[i].decode()] = struct.unpack_from("<I", c, 4 * i)[0]
    if "__versions" in s:
        v = s["__versions"]
        for off in range(0, len(v), 64):
            crc, = struct.unpack_from("<Q", v, off)
            name = v[off + 8:off + 64].split(b"\0")[0].decode()
            if name:
                res[name] = crc & 0xFFFFFFFF
    return res


def main():
    ours = {}
    for ln in open(sys.argv[1]):
        f = ln.split("\t")
        ours[f[1]] = int(f[0], 16)
    ok = bad = missing = 0
    bad_list = []
    for ko in sys.argv[2:]:
        for sym, crc in crcs(ko).items():
            if sym not in ours:
                missing += 1
            elif ours[sym] == crc:
                ok += 1
            else:
                bad += 1
                bad_list.append((sym, ko.rsplit("/", 1)[-1], crc, ours[sym]))
    print(f"CRC uguali: {ok}   diversi: {bad}   non nel nostro build: {missing}")
    for sym, ko, g, o in bad_list[:25]:
        print(f"  {sym:40s} {ko:30s} google={g:08x} nostro={o:08x}")


if __name__ == "__main__":
    main()
