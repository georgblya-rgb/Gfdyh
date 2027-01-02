#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Процедурные текстуры этапа 2ф/3 (zadanie стр. 6), оригинальные CC0.

Новые: stars.png (круглые мягкие звёзды вместо крестиков), grass_blades_b/c
(2 дополнительных вида пучков травы), spruce_branch (хвоя-карточка для
ярусных елей), rain_drop (мягкая капля дождя), shingle (кровля домов).

Запуск: PYTHONPATH=/tmp/pylibs python3 tools/gen_stage2_textures.py
"""
import math
import os
import random

from PIL import Image, ImageDraw, ImageFilter

SEED = 4242
ROOT = os.path.normpath(os.path.join(os.path.dirname(__file__), ".."))
OUT = os.path.join(ROOT, "assets", "textures")


def save(img, name):
    path = os.path.join(OUT, name)
    img.save(path)
    print("written", path, img.size)


def make_stars():
    """Круглые мелкие звёзды: гауссовы точки, часть — в полосе Млечного пути."""
    rnd = random.Random(SEED + 1)
    w, h = 2048, 1024
    layer = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    tints = [(255, 255, 255), (210, 225, 255), (255, 240, 210), (190, 210, 255)]
    for _ in range(1150):
        big = rnd.random() < 0.07
        base_a = rnd.randint(150, 255) if big else rnd.randint(60, 190)
        col = rnd.choice(tints)
        if rnd.random() < 0.55:
            # полоса Млечного пути: диагональ с гаусс-разбросом
            t = rnd.random()
            cx = (t * w + rnd.gauss(0, 90)) % w
            cy = (h * 0.18 + t * h * 0.55 + rnd.gauss(0, 46)) % h
        else:
            cx, cy = rnd.uniform(0, w), rnd.uniform(0, h)
        r = rnd.uniform(1.8, 3.2) if big else rnd.uniform(0.7, 1.6)
        for dx in (-w, 0, w):
            for dy in (-h, 0, h):
                d.ellipse([cx - r + dx, cy - r + dy, cx + r + dx, cy + r + dy],
                          fill=col + (base_a,))
                if big:
                    d.ellipse([cx - r * 0.45 + dx, cy - r * 0.45 + dy,
                               cx + r * 0.45 + dx, cy + r * 0.45 + dy],
                              fill=(255, 255, 255, 255))
    layer = layer.filter(ImageFilter.GaussianBlur(0.55))
    save(layer, "stars.png")


def _root_shade(img, strength=0.45):
    """Затемение у корня (низ текстуры): трава темнее у земли."""
    w, h = img.size
    px = img.load()
    for y in range(h):
        f = 1.0 - strength * max(0.0, (y - h * 0.55) / (h * 0.45))
        for x in range(w):
            r, g, b, a = px[x, y]
            if a:
                px[x, y] = (int(r * f), int(g * f), int(b * f), a)
    return img


def make_grass_b():
    """Широкие изогнутые листья (линии) + мелкие белые цветки."""
    rnd = random.Random(SEED + 2)
    w = h = 256
    img = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    greens = [(58, 92, 34), (74, 112, 42), (88, 126, 48), (102, 138, 58), (70, 120, 70)]
    for _ in range(52):
        x0 = rnd.uniform(8, w - 8)
        top = rnd.uniform(h * 0.25, h * 0.64)
        lean = rnd.uniform(-48, 48)
        col = rnd.choice(greens)
        pts = []
        steps = 12
        for i in range(steps + 1):
            t = i / float(steps)
            cx = x0 + lean * (1.0 - (1.0 - t) ** 3) * 0.55
            cy = h - (h - top) * t
            pts.append((cx, cy))
        d.line(pts, fill=col + (255,), width=7, joint="curve")
        # светлая срединная жилка уже и светлее
        lite = tuple(min(255, int(c * 1.35)) for c in col)
        d.line(pts, fill=lite + (200,), width=2, joint="curve")
    for _ in range(5):
        fx, fy = rnd.uniform(30, w - 30), rnd.uniform(h * 0.3, h * 0.6)
        for k in range(5):
            ang = k * math.tau / 5.0
            px_, py_ = fx + 4.5 * math.cos(ang), fy + 4.5 * math.sin(ang)
            d.ellipse([px_ - 3.4, py_ - 3.4, px_ + 3.4, py_ + 3.4], fill=(245, 244, 235, 255))
        d.ellipse([fx - 2.2, fy - 2.2, fx + 2.2, fy + 2.2], fill=(238, 196, 90, 255))
    save(_root_shade(img), "grass_blades_b.png")


def make_grass_c():
    """Короткие густые травинки, часть соломенных сухих."""
    rnd = random.Random(SEED + 3)
    w = h = 256
    img = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    greens = [(52, 86, 32), (66, 104, 40), (80, 120, 48), (96, 104, 52)]
    straw = [(150, 128, 72), (138, 116, 64), (164, 140, 84)]
    for _ in range(90):
        x0 = rnd.uniform(2, w - 2)
        top = rnd.uniform(h * 0.18, h * 0.66)
        lean = rnd.uniform(-22, 22)
        col = rnd.choice(straw) if rnd.random() < 0.22 else rnd.choice(greens)
        wd = rnd.uniform(1.6, 3.2)
        d.line([x0, h, x0 + lean * 0.4, (h + top) * 0.5, x0 + lean, top],
               fill=col + (255,), width=max(2, int(wd * 1.6)))
        d.line([x0 + wd, h, x0 + lean + wd, top + rnd.uniform(2, 9)],
               fill=col + (255,), width=max(1, int(wd)))
    save(_root_shade(img, 0.5), "grass_blades_c.png")


def make_spruce_branch():
    """Еловая «юбка»: плотные ветви с частыми иголками от верха вниз."""
    rnd = random.Random(SEED + 4)
    w = h = 256
    img = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    cx, cy = w * 0.5, 6
    branches = []
    for bi in range(13):
        spread = -1.0 + 2.0 * bi / 12.0
        tipx = cx + spread * w * 0.54
        tipy = h * (0.52 + 0.44 * (1.0 - abs(spread))) + rnd.uniform(-6, 6)
        sag = rnd.uniform(6, 20)
        branches.append((tipx, tipy, sag))
    for (tipx, tipy, sag) in branches:
        # сама ветвь — плотная тёмная линия с провисом
        pts = []
        NSEG = 18
        for i in range(NSEG + 1):
            t = i / float(NSEG)
            bx = cx + (tipx - cx) * t
            by = cy + (tipy - cy) * t + sag * math.sin(t * math.pi * 0.62)
            pts.append((bx, by))
            if i % 3 == 0:
                d.line([pts[max(0, len(pts) - 2)], (bx, by)], fill=(38, 66, 36, 255), width=4)
        ang = math.atan2(tipy - cy, tipx - cx)
        # иголки: пары штрихов каждые ~4 px, длина растёт к концу
        total = math.hypot(tipx - cx, tipy - cy)
        pos = 6.0
        while pos < total:
            t = pos / total
            bx = cx + (tipx - cx) * t
            by = cy + (tipy - cy) * t + sag * math.sin(t * math.pi * 0.62)
            shade = 0.66 + 0.52 * t
            col = (int(34 * shade), int(68 * shade), int(38 * shade))
            nlen = 9.0 + 15.0 * t
            for sgn in (-1, 1):
                na = ang + sgn * rnd.uniform(0.75, 1.1)
                d.line([bx, by, bx + nlen * math.cos(na), by + nlen * math.sin(na)],
                       fill=col + (230,), width=2)
            pos += rnd.uniform(3.0, 5.0)
    d.line([cx, 0, cx, h * 0.46], fill=(96, 70, 44, 255), width=7)
    save(img, "spruce_branch.png")


def make_rain_drop():
    """Мягкая капля: вертикальный градиент, затухание по краям."""
    w, h = 32, 128
    img = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    px = img.load()
    for y in range(h):
        v = y / float(h - 1)
        av = (math.sin(math.pi * min(1.0, v * 1.15)) ** 0.8) * (0.45 + 0.55 * (1.0 - v))
        for x in range(w):
            u = x / float(w - 1)
            au = math.sin(math.pi * u) ** 1.6
            px[x, y] = (255, 255, 255, int(255 * av * au))
    save(img, "rain_drop.png")


def make_shingle():
    """Кровля: ряды гонта, стыки вразбежку, бесшовно по X."""
    rnd = random.Random(SEED + 6)
    w = h = 256
    img = Image.new("RGB", (w, h), (92, 74, 58))
    d = ImageDraw.Draw(img)
    rows = 8
    rh = h // rows
    for r in range(rows):
        y0 = r * rh
        shift = (r % 2) * 32
        for cx in range(-64, w + 64, 64):
            x0 = cx + shift
            tone = rnd.randint(-16, 16)
            base = (104 + tone, 82 + tone, 62 + tone)
            d.rectangle([x0 + 1, y0, x0 + 63, y0 + rh - 1], fill=base)
            for gx in range(x0 + 8, x0 + 64, 11):
                gcol = (base[0] + rnd.randint(-14, 14), base[1] + rnd.randint(-12, 12),
                        base[2] + rnd.randint(-10, 10))
                d.line([gx, y0 + 2, gx + rnd.randint(-2, 2), y0 + rh - 3], fill=gcol, width=2)
            d.rectangle([x0 + 1, y0 + rh - 5, x0 + 63, y0 + rh - 1],
                        fill=(max(0, base[0] - 42), max(0, base[1] - 36), max(0, base[2] - 30)))
            d.line([x0 + 1, y0 + rh - 6, x0 + 63, y0 + rh - 6], fill=(54, 42, 32), width=2)
    save(img, "shingle.png")


def main():
    make_stars()
    make_grass_b()
    make_grass_c()
    make_spruce_branch()
    make_rain_drop()
    make_shingle()


if __name__ == "__main__":
    main()
