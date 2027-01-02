#!/usr/bin/env python3
"""Этап 3 (2.2): процедурные PBR-наборы CC0 из существующих albedo.

Внешние CC0-хосты (Poly Haven/ambientCG) из песочницы недоступны —
честно генерируем свои: normal из высоты (Sobel по яркости albedo),
roughness — шум вокруг базы + вариация от яркости. Tileable wrap.
Запуск: PYTHONPATH=/tmp/pylibs python3 tools/generate_pbr.py
"""
import math, random
from pathlib import Path
from PIL import Image, ImageFilter

OUT = Path(__file__).resolve().parent.parent / "assets" / "textures"

def height_from_albedo(img: Image.Image) -> Image.Image:
    g = img.convert("L").filter(ImageFilter.GaussianBlur(1.2))
    w, h = g.size
    px = g.load()
    nrm = Image.new("RGB", (w, h))
    np_ = nrm.load()
    strength = 2.2
    for y in range(h):
        for x in range(w):
            xm, xp = (x - 1) % w, (x + 1) % w
            ym, yp = (y - 1) % h, (y + 1) % h
            dx = (px[xm, ym] + 2 * px[xm, y] + px[xm, yp] - px[xp, ym] - 2 * px[xp, y] - px[xp, yp]) / 255.0
            dy = (px[xm, ym] + 2 * px[x, ym] + px[xp, ym] - px[xm, yp] - 2 * px[x, yp] - px[xp, yp]) / 255.0
            nx, ny, nz = -dx * strength, -dy * strength, 1.0
            ln = math.sqrt(nx * nx + ny * ny + nz * nz)
            np_[x, y] = (int((nx / ln * 0.5 + 0.5) * 255), int((ny / ln * 0.5 + 0.5) * 255), int((nz / ln * 0.5 + 0.5) * 255))
    return nrm

def roughness(img: Image.Image, base: float, spread: float, seed: int) -> Image.Image:
    g = img.convert("L").filter(ImageFilter.GaussianBlur(2.0))
    w, h = g.size
    rnd = random.Random(seed)
    # tileable-ish шум: блочные пятна с wrap усреднением не делаем —
    # блюр + низкая амплитуда прячут швы при triplanar.
    noise = Image.new("L", (w // 16, h // 16))
    noise.putdata([rnd.randint(0, 255) for _ in range((w // 16) * (h // 16))])
    noise = noise.resize((w, h), Image.BICUBIC).filter(ImageFilter.GaussianBlur(6))
    out = Image.new("L", (w, h))
    gp, np_ = g.load(), noise.load()
    op = out.load()
    for y in range(h):
        for x in range(w):
            v = base + (np_[x, y] / 255.0 - 0.5) * spread - (gp[x, y] / 255.0 - 0.5) * spread * 0.35
            op[x, y] = max(0, min(255, int(v * 255)))
    return out

def make(name: str, src: str, base_rough: float, spread: float, seed: int):
    img = Image.open(OUT / src)
    height_from_albedo(img).save(OUT / f"{name}_normal.png", optimize=True)
    roughness(img, base_rough, spread, seed).save(OUT / f"{name}_rough.png", optimize=True)
    print(name, img.size)

make("ground", "ground_diffuse.png", 0.95, 0.10, 11)
make("bark", "bark.png", 0.92, 0.14, 22)
make("wood", "wood.png", 0.78, 0.18, 33)

# Камень: albedo свой процедурный (серое шумное поле, tileable через блур-бокс).
def rock_albedo(size=512, seed=44):
    rnd = random.Random(seed)
    small = Image.new("L", (size // 32, size // 32))
    small.putdata([rnd.randint(120, 210) for _ in range((size // 32) ** 2)])
    base = small.resize((size, size), Image.BICUBIC)
    fine = Image.new("L", (size // 4, size // 4))
    fine.putdata([rnd.randint(90, 240) for _ in range((size // 4) ** 2)])
    fine = fine.resize((size, size), Image.BICUBIC).filter(ImageFilter.GaussianBlur(1.5))
    ap, bp = base.load(), fine.load()
    out = Image.new("RGB", (size, size))
    op = out.load()
    for y in range(size):
        for x in range(size):
            v = int(ap[x, y] * 0.65 + bp[x, y] * 0.35)
            op[x, y] = (v, min(255, int(v * 1.03)), min(255, int(v * 1.09)))
    return out

rock_albedo().save(OUT / "rock_diffuse.png", optimize=True)
make("rock", "rock_diffuse.png", 0.90, 0.16, 44)
print("done")
