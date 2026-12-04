#!/usr/bin/env python3
"""Aggiunge al board-2.bin di ath10k (WCN3990) una voce per il chip del Pad 5 con i dati di calibrazione
generici ma con il dominio regolatorio "paese" invece di "mondiale".

Con il dominio mondiale (0x406C, quello dei dati generici) il driver ath tiene TUTTI i canali a 5 GHz in solo
ascolto (NO_IR) e ignora il paese impostato da Android: niente ricerca attiva, quindi niente reti 5 GHz
nascoste o con nome unico 2,4/5 GHz (band steering). Con un codice paese (0x8000 | paese) il driver segue
il paese impostato (gbos-regdom, dalla lingua di sistema).

Dati di calibrazione: u16 all'offset 20 = dominio; lo XOR di tutte le parole a 16 bit deve restare 0xFFFF
(si compensa con la parola all'offset 10, il checksum).

Uso: board_country.py <board-2.bin> <uscita> [codice paese numerico ath, predefinito 380 = Italia] [bdwlan.bin]
     con bdwlan.bin (calibrazione Xiaomi del Pad 5, partizione modem della ROM stock: image/bdwlan.bin) usa
     quei dati invece di quelli generici di riferimento
"""
import struct, sys

src, out = sys.argv[1], sys.argv[2]
ctry = int(sys.argv[3]) if len(sys.argv) > 3 else 380
bdf = open(sys.argv[4], "rb").read() if len(sys.argv) > 4 else None
SRC_NAME, NEW_NAME = "bus=snoc,qmi-board-id=ff", "bus=snoc,qmi-board-id=ff,qmi-chip-id=4320"
d = open(src, "rb").read()
magic = b"QCA-ATH10K-BOARD\0"
assert d.startswith(magic)
i = (len(magic) + 3) & ~3
boards = {}
while i + 8 <= len(d):
    ie, ln = struct.unpack("<II", d[i:i + 8]); data = d[i + 8:i + 8 + ln]
    if ie == 0:
        j, name = 0, None
        while j + 8 <= len(data):
            sie, sl = struct.unpack("<II", data[j:j + 8]); sd = data[j + 8:j + 8 + sl]
            if sie == 0: name = sd.decode()
            else: boards[name] = sd
            j += 8 + ((sl + 3) & ~3)
    i += 8 + ((ln + 3) & ~3)
if NEW_NAME in boards: raise SystemExit(f"{NEW_NAME} c'è già")

def xor16(b):
    x = 0
    for (v,) in struct.iter_unpack("<H", b): x ^= v
    return x

b = bytearray(bdf if bdf is not None else boards[SRC_NAME])
assert len(b) == len(boards[SRC_NAME]), "dimensione dei dati di calibrazione diversa da quella attesa"
assert xor16(b) == 0xFFFF, "dati generici con checksum inatteso"
old = struct.unpack_from("<H", b, 20)[0]
new = 0x8000 | ctry
struct.pack_into("<H", b, 20, new)
ck = struct.unpack_from("<H", b, 10)[0]
struct.pack_into("<H", b, 10, ck ^ old ^ new)
assert xor16(b) == 0xFFFF

def sub(t, payload):
    return struct.pack("<II", t, len(payload)) + payload + b"\0" * (-len(payload) % 4)
board_ie = sub(0, NEW_NAME.encode()) + sub(1, bytes(b))
res = d + b"\0" * (-len(d) % 4) + struct.pack("<II", 0, len(board_ie)) + board_ie
open(out, "wb").write(res)
print(f"{NEW_NAME}: dominio {old:#06x} -> {new:#06x}, checksum ok")
