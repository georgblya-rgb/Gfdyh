#!/usr/bin/env python3
"""Ночные текстуры блока 2: звёздное небо (stars.png) и нормали воды
(water_normal.png). Процедурно, бесшовные по горизонтали/вертикали,
CC0 (сгенерировано в проекте). Запуск как у generate_textures.py."""
import math
import random

TAU = math.tau
from pathlib import Path

from PIL import Image, ImageDraw

OUT = Path(__file__).resolve().parent.parent / "assets" / "textures"


def make_stars() -> None:
    rnd = random.Random(42)
    w, h = 1024, 512
    img = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    for _ in range(900):
        x = rnd.uniform(0, w)
        y = rnd.uniform(0, h)
        r = rnd.choice([0.7, 0.7, 1.0, 1.0, 1.4, 2.0])
        a = rnd.randint(110, 255)
        tint = rnd.choice([(255, 255, 255), (210, 225, 255), (255, 240, 210)])
        for ox in (-w, 0, w):  # бесшовно по шву сферы
            d.ellipse([x + ox - r, y - r, x + ox + r, y + r],
                      fill=tint + (a,))
        if r >= 2.0:  # редкие яркие — с крестиком
            for ox in (-w, 0, w):
                d.line([x + ox - 5, y, x + ox + 5, y], fill=tint + (120,))
                d.line([x + ox, y - 5, x + ox, y + 5], fill=tint + (120,))
    img.save(OUT / "stars.png")
    print("stars.png", img.size)


def make_water_normal() -> None:
    """Тайловая карта нормалей из суммы синусов (периоды делят 256)."""
    size = 256
    strength = 1.6

    def height(x: float, y: float) -> float:
        u = x / size * TAU
        v = y / size * TAU
        return (math.sin(3 * u + 2 * v) + math.sin(5 * v - 1.7 + 1.3 * math.sin(u))
                + 0.6 * math.sin(8 * u + 5 * v) + 0.4 * math.sin(13 * v - 3 * u))

    img = Image.new("RGB", (size, size))
    px = img.load()
    for y in range(size):
        for x in range(size):
            dx = height(x + 1, y) - height(x - 1, y)
            dy = height(x, y + 1) - height(x, y - 1)
            nx, ny, nz = -dx * strength, -dy * strength, 1.0
            ln = math.sqrt(nx * nx + ny * ny + nz * nz)
            px[x, y] = (int((nx / ln * 0.5 + 0.5) * 255),
                        int((ny / ln * 0.5 + 0.5) * 255),
                        int((nz / ln * 0.5 + 0.5) * 255))
    img.save(OUT / "water_normal.png")
    print("water_normal.png", img.size)


if __name__ == "__main__":
    OUT.mkdir(parents=True, exist_ok=True)
    make_stars()
    make_water_normal()
