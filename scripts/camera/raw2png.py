#!/usr/bin/env python3
"""Converte un fotogramma Bayer 10 bit "MIPI packed" (4 pixel in 5 byte) in PNG a metà risoluzione.
Demosaicizzazione semplice 2x2, bilanciamento del bianco grigio-medio e guadagno automatico (solo per controllo).
Uso: raw2png.py <file.raw> <larghezza> <altezza> <bytesperline> <ordine: grbg|rggb|bggr|gbrg> <uscita.png> [nero]"""
import struct, sys, zlib
raw, w, h, bpl, order, out = sys.argv[1], int(sys.argv[2]), int(sys.argv[3]), int(sys.argv[4]), sys.argv[5], sys.argv[6]
d = open(raw, "rb").read()
def row(y):
    b = d[y * bpl: y * bpl + w * 5 // 4]
    px = []
    for i in range(0, len(b) - 4, 5):
        lo = b[i + 4]
        px += [(b[i] << 2) | (lo & 3), (b[i + 1] << 2) | ((lo >> 2) & 3), (b[i + 2] << 2) | ((lo >> 4) & 3), (b[i + 3] << 2) | (lo >> 6)]
    return px
BLACK = int(sys.argv[7]) if len(sys.argv) > 7 else 64   # livello del nero del sensore (OmniVision: 64 su 1023)
W, H = w // 2, h // 2
img = []
sr = sg = sb = 0
for y in range(H):
    a, b = row(2 * y), row(2 * y + 1)
    line = []
    for x in range(W):
        q = [max(v - BLACK, 0) for v in (a[2 * x], a[2 * x + 1], b[2 * x], b[2 * x + 1])]
        r = q[order.index("r")]; bl = q[order.index("b")]
        g = (sum(q) - r - bl) / 2
        line.append((r, g, bl)); sr += r; sg += g; sb += bl
    img.append(line)
n = W * H; mr, mg, mb = sr / n, sg / n, sb / n
gr, gb = mg / max(mr, 1), mg / max(mb, 1)              # bianco grigio-medio
vals = sorted(p[1] for line in img[::8] for p in line[::8]); top = vals[int(len(vals) * 0.98)] or 1
k = 255.0 / top
rows = bytearray()
for line in img:
    rows.append(0)
    for r, g, bl in line:
        for v in (r * gr * k, g * k, bl * gb * k):
            v = 255 * (min(v, 255) / 255) ** (1 / 2.2)
            rows.append(int(v))
png = b"\x89PNG\r\n\x1a\n"
def chunk(t, data): return struct.pack(">I", len(data)) + t + data + struct.pack(">I", zlib.crc32(t + data) & 0xffffffff)
png += chunk(b"IHDR", struct.pack(">IIBBBBB", W, H, 8, 2, 0, 0, 0)) + chunk(b"IDAT", zlib.compress(bytes(rows), 6)) + chunk(b"IEND", b"")
open(out, "wb").write(png)
print(f"{out}: {W}x{H}, medie grezze R={mr:.0f} G={mg:.0f} B={mb:.0f} (su 1023)")
