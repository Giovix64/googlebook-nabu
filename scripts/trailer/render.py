#!/usr/bin/env python3
"""Trailer "Googlebook OS on Xiaomi Pad 5" (silent), shown at the end of the setup and on the welcome back screen.

Every frame is drawn here (Material 3 Expressive look of the Device helper): turning/morphing shapes, kinetic type in
Google Sans Flex, real tablet screenshots in rounded cards with springs and slow zooms, shape wipes between scenes.
Frames are rendered in parallel and piped to ffmpeg (H.264, yuv420p, 30 fps).

  python3 -I scripts/trailer/render.py <shots dir> <font.ttf> <out.mp4> [--preview SECONDS]

Shots (PNG): android1 (Android windows), code + firefox (Linux windows), pen (Settings for tablet > Pen),
magic (Gemini Magic Pointer card), circle (Circle to Search). A missing one is
drawn as a labelled placeholder. Texts: TEXT below (English: the trailer is the same for every language).
"""
import math
import os
import subprocess
import sys
from multiprocessing import Pool

from PIL import Image, ImageChops, ImageDraw, ImageFilter, ImageFont

W, H, FPS = 1920, 1200, 30
BG = (14, 17, 22)
S1, S2, S3 = (24, 28, 34), (31, 36, 44), (38, 44, 53)
TEXT, TEXT2, TEXT3 = (230, 232, 238), (196, 202, 212), (169, 176, 188)
BLUE, BLUE_C, ON_BLUE = (168, 199, 250), (31, 58, 102), (6, 46, 111)
GREEN, GREEN_C = (109, 213, 140), (15, 61, 34)
YELLOW, YELLOW_C = (253, 214, 99), (74, 59, 0)
CORAL, CORAL_C = (255, 180, 171), (92, 26, 20)
PURPLE, PURPLE_C = (215, 186, 255), (42, 33, 64)

TEXT_EN = {
    "title": "Googlebook OS", "sub": "on Xiaomi Pad 5",
    "android": "Your Android apps.", "android2": "In real windows, side by side.",
    "linux": "And Linux, right next to it.", "linux2": "Thousands of apps from Flathub.",
    "pen": "The pen does more.", "pen2": "One button. Any shortcut.",
    "magic": "Magic Pointer", "circle": "Circle to Search", "shot": "Screenshot",
    "end": "Googlebook OS", "end2": "Xiaomi Pad 5",
}
T = TEXT_EN

# scene start times (s)
SCENES = [("intro", 0.0), ("android", 4.6), ("linux", 12.8), ("pen", 22.4), ("outro", 33.6)]
DURATION = 39.0
WIPES = [(4.6, BLUE), (12.8, GREEN), (22.4, YELLOW), (33.6, PURPLE)]   # shape wipe centred on these times

SHOTS, FONT = None, None
_cache = {}


# ---------------------------------------------------------------- easing
def clamp(x, a=0.0, b=1.0):
    return max(a, min(b, x))


def ease_out_back(x, s=1.7):
    x = clamp(x) - 1
    return 1 + (s + 1) * x ** 3 + s * x ** 2


def ease_out(x):
    x = clamp(x)
    return 1 - (1 - x) ** 3


def ease_in_out(x):
    x = clamp(x)
    return 4 * x ** 3 if x < .5 else 1 - (-2 * x + 2) ** 3 / 2


def prog(t, start, dur):
    return clamp((t - start) / dur)


