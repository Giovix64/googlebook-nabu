#!/usr/bin/env python3
"""Estrae la .config incorporata (CONFIG_IKCONFIG) da un kernel arm64.

Gestisce Image grezza, gzip e lz4 (legacy o frame, tramite il comando lz4).
Uso: ikconfig.py KERNEL > kernel.config
"""
import gzip
import subprocess
import sys
import zlib


def decompress(data):
    if data[:2] == b"\x1f\x8b":
        return gzip.decompress(data)
    if data[:4] in (b"\x02\x21\x4c\x18", b"\x04\x22\x4d\x18"):
        return subprocess.run(["lz4", "-dc"], input=data, capture_output=True, check=True).stdout
    return data


def main():
    data = decompress(open(sys.argv[1], "rb").read())
    start = data.find(b"IKCFG_ST")
    if start < 0:
        sys.exit("IKCFG_ST non trovato: il kernel non ha CONFIG_IKCONFIG (prova /proc/config.gz o i moduli)")
    end = data.find(b"IKCFG_ED", start)
    blob = data[start + 8:end]
    sys.stdout.write(zlib.decompress(blob, 16 + zlib.MAX_WBITS).decode())


if __name__ == "__main__":
    main()
