#!/usr/bin/env python3
"""Allunga un'immagine disco GPT e sposta una partizione nello spazio nuovo in coda.

La partizione spostata parte vuota (zeri): Android la vede "wiped" e la formatta.
Riscrive GPT primaria, GPT di backup e MBR protettivo con i CRC corretti.

Uso: gpt_grow_part.py DISCO NOME_PARTIZIONE GIB_DA_AGGIUNGERE
"""
import os
import struct
import sys
import zlib

SECTOR = 512


def crc(b):
    return zlib.crc32(b) & 0xFFFFFFFF


def main():
    path, name, add_gib = sys.argv[1], sys.argv[2], int(sys.argv[3])
    with open(path, "r+b") as f:
        f.seek(SECTOR)
        hdr = bytearray(f.read(92))
        assert hdr[:8] == b"EFI PART", "niente GPT"
        (my_lba, alt_lba, first_use, last_use) = struct.unpack_from("<QQQQ", hdr, 24)
        (ent_lba, n_ent, ent_size) = struct.unpack_from("<QII", hdr, 72)
        f.seek(ent_lba * SECTOR)
        ents = bytearray(f.read(n_ent * ent_size))

        old_size = os.path.getsize(path)
        new_size = old_size + add_gib * 2**30
        total = new_size // SECTOR
        ent_sectors = (n_ent * ent_size + SECTOR - 1) // SECTOR

        idx = None
        for i in range(n_ent):
            e = ents[i * ent_size:(i + 1) * ent_size]
            if e[56:128].decode("utf-16-le").rstrip("\0") == name:
                idx = i
        if idx is None:
            sys.exit(f"partizione {name} non trovata")

        first = (old_size // SECTOR + 2047) // 2048 * 2048
        last = (total - 1 - ent_sectors - 1) // 8 * 8 - 1
        o = idx * ent_size
        struct.pack_into("<QQ", ents, o + 32, first, last)

        f.truncate(new_size)
        # area nuova a zero all'inizio (dove andrebbe il superblocco): è già sparsa/zero,
        # ma lo scriviamo esplicitamente per sicurezza
        f.seek(first * SECTOR)
        f.write(bytes(1 << 20))

        ents_crc = crc(bytes(ents))
        # GPT primaria
        struct.pack_into("<QQQQ", hdr, 24, 1, total - 1, first_use, total - 2 - ent_sectors)
        struct.pack_into("<I", hdr, 88, ents_crc)
        struct.pack_into("<I", hdr, 16, 0)
        struct.pack_into("<I", hdr, 16, crc(bytes(hdr)))
        f.seek(SECTOR); f.write(hdr)
        f.seek(ent_lba * SECTOR); f.write(ents)
        # GPT di backup in coda
        bhdr = bytearray(hdr)
        struct.pack_into("<QQ", bhdr, 24, total - 1, 1)
        struct.pack_into("<Q", bhdr, 72, total - 1 - ent_sectors)
        struct.pack_into("<I", bhdr, 16, 0)
        struct.pack_into("<I", bhdr, 16, crc(bytes(bhdr)))
        f.seek((total - 1 - ent_sectors) * SECTOR); f.write(ents)
        f.seek((total - 1) * SECTOR); f.write(bhdr + bytes(SECTOR - len(bhdr)))
        # MBR protettivo: dimensione della partizione 0xEE
        f.seek(446)
        mbr = bytearray(f.read(16))
        if mbr[4] == 0xEE:
            struct.pack_into("<I", mbr, 12, min(total - 1, 0xFFFFFFFF))
            f.seek(446); f.write(mbr)
    gib = (last - first + 1) * SECTOR / 2**30
    print(f"{name}: settori {first}..{last} ({gib:.1f} GiB), disco {new_size / 2**30:.1f} GiB")


if __name__ == "__main__":
    main()
