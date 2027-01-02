#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Схема эталонного куска сверху по той же аналитической функции высоты,
что и в scripts/terrain_math.gd (держите формулы в синхронности!).
Это НЕ скриншот движка, а карта-памятка: где лагерь, тропинка, олень и
граница детализации. Настоящие скриншоты — режимом --screenshot в игре
(см. README). Требуется: pip install pillow.

Запуск: python3 tools/make_preview.py  ->  docs/preview_scheme.png
"""
import math
import os

from PIL import Image, ImageDraw, ImageFont

ROOT = os.path.normpath(os.path.join(os.path.dirname(__file__), ".."))
OUT = os.path.join(ROOT, "docs", "preview_scheme.png")
FONT_REG = os.path.join(ROOT, "assets", "fonts", "Montserrat-Regular.ttf")
FONT_BOLD = os.path.join(ROOT, "assets", "fonts", "Montserrat-Bold.ttf")
VILLAGE = (0.0, -55.0)
CAMP = (0.0, 30.0)
DEER = (3.5, 15.0)
REF = (-30.0, 0.0, 30.0, 60.0)  # x0, z0, x1, z1


def path_x(z):
    return 3.0 * math.sin(z * 0.02)


def smoothstep(a, b, x):
    t = min(1.0, max(0.0, (x - a) / (b - a)))
    return t * t * (3.0 - 2.0 * t)


def flatten(p, c, inner, outer):
    d = math.hypot(p[0] - c[0], p[1] - c[1])
    return 1.0 - smoothstep(inner, outer, d)


def height_at(x, z):
    h = 1.7 * math.sin(x * 0.021 + 1.7) * math.cos(z * 0.017 - 0.6)
    h += 1.05 * math.sin(x * 0.043 - 0.8) * math.sin(z * 0.038 + 2.1)
    h += 0.4 * math.sin(x * 0.11 + 0.5) * math.cos(z * 0.093 - 1.3)
    h += 0.16 * math.sin(x * 0.31) * math.sin(z * 0.27 + 1.0)
    edge = smoothstep(95.0, 196.0, max(abs(x), abs(z)))
    h += edge * (4.5 + 2.5 * math.sin(x * 0.03 + 2.0) * math.cos(z * 0.026 - 1.0)
                 + 1.5 * math.sin((x + z) * 0.045))
    flat = 0.0
    flat = max(flat, flatten((x, z), VILLAGE, 20.0, 34.0))
    flat = max(flat, flatten((x, z), CAMP, 9.0, 17.0))
    flat = max(flat, flatten((x, z), (-14.0, -84.0), 11.0, 19.0))
    flat = max(flat, flatten((x, z), (15.0, -68.0), 8.0, 15.0))
    if -62.0 < z < 38.0:
        pd = abs(x - path_x(z))
        flat = max(flat, (1.0 - smoothstep(2.5, 7.0, pd)) * 0.8)
    return h * (1.0 - flat)


def lerp(a, b, t):
    return a + (b - a) * t


def mix(c1, c2, t):
    return tuple(int(lerp(c1[i], c2[i], t)) for i in range(3))


def px_color(x, z, h, hl, hr, hu, hd):
    dry = 0.5 + 0.5 * math.sin(x * 0.06 + 1.7) * math.sin(z * 0.05 - 0.4)
    c = mix((74, 94, 44), (128, 118, 70), dry * 0.55)
    rock_t = smoothstep(4.0, 9.0, h)
    if rock_t > 0:
        c = mix(c, (132, 134, 128), rock_t * 0.6)
    # гилшейдинг: свет с северо-запада
    shade = 0.72 + 0.28 * ((hl - hr) * 0.6 + (hu - hd) * 0.6 + 1.0) * 0.5 + h * 0.012
    shade = min(1.18, max(0.55, shade))
    return tuple(max(0, min(255, int(v * shade))) for v in c)


def main():
    # Маленькая сетка 1 м/пиксель, потом плавный апскейл.
    small = 400
    img_small = Image.new("RGB", (small, small))
    px = img_small.load()
    heights = [[0.0] * small for _ in range(small)]
    for iz in range(small):
        z = -200.0 + iz + 0.5
        for ix in range(small):
            x = -200.0 + ix + 0.5
            heights[iz][ix] = height_at(x, z)
    for iz in range(small):
        z = -200.0 + iz + 0.5
        for ix in range(small):
            x = -200.0 + ix + 0.5
            h = heights[iz][ix]
            hl = heights[iz][max(0, ix - 1)]
            hr = heights[iz][min(small - 1, ix + 1)]
            hu = heights[max(0, iz - 1)][ix]
            hd = heights[min(small - 1, iz + 1)][ix]
            px[ix, iz] = px_color(x, z, h, hl, hr, hu, hd)

    map_px = 800
    terrain = img_small.resize((map_px, map_px), Image.BICUBIC)

    canvas = Image.new("RGB", (1240, 920), (18, 26, 22))
    ox, oy = 30, 60  # левый верхний угол карты на полотне
    canvas.paste(terrain, (ox, oy))
    d = ImageDraw.Draw(canvas, "RGBA")
    scale = map_px / 400.0

    def to_px(x, z):
        return (ox + (x + 200.0) * scale, oy + (z + 200.0) * scale)

    def font(size, bold=False):
        path = FONT_BOLD if bold else FONT_REG
        if os.path.exists(path):
            return ImageFont.truetype(path, size)
        return ImageFont.load_default()

    # Граница карты и эталонного куска.
    d.rectangle([ox, oy, ox + map_px, oy + map_px], outline=(230, 240, 220, 160), width=2)
    x0, z0, x1, z1 = REF
    rx0, ry0 = to_px(x0, z0)
    rx1, ry1 = to_px(x1, z1)
    for i in range(0, int(rx1 - rx0), 26):
        d.line([rx0 + i, ry0, min(rx0 + i + 14, rx1), ry0], fill=(139, 212, 80), width=3)
        d.line([rx0 + i, ry1, min(rx0 + i + 14, rx1), ry1], fill=(139, 212, 80), width=3)
    for j in range(0, int(ry1 - ry0), 26):
        d.line([rx0, ry0 + j, rx0, min(ry0 + j + 14, ry1)], fill=(139, 212, 80), width=3)
        d.line([rx1, ry0 + j, rx1, min(ry0 + j + 14, ry1)], fill=(139, 212, 80), width=3)

    # Тропинка лагерь -> деревня.
    pts = [to_px(path_x(z), z) for z in [i * 2.0 - 62.0 for i in range(51)]]
    d.line(pts, fill=(210, 182, 124), width=5)

    # Маркеры.
    def marker(x, z, color, r=9):
        cx, cy = to_px(x, z)
        d.ellipse([cx - r, cy - r, cx + r, cy + r], fill=color, outline=(10, 14, 10), width=2)
        return cx, cy

    cx, cy = marker(CAMP[0], CAMP[1], (224, 164, 75), 10)
    d.text((cx + 14, cy - 26), "Лагерь (0, 30) — спавн", font=font(19, True), fill=(255, 220, 150))
    vx, vy = marker(VILLAGE[0], VILLAGE[1], (139, 212, 80), 10)
    d.text((vx + 14, vy - 8), "Деревня (0, -55) — этап 5", font=font(19, True), fill=(190, 240, 160))
    dx, dy = marker(DEER[0], DEER[1], (255, 255, 255), 7)
    d.text((dx + 12, dy - 22), "Олень-заглушка", font=font(18, True), fill=(255, 255, 255))

    # Масштаб: 50 м.
    sx0, sy0 = to_px(-200.0, 196.0)
    sx1, _ = to_px(-150.0, 196.0)
    sy1 = oy + map_px - 14
    d.line([sx0, sy1, sx1, sy1], fill=(255, 255, 255), width=4)
    d.line([sx0, sy1 - 7, sx0, sy1 + 7], fill=(255, 255, 255), width=3)
    d.line([sx1, sy1 - 7, sx1, sy1 + 7], fill=(255, 255, 255), width=3)
    d.text((sx0, sy1 - 34), "50 м", font=font(18, True), fill=(255, 255, 255))

    # Север: -Z вверх.
    d.line([ox + map_px - 24, oy + 52, ox + map_px - 24, oy + 18], fill=(255, 255, 255), width=3)
    d.polygon([(ox + map_px - 30, oy + 24), (ox + map_px - 18, oy + 24), (ox + map_px - 24, oy + 8)],
              fill=(255, 255, 255))
    d.text((ox + map_px - 32, oy + 56), "С", font=font(20, True), fill=(255, 255, 255))

    # Легенда справа.
    lx = ox + map_px + 34
    d.text((lx, 66), "Охота 3D", font=font(34, True), fill=(233, 241, 230))
    d.text((lx, 108), "Эталонный кусок у лагеря", font=font(20, True), fill=(139, 212, 80))
    lines = [
        "Карта 400x400 м, холмы по краям,",
        "ровные площадки лагеря и деревни,",
        "тропинка между ними.",
        "",
        "Пунктир — зона детализации:",
        "деревья, трава MultiMesh, камни",
        "и кусты вокруг лагеря (60x60 м).",
        "",
        "Игрок стартует в лагере и сразу",
        "видит тропинку и оленя.",
        "",
        "Деревня и полная карта — этапы",
        "3-5 после одобрения эталона.",
    ]
    y = 150
    for line in lines:
        d.text((lx, y), line, font=font(18), fill=(200, 214, 196))
        y += 27

    d.text((30, 18), "Схема по функции высоты TerrainMath (НЕ скриншот движка)",
           font=font(20, True), fill=(233, 241, 230))
    d.text((30, oy + map_px + 8), "Настоящие кадры: запуск с --screenshot=файл.png --cam=spawn|deer|sunset|night",
           font=font(17), fill=(150, 168, 152))

    os.makedirs(os.path.dirname(OUT), exist_ok=True)
    canvas.save(OUT)
    print("written", OUT, canvas.size)


if __name__ == "__main__":
    main()