# ---------------------------------------------------------------- resources
def font(size, wght=600):
    key = ("f", size, wght)
    if key not in _cache:
        f = ImageFont.truetype(FONT, size)
        try:   # axes: opsz, wdth, wght, GRAD, ROND, slnt
            f.set_variation_by_axes([min(144, max(6, size // 2)), 100, wght, 0, 100, 0])
        except Exception:
            pass
        _cache[key] = f
    return _cache[key]


def shot(name, w, h, radius):
    """Screenshot scaled to w x h (cover), rounded corners; placeholder if missing."""
    key = ("s", name, w, h, radius)
    if key in _cache:
        return _cache[key]
    p = os.path.join(SHOTS, name + ".png")
    if os.path.exists(p):
        im = Image.open(p).convert("RGB")
        sw, sh = im.size
        k = max(w / sw, h / sh)
        im = im.resize((max(w, round(sw * k)), max(h, round(sh * k))), Image.LANCZOS)
        x0, y0 = (im.width - w) // 2, (im.height - h) // 2
        im = im.crop((x0, y0, x0 + w, y0 + h))
    else:
        im = Image.new("RGB", (w, h), S2)
        d = ImageDraw.Draw(im)
        d.text((w // 2, h // 2), "[" + name + "]", fill=TEXT3, font=font(max(18, h // 10), 600), anchor="mm")
    mask = Image.new("L", (w * 2, h * 2), 0)
    ImageDraw.Draw(mask).rounded_rectangle((0, 0, w * 2 - 1, h * 2 - 1), radius * 2, fill=255)
    mask = mask.resize((w, h), Image.LANCZOS)
    im = im.convert("RGBA")
    im.putalpha(mask)
    _cache[key] = im
    return im


def shape_points(lobes, depth, r, cx, cy, rot, n=180):
    pts = []
    for i in range(n):
        th = 2 * math.pi * i / n
        rr = r if lobes == 0 else r * (1 - depth + depth * math.cos(lobes * th))
        pts.append((cx + rr * math.cos(th + rot), cy + rr * math.sin(th + rot)))
    return pts


COOKIE, CLOVER, BURST, FLOWER, CIRCLE = (9, .07), (4, .2), (12, .1), (8, .14), (0, 0)


def draw_shape(img, shape, color, cx, cy, r, rot=0.0, alpha=255):
    """Antialiased Material shape (drawn 2x in its own box, then scaled down)."""
    if r < 1 or alpha <= 0:
        return
    s = 2
    box = int(r * 2 + 8)
    layer = Image.new("L", (box * s, box * s), 0)
    ImageDraw.Draw(layer).polygon(shape_points(shape[0], shape[1], r * s, box * s / 2, box * s / 2, rot), fill=alpha)
    layer = layer.resize((box, box), Image.LANCZOS)
    x, y = int(cx - box / 2), int(cy - box / 2)
    solid = Image.new("RGBA", (box, box), color + (255,))
    solid.putalpha(layer)
    img.alpha_composite(solid, (x, y)) if 0 <= x and 0 <= y and x + box <= img.width and y + box <= img.height \
        else paste_clipped(img, solid, x, y)


def paste_clipped(img, src, x, y):
    l, t = max(0, -x), max(0, -y)
    r, b = min(src.width, img.width - x), min(src.height, img.height - y)
    if r <= l or b <= t:
        return
    img.alpha_composite(src.crop((l, t, r, b)), (x + l, y + t))


def card(img, name, cx, cy, w, h, scale=1.0, alpha=1.0, radius=28, zoom=1.0, shadow=True):
    """Screenshot card centred on cx, cy; zoom > 1 = slow Ken Burns inside the card."""
    w2, h2 = max(4, int(w * scale)), max(4, int(h * scale))
    if alpha <= 0.01:
        return
    inner = shot(name, int(w2 * zoom), int(h2 * zoom), int(radius * scale * zoom))
    if zoom != 1.0:
        x0, y0 = (inner.width - w2) // 2, (inner.height - h2) // 2
        inner = inner.crop((x0, y0, x0 + w2, y0 + h2))
        m = Image.new("L", (w2, h2), 0)
        ImageDraw.Draw(m).rounded_rectangle((0, 0, w2 - 1, h2 - 1), int(radius * scale), fill=255)
        inner.putalpha(ImageChops.multiply(inner.getchannel("A"), m))
    if alpha < 1:
        inner = inner.copy()
        inner.putalpha(inner.getchannel("A").point(lambda v: int(v * alpha)))
    x, y = int(cx - w2 / 2), int(cy - h2 / 2)
    if shadow:
        sh = Image.new("RGBA", (w2 + 80, h2 + 80), (0, 0, 0, 0))
        ImageDraw.Draw(sh).rounded_rectangle((40, 50, w2 + 40, h2 + 50), int(radius * scale), fill=(0, 0, 0, int(140 * alpha)))
        sh = sh.filter(ImageFilter.GaussianBlur(22))
        paste_clipped(img, sh, x - 40, y - 40)
    paste_clipped(img, inner, x, y)


def text(img, s, x, y, size, color, wght=600, anchor="la", t=1.0, rise=40, stagger=0.06):
    """Kinetic text: words rise with a spring, one after the other. t = progress of the entrance (0..1+)."""
    f = font(size, wght)
    words = s.split(" ")
    d = ImageDraw.Draw(img)
    total = d.textlength(s, font=f)
    if anchor[0] == "m":
        x -= total / 2
    cx = x
    for i, w in enumerate(words):
        k = clamp((t - i * stagger) / (1 - stagger * (len(words) - 1) if len(words) > 1 else 1))
        e = ease_out_back(k, 1.4)
        a = int(255 * clamp(k * 2))
        if a > 0:
            layer = Image.new("RGBA", (int(d.textlength(w, font=f)) + 20, int(size * 1.5)), (0, 0, 0, 0))
            ImageDraw.Draw(layer).text((0, int(size * .15)), w, fill=color + (a,), font=f)
            paste_clipped(img, layer, int(cx), int(y + (1 - e) * rise))
        cx += d.textlength(w + " ", font=f)


def chip(img, s, cx, cy, bg, fg, t=1.0, size=30):
    e = ease_out_back(t, 2.0)
    if e <= 0.02:
        return
    f = font(size, 650)
    tw = ImageDraw.Draw(img).textlength(s, font=f)
    w, h = (tw + size * 1.4) * e, size * 1.9 * e
    layer = Image.new("RGBA", (int(w) + 2, int(h) + 2), (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    d.rounded_rectangle((0, 0, w, h), h / 2, fill=bg + (255,))
    if e > .7:
        d.text((w / 2, h / 2), s, fill=fg, font=font(max(6, int(size * e)), 650), anchor="mm")
    paste_clipped(img, layer, int(cx - w / 2), int(cy - h / 2))


# ---------------------------------------------------------------- scenes
def bg_shapes(img, t, specs, enter=0.0, leave=None):
    """specs: (shape, color, x, y, r, spin deg/s, delay)."""
    for shape, color, x, y, r, spin, delay in specs:
        k = ease_out_back(prog(t, enter + delay, .9), 1.6)
        if leave is not None:
            k *= 1 - ease_in_out(prog(t, leave, .6))
        draw_shape(img, shape, color, x, y, r * k, math.radians(spin * t))


def scene_intro(img, t):
    bg_shapes(img, t, [
        (COOKIE, BLUE, 1730, 180, 240, 12, .15), (CLOVER, GREEN, 380, 900, 250, -9, .3),
        (BURST, YELLOW, 1650, 980, 170, 16, .45), (CIRCLE, PURPLE, 260, 260, 70, 0, .6),
        (FLOWER, CORAL, 900, 1080, 120, 10, .7)], leave=3.9)
    text(img, T["title"], W / 2, 430, 170, TEXT, 680, "ma", prog(t, .5, 1.1), rise=60)
    text(img, T["sub"], W / 2, 660, 72, TEXT2, 480, "ma", prog(t, 1.6, .9))


def scene_android(img, t):
    text(img, T["android"], 110, 170, 92, TEXT, 650, t=prog(t, .2, .9))
    text(img, T["android2"], 112, 300, 44, TEXT2, 450, t=prog(t, .8, .9))
    bg_shapes(img, t, [(COOKIE, BLUE_C, 260, 900, 300, 6, 0), (CIRCLE, S2, 1750, 200, 140, 0, .2)])
    e = ease_out_back(prog(t, .5, 1.0), 1.2)
    x = 1180 + (1 - e) * 900
    z = 1 + 0.12 * ease_in_out(prog(t, 1.2, 7.0))
    card(img, "android1", x, 760, 1088, 680, zoom=z)


def scene_linux(img, t):
    bg_shapes(img, t, [(CLOVER, GREEN_C, 1720, 1060, 260, -7, 0), (BURST, S2, 160, 1080, 160, 10, .1)])
    text(img, T["linux"], 110, 110, 84, TEXT, 650, t=prog(t, .2, .9))
    for i, (n, x) in enumerate((("code", 590), ("firefox", 1330))):
        k = prog(t, .7 + i * .45, 1.1)
        e = ease_out_back(k, 1.4)
        z = 1 + .07 * ease_in_out(prog(t, 1.2 + i * .45, 8))
        card(img, n, x, 720 + (1 - e) * 380, 720, 812, scale=.55 + .45 * e, alpha=clamp(k * 2), radius=30, zoom=z)
    chip(img, T["linux2"], 1500, 160, GREEN, GREEN_C, prog(t, 2.6, .8), 32)


def pen_art(img, cx, cy, t, glow_btn=None, glow=0.0):
    layer = Image.new("RGBA", (400, 700), (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    w, top, ln = 84, 120, 430
    d.rounded_rectangle((200 - w / 2, top, 200 + w / 2, top + ln), w / 2, fill=TEXT + (255,))
    d.polygon([(200 - w / 2 + 6, top + ln - 30), (200 + w / 2 - 6, top + ln - 30), (200, top + ln + 60)], fill=TEXT + (255,))
    d.rounded_rectangle((176, top + 36, 224, top + 46), 5, fill=BLUE + (255,))
    for i, by in enumerate((top + 170, top + 245)):
        on = glow_btn == i
        if on and glow > 0:
            d.rounded_rectangle((200 + w / 2 - 22, by - 18, 200 + w / 2 + 40, by + 78), 26, fill=BLUE + (int(120 * glow),))
        d.rounded_rectangle((200 + w / 2 - 8, by, 200 + w / 2 + 12, by + 58), 10, fill=(BLUE if on else (142, 150, 163)) + (255,))
    layer = layer.rotate(-14 + 3 * math.sin(t * 1.3), resample=Image.BICUBIC)
    paste_clipped(img, layer, int(cx - 200), int(cy - 350))


def scene_pen(img, t):
    bg_shapes(img, t, [(BURST, YELLOW_C, 1700, 1040, 230, 9, 0), (CIRCLE, S2, 140, 200, 120, 0, .1)])
    text(img, T["pen"], 110, 130, 88, TEXT, 650, t=prog(t, .2, .9))
    text(img, T["pen2"], 112, 250, 44, TEXT2, 450, t=prog(t, .8, .9))
    k = ease_out_back(prog(t, .6, 1.0), 1.3)
    beats = [(.7, "pen", None, None, None, None, (1150, 615)),
             (3.1, "magic", T["magic"], BLUE, BLUE_C, 1, (470, 705)),
             (5.7, "circle", T["circle"], GREEN, GREEN_C, 1, (1088, 680)),
             (8.3, "android1", T["shot"], YELLOW, YELLOW_C, 0, (1088, 680))]
    btn, glow = None, 0.0
    for start, n, label, col, colc, b, size in beats:
        if b is not None and start - .1 <= t < start + .7:
            btn, glow = b, 1 - prog(t, start, .7)
    pen_art(img, 360, 760 + (1 - k) * 500, t, btn, glow)
    for i, (start, n, label, col, colc, b, size) in enumerate(beats):
        end = beats[i + 1][0] if i + 1 < len(beats) else 99
        kin = prog(t, start, .9)
        kout = ease_in_out(prog(t, end - .1, .5))
        if kin <= 0 or kout >= 1:
            continue
        e = ease_out_back(kin, 1.4)
        x = 1200 + kout * -60
        card(img, n, x, 700, size[0], size[1], scale=.6 + .4 * e, alpha=clamp(kin * 2) * (1 - kout), zoom=1 + .04 * kin)
        if label:
            chip(img, label, x, 1110, col, colc, prog(t, start + .3, .7) * (1 - kout), 32)
        if label == T["shot"] and 0 < t - start - .5 < .35:   # screenshot flash
            fl = Image.new("RGBA", (W, H), (255, 255, 255, int(200 * (1 - (t - start - .5) / .35))))
            img.alpha_composite(fl)


def scene_outro(img, t):
    bg_shapes(img, t, [
        (COOKIE, BLUE, 960, 560, 260, 14, .0), (CLOVER, GREEN, 520, 760, 150, -10, .15),
        (BURST, YELLOW, 1400, 760, 120, 18, .3), (FLOWER, CORAL, 1300, 330, 90, 12, .45),
        (CIRCLE, PURPLE, 600, 330, 60, 0, .6)])
    text(img, T["end"], W / 2, 940, 112, TEXT, 680, "ma", prog(t, .6, 1.0), rise=50)
    text(img, T["end2"], W / 2, 1080, 52, TEXT2, 480, "ma", prog(t, 1.3, .9))


SCENE_FN = {"intro": scene_intro, "android": scene_android, "linux": scene_linux, "pen": scene_pen,
            "outro": scene_outro}


def wipe(img, t):
    """Shape wipe: grows over the cut (covers the screen at the cut time), then shrinks away."""
    for tc, col in WIPES:
        d = t - tc
        if -.45 < d < .45:
            k = 1 - abs(d) / .45
            r = ease_in_out(k) * 1300
            draw_shape(img, COOKIE, col, W / 2, H / 2, r, math.radians(90 * d))


def frame(i):
    t = i / FPS
    img = Image.new("RGBA", (W, H), BG + (255,))
    name, start = SCENES[0]
    for n, s in SCENES:
        if t >= s:
            name, start = n, s
    SCENE_FN[name](img, t - start)
    wipe(img, t)
    return img.convert("RGB").tobytes()


def init(shots, fnt):
    global SHOTS, FONT
    SHOTS, FONT = shots, fnt


def main():
    shots, fnt, out = sys.argv[1], sys.argv[2], sys.argv[3]
    dur = DURATION
    if "--preview" in sys.argv:
        dur = float(sys.argv[sys.argv.index("--preview") + 1])
    n = int(dur * FPS)
    ff = subprocess.Popen(["ffmpeg", "-y", "-loglevel", "error", "-f", "rawvideo", "-pix_fmt", "rgb24",
                           "-s", f"{W}x{H}", "-r", str(FPS), "-i", "-", "-an", "-c:v", "libx264", "-preset", "slow",
                           "-crf", "19", "-pix_fmt", "yuv420p", "-movflags", "+faststart", out], stdin=subprocess.PIPE)
    with Pool(os.cpu_count(), initializer=init, initargs=(shots, fnt)) as p:
        for k, b in enumerate(p.imap(frame, range(n), chunksize=4)):
            ff.stdin.write(b)
            if k % 150 == 0:
                print(f"{k}/{n}", flush=True)
    ff.stdin.close()
    ff.wait()
    print("ok", out)


if __name__ == "__main__":
    main()
