#!/usr/bin/env python3
"""Sfondo predefinito "Spark" (collezione Googlebook, autore BUCK) per lo Xiaomi Pad 5:
ritaglio 16:10 (schermo in orizzontale) + firma "Googlebook" / "nabu" in basso a destra (Google Sans).

Uso: make_spark.py <spark_light.jpg> <spark_dark.jpg> <GoogleSans-Regular.ttf> <cartella uscita>
"""
import os
import sys

from PIL import Image, ImageDraw, ImageFont

LIGHT, DARK, FONT, OUT = sys.argv[1:5]
W, H = 3200, 2000


def font(size, weight):
    f = ImageFont.truetype(FONT, size)
    try:
        f.set_variation_by_axes([weight])
    except Exception:
        pass
    return f


def make(src, dst, dark):
    im = Image.open(src).convert("RGB")
    s = im.width                                   # 5000x5000
    ch = int(s * H / W)
    im = im.crop((0, (s - ch) // 2, s, (s - ch) // 2 + ch)).resize((W, H), Image.LANCZOS)
    d = ImageDraw.Draw(im)
    main = (255, 255, 255) if dark else (32, 33, 36)
    sub = (190, 190, 200) if dark else (95, 99, 104)
    x, y = W - 150, H - 175
    d.text((x, y), "Googlebook", font=font(104, 500), fill=main, anchor="rs")
    d.text((x, y + 82), "nabu", font=font(62, 400), fill=sub, anchor="rs")
    im.save(dst, quality=92)


os.makedirs(OUT, exist_ok=True)
make(LIGHT, os.path.join(OUT, "spark_light.jpg"), dark=False)
make(DARK, os.path.join(OUT, "spark_dark.jpg"), dark=True)
print("ok")
