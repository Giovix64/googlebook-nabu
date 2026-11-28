#!/usr/bin/env python3
"""Boot animation "Googlebook OS" per lo Xiaomi Pad 5, nello stile di quella originale di Googlebook.

Riusa i fotogrammi originali (nuvola di luce colorata + logo "Googlebook"), li porta a 2560x1600
(orizzontale, il pannello è 1600x2560 e Android la ruota con ro.bootanim.set_orientation_0) e:
  - sostituisce "Designed for Gemini Intelligence" con "Xiaomi Pad 5 - nabu" e
    "ported by Giovix64 (AI help)", con la stessa dissolvenza della scritta originale.

Uso: make_bootanim.py <bootanimation originale estratta> <font GoogleSans-Regular.ttf> <uscita.zip>
"""
import glob
import os
import sys
import zipfile

import numpy as np
from PIL import Image, ImageDraw, ImageFont

SRC, FONT, OUT = sys.argv[1], sys.argv[2], sys.argv[3]
VW, VH = 2880, 1800                 # tela originale (desc.txt)
CW, CH = 2560, 1600                 # tela nuova
S = CH / VH                         # scala
TRIM_X = 739                        # posizione dei fotogrammi ritagliati 1402x1800 (trim.txt)
WORD = (843, 980, 311, 1088)        # logo "Googlebook" nel fotogramma (righe, colonne)
FOOT = (1560, 1625)                 # righe della scritta in basso

TITLE_SIZE = 129                    # px: maiuscole come la "G" del logo (106 px * S / 0.716)
LINE1, LINE2 = "Xiaomi Pad 5 - nabu", "ported by Giovix64 (AI help)"


def font(size, weight):
    f = ImageFont.truetype(FONT, size)
    try:
        f.set_variation_by_axes([weight])   # Google Sans è variabile (asse peso)
    except Exception:
        pass
    return f


def white_amount(a, rows, cols):
    """quanto testo bianco/grigio è visibile: pixel poco saturi, pesati per luminosità
    (segue sia la comparsa progressiva sia la dissolvenza in grigio del logo)"""
    r = a[rows[0]:rows[1], cols[0]:cols[1]].astype(int)
    lo, hi = r.min(axis=2), r.max(axis=2)
    m = (lo > 50) & (hi - lo < 30)
    return float(lo[m].sum())


def frames(part):
    return sorted(glob.glob(os.path.join(SRC, part, "*.png")))


parts = ["part0", "part1", "part2"]
ref = np.array(Image.open(frames("part1")[0]).convert("RGB"))
ref_word = white_amount(ref, WORD[:2], WORD[2:])
ref_foot = ref[FOOT[0]:FOOT[1]].max()

f_os = font(TITLE_SIZE, 600)
f_l1 = font(40, 500)
f_l2 = font(30, 400)

# larghezza di " OS" per ricentrare il titolo completo
probe = ImageDraw.Draw(Image.new("RGB", (10, 10)))
gap = int(TITLE_SIZE * 0.28)
os_w = probe.textlength("OS", font=f_os)
ADD_OS = False                                  # "OS" accanto al logo: scartato (non piaceva)
shift = int((gap + os_w) / 2) if ADD_OS else 0
word_right = (TRIM_X + WORD[3]) * S - shift     # bordo destro del logo nel canvas
baseline = 948 * S                              # linea di base del logo (misurata)

out = zipfile.ZipFile(OUT, "w", zipfile.ZIP_STORED)   # bootanimation: niente compressione
out.writestr("desc.txt", "%d %d 60\nc 1 0 part0\nc 120 0 part1\nc 1 0 part2\n" % (CW, CH))
for part in parts:
    for i, f in enumerate(frames(part)):
        a = np.array(Image.open(f).convert("RGB"))
        k_word = min(1.0, white_amount(a, WORD[:2], WORD[2:]) / ref_word)
        k_foot = min(1.0, a[FOOT[0]:FOOT[1]].max() / ref_foot)
        a[FOOT[0]:FOOT[1]] = 0                                  # via la scritta originale
        full = Image.new("RGB", (VW, VH))
        full.paste(Image.fromarray(a), (TRIM_X, 0))
        canvas = Image.new("RGB", (CW, CH))
        canvas.paste(full.resize((CW, CH), Image.LANCZOS), (-shift, 0))
        d = ImageDraw.Draw(canvas)
        k_os = k_word ** 2 if part == "part0" else k_word   # all'ingresso compare dopo il logo
        if ADD_OS and k_os > 0.02:
            g = int(255 * k_os)
            d.text((word_right + gap, baseline), "OS", font=f_os, fill=(g, g, g), anchor="ls")
        if k_foot > 0.02:
            g1, g2 = int(255 * k_foot), int(170 * k_foot)
            d.text((CW / 2, 1385), LINE1, font=f_l1, fill=(g1, g1, g1), anchor="ms")
            d.text((CW / 2, 1435), LINE2, font=f_l2, fill=(g2, g2, g2), anchor="ms")
        name = "%s/%s_%03d.png" % (part, part, i)
        tmp = os.path.join(os.path.dirname(OUT), "_frame.png")
        canvas.save(tmp, optimize=True)
        out.write(tmp, name)
    print(part, len(frames(part)), "fotogrammi")
out.close()
os.remove(os.path.join(os.path.dirname(OUT), "_frame.png"))
print("scritto", OUT)
