#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Генератор процедурных текстур эталонного куска (оригинальные, CC0).

Текстуры специально сделаны бесшовными (пятна рисуются с wrap-смещениями),
чтобы их можно было повторять на больших поверхностях без видимых стыков.
Замена на фототекстуры Poly Haven / ambientCG — см. ASSETS_TODO.txt.

Требуется: pip install pillow
Запуск:    python3 tools/generate_textures.py
"""
import math
import os
import random

from PIL import Image, ImageDraw, ImageFilter

SEED = 1337
ROOT = os.path.normpath(os.path.join(os.path.dirname(__file__), ".."))
OUT = os.path.join(ROOT, "assets", "textures")


def save(img, name):
    path = os.path.join(OUT, name)
    img.save(path)
    print("written", path, img.size)


def soft_blobs(img, rnd, count, rmin, rmax, color, blur):
    """Рисует мягкие пятна с wrap по краям (бесшовно) и размывает слой."""
    w, h = img.size
    layer = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    for _ in range(count):
        r = rnd.uniform(rmin, rmax)
        cx, cy = rnd.uniform(-r, w + r), rnd.uniform(-r, h + r)
        for dx in (-w, 0, w):
            for dy in (-h, 0, h):
                d.ellipse([cx - r + dx, cy - r * rnd.uniform(0.6, 1.0) + dy,
                           cx + r + dx, cy + r + dy], fill=color)
    if blur > 0:
        layer = layer.filter(ImageFilter.GaussianBlur(blur))
    img.alpha_composite(layer)
    return img


def make_ground():
    rnd = random.Random(SEED)
    img = Image.new("RGBA", (1024, 1024), (76, 92, 46, 255))
    img = soft_blobs(img, rnd, 260, 30, 130, (52, 68, 34, 150), 16)
    img = soft_blobs(img, rnd, 150, 24, 100, (124, 114, 68, 105), 20)
    img = soft_blobs(img, rnd, 230, 18, 80, (98, 118, 55, 120), 12)
    img = soft_blobs(img, rnd, 90, 12, 46, (106, 88, 56, 95), 9)
    img = soft_blobs(img, rnd, 1400, 3, 10, (60, 80, 38, 70), 1.2)
    img = soft_blobs(img, rnd, 900, 2, 7, (132, 124, 80, 55), 1.0)
    # мелкое зерно
    noise = Image.effect_noise((1024, 1024), 30).convert("RGBA")
    noise.putalpha(38)
    img.alpha_composite(noise)
    save(img.convert("RGB"), "ground_diffuse.png")


def make_grass_blades():
    rnd = random.Random(SEED + 1)
    w = h = 256
    img = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    palette = [(62, 94, 38), (78, 112, 44), (96, 130, 54), (50, 80, 32), (84, 104, 40)]
    dry = (146, 130, 78)
    for _ in range(120):
        bx = rnd.uniform(-6, w + 6)
        bh = rnd.uniform(120, 245)
        lean = rnd.uniform(-46, 46)
        bw = rnd.uniform(4.5, 9.0)
        col = dry if rnd.random() < 0.12 else palette[rnd.randrange(len(palette))]
        left, right = [], []
        steps = 7
        for i in range(steps + 1):
            t = i / steps
            px = bx + lean * t * t
            py = h - bh * t
            half = max(0.5, bw * (1.0 - t) * 0.5)
            left.append((px - half, py))
            right.append((px + half, py))
        d.polygon(left + right[::-1], fill=col + (255,))
    save(img, "grass_blades.png")


def make_bark():
    rnd = random.Random(SEED + 2)
    w = h = 512
    img = Image.new("RGBA", (w, h), (98, 76, 54, 255))
    d = ImageDraw.Draw(img)
    dark, light = (60, 44, 30, 170), (126, 104, 76, 140)
    for _ in range(280):
        x0 = rnd.uniform(-8, w + 8)
        wd = rnd.uniform(2, 7)
        phase = rnd.uniform(0, 6.28)
        amp = rnd.uniform(1.5, 4.5)
        col = dark if rnd.random() < 0.55 else light
        for ox in (-w, 0, w):
            pts = [(x0 + ox + math.sin(y * 0.02 + phase) * amp, y)
                   for y in range(0, h + 1, 16)]
            d.line(pts, fill=col, width=max(1, int(wd)))
    for _ in range(7):  # сучки
        cx, cy = rnd.uniform(0, w), rnd.uniform(0, h)
        for r in (3, 6, 10, 15):
            d.ellipse([cx - r, cy - r * 1.4, cx + r, cy + r * 1.4],
                      outline=(66, 48, 32, 200), width=2)
    img = img.filter(ImageFilter.GaussianBlur(0.6))
    save(img.convert("RGB"), "bark.png")


def make_wood():
    rnd = random.Random(SEED + 3)
    w, h = 512, 256
    img = Image.new("RGBA", (w, h), (112, 80, 48, 255))
    d = ImageDraw.Draw(img)
    cols = [(86, 58, 34, 150), (134, 100, 64, 140), (98, 68, 40, 160)]
    for _ in range(210):
        y0 = rnd.uniform(-4, h + 4)
        phase = rnd.uniform(0, 6.28)
        amp = rnd.uniform(1.0, 3.5)
        col = cols[rnd.randrange(len(cols))]
        pts = [(x, y0 + math.sin(x * 0.03 + phase) * amp) for x in range(0, w + 1, 16)]
        d.line(pts, fill=col, width=max(1, int(rnd.uniform(1, 4))))
    save(img.convert("RGB"), "wood.png")


def make_foliage():
    rnd = random.Random(SEED + 4)
    img = Image.new("RGBA", (256, 256), (46, 66, 36, 255))
    img = soft_blobs(img, rnd, 320, 8, 30, (34, 54, 28, 150), 5)
    img = soft_blobs(img, rnd, 260, 5, 18, (66, 92, 44, 130), 4)
    img = soft_blobs(img, rnd, 1200, 1.5, 5, (82, 110, 56, 90), 0.8)
    save(img.convert("RGB"), "foliage.png")


def make_muzzle_flash():
    rnd = random.Random(SEED + 5)
    s = 256
    c = s / 2.0
    img = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    # лучи
    for ang_deg, length in [(0, 124), (90, 118), (180, 110), (270, 116),
                            (45, 78), (135, 84), (225, 74), (315, 80)]:
        a = math.radians(ang_deg)
        ca, sa = math.cos(a), math.sin(a)
        px, py = -sa, ca
        wd = 13 if length > 100 else 9
        tip = (c + ca * length, c + sa * length)
        d.polygon([(c + px * wd, c + py * wd), tip, (c - px * wd, c - py * wd)],
                  fill=(255, 178, 72, 210))
    # ядро
    for r, col in [(48, (255, 156, 58, 235)), (33, (255, 208, 108, 245)),
                   (20, (255, 240, 190, 255)), (10, (255, 255, 240, 255))]:
        d.ellipse([c - r, c - r, c + r, c + r], fill=col)
    img = img.filter(ImageFilter.GaussianBlur(1.1))
    save(img, "muzzle_flash.png")


def main():
    os.makedirs(OUT, exist_ok=True)
    make_ground()
    make_grass_blades()
    make_bark()
    make_wood()
    make_foliage()
    make_muzzle_flash()
    print("OK")


if __name__ == "__main__":
    main()
