#!/usr/bin/env python3
"""Aggiunge un blocco bootconfig in coda a un initrd (formato del kernel Linux).

Formato: <dati> <size le32> <checksum le32> "#BOOTCONFIG\\n"
dove checksum = somma dei byte dei dati (dati terminati da \\0, allineati a 4).

Uso: mkbootconfig.py INITRD_IN INITRD_OUT chiave=valore [chiave=valore ...]
"""
import struct
import sys


def main():
    src, dst, *pairs = sys.argv[1:]
    text = "".join(f"{p}\n" for p in pairs).encode() + b"\0"
    text += b"\0" * (-len(text) % 4)
    csum = sum(text) & 0xFFFFFFFF
    with open(src, "rb") as f:
        initrd = f.read()
    with open(dst, "wb") as f:
        f.write(initrd)
        f.write(text)
        f.write(struct.pack("<II", len(text), csum))
        f.write(b"#BOOTCONFIG\n")


if __name__ == "__main__":
    main()
