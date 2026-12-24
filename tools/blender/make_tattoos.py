"""Draw fighter_f's tattoo decals (transparent PNGs, dark ink) with PIL.

    python3 tools/blender/make_tattoos.py

Writes assets/characters/looks/fighter_f/{roma,vine,vine_back}.png. The build
projects them onto the skin (see the preset's look.decals). Fine-line style:
thin stems, almond leaves, a feather, a small dragonfly.
"""
import math
import os
import random

from PIL import Image, ImageDraw, ImageFont

OUT = os.path.join(os.path.dirname(__file__), "..", "..", "assets", "characters", "looks", "fighter_f")
INK = (40, 44, 54)
FONT = "/usr/share/fonts/opentype/urw-base35/Z003-MediumItalic.otf"


def bezier(p0, p1, p2, p3, n=60):
    pts = []
    for i in range(n + 1):
        t = i / n
        a, b, c, d = (1 - t) ** 3, 3 * t * (1 - t) ** 2, 3 * t * t * (1 - t), t ** 3
        pts.append((a * p0[0] + b * p1[0] + c * p2[0] + d * p3[0], a * p0[1] + b * p1[1] + c * p2[1] + d * p3[1]))
    return pts


def line(d, pts, w):
    d.line(pts, fill=INK + (255,), width=w, joint="curve")


def leaf(d, base, ang, length, width, fill=True):
    """Almond leaf from `base` pointing at angle `ang` (radians)."""
    ca, sa = math.cos(ang), math.sin(ang)
    pts = []
    for i in range(21):
        t = i / 20
        x, y = t * length, math.sin(t * math.pi) * width * (1 - 0.3 * t)
        pts.append((base[0] + x * ca - y * sa, base[1] + x * sa + y * ca))
    for i in range(20, -1, -1):
        t = i / 20
        x, y = t * length, -math.sin(t * math.pi) * width * 0.6 * (1 - 0.3 * t)
        pts.append((base[0] + x * ca - y * sa, base[1] + x * sa + y * ca))
    d.polygon(pts, fill=INK + (220,) if fill else None, outline=INK + (255,))


def tangent(pts, i):
    a, b = pts[max(i - 1, 0)], pts[min(i + 1, len(pts) - 1)]
    return math.atan2(b[1] - a[1], b[0] - a[0])


def stem_with_leaves(d, pts, w, every, rnd, leaf_len=(38, 70)):
    line(d, pts, w)
    side = 1
    for i in range(every // 2, len(pts) - 3, every):
        ang = tangent(pts, i) + side * rnd.uniform(0.5, 0.9)
        leaf(d, pts[i], ang, rnd.uniform(*leaf_len), rnd.uniform(13, 20), fill=rnd.random() < 0.7)
        side = -side


def feather(d, base, ang, length):
    ca, sa = math.cos(ang), math.sin(ang)
    tip = (base[0] + ca * length, base[1] + sa * length)
    line(d, [base, tip], 7)
    for i in range(4, 26):
        t = i / 26
        p = (base[0] + ca * length * t, base[1] + sa * length * t)
        for s in (-1, 1):
            a2 = ang + s * 0.9
            l = math.sin(t * math.pi) * length * 0.22
            line(d, [p, (p[0] + math.cos(a2) * l, p[1] + math.sin(a2) * l)], 3)


def dragonfly(d, c, s):
    line(d, [(c[0], c[1] - s), (c[0], c[1] + s * 1.4)], 7)
    for dy, k in ((-0.35, 1.0), (0.05, 0.85)):
        for sx in (-1, 1):
            d.ellipse([c[0] + sx * s * 0.1 - (0 if sx > 0 else s * 1.1 * k), c[1] + dy * s - s * 0.18,
                       c[0] + sx * s * 0.1 + (s * 1.1 * k if sx > 0 else 0), c[1] + dy * s + s * 0.18],
                      outline=INK + (255,), width=5)


def vine():
    """Front/outer view of the right shoulder and upper arm; top of image = shoulder."""
    rnd = random.Random(3)
    im = Image.new("RGBA", (900, 1500), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    main = bezier((520, 20), (260, 380), (700, 760), (420, 1450), 120)
    stem_with_leaves(d, main, 10, 14, rnd, (60, 100))
    swirl = bezier((520, 40), (900, 160), (820, 520), (520, 470), 80)
    stem_with_leaves(d, swirl, 8, 16, rnd, (55, 90))
    branch = bezier((470, 700), (250, 760), (200, 980), (300, 1150), 70)
    stem_with_leaves(d, branch, 6, 12, rnd, (45, 75))
    feather(d, (430, 360), -2.15, 230)
    dragonfly(d, (230, 640), 55)
    return im


def vine_back():
    """Back of the right shoulder toward the neck: arcs and a feather."""
    rnd = random.Random(5)
    im = Image.new("RGBA", (1000, 800), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    arc1 = bezier((80, 160), (420, 60), (820, 260), (900, 700), 100)
    stem_with_leaves(d, arc1, 9, 15, rnd, (55, 90))
    arc2 = bezier((180, 300), (520, 260), (700, 520), (620, 780), 80)
    stem_with_leaves(d, arc2, 7, 14, rnd, (45, 75))
    feather(d, (160, 200), -0.3, 220)
    return im


def roma():
    font = ImageFont.truetype(FONT, 220)
    im = Image.new("RGBA", (900, 320), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    d.text((40, 20), "roma", font=font, fill=INK + (255,))
    return im


def main():
    os.makedirs(OUT, exist_ok=True)
    for name, fn in (("vine", vine), ("vine_back", vine_back), ("roma", roma)):
        path = os.path.join(OUT, name + ".png")
        fn().save(path)
        print("wrote", os.path.normpath(path))


if __name__ == "__main__":
    main()
