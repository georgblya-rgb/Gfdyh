#!/usr/bin/env python3
"""Генератор тестовых WAV для лесенки T4E (CI запускает перед --import).

Те же звуки, что синтезирует Sfx из кода (тон/выстрел/ветер/музыка),
но заранее файлами: 22050 Гц, моно, 16 бит. Лупы бесшовные
(хвост кроссфейдится в голову, как _loopify в sfx.gd).
"""
import math
import os
import random
import struct
import wave

RATE = 22050
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "gen")


def write_wav(name, samples):
    os.makedirs(OUT, exist_ok=True)
    path = os.path.join(OUT, name)
    frames = b"".join(
        struct.pack("<h", max(-32767, min(32767, int(s * 32767.0))))
        for s in samples
    )
    with wave.open(path, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(RATE)
        w.writeframes(frames)
    print("wrote", path, len(samples), "frames")


def loopify(samples, fade_sec=0.25):
    fade = min(int(RATE * fade_sec), len(samples) // 2)
    for i in range(fade):
        k = i / max(1, fade)
        tail = len(samples) - fade + i
        samples[tail] = samples[tail] * (1.0 - k) + samples[i] * k
    return samples


def clamp(v):
    return max(-1.0, min(1.0, v))


def tone():
    return [math.sin(2 * math.pi * 660.0 * i / RATE) * 0.37 for i in range(RATE)]


def shot():
    rng = random.Random(11)
    n = int(RATE * 0.35)
    out = []
    lp = 0.0
    for i in range(n):
        t = i / RATE
        noise = rng.random() * 2.0 - 1.0
        lp += 11.0 * (noise - lp) / 60.0 * 0.35  # грубое приближение lp+=smooth*(noise-lp)
        env = math.exp(-t * 11.0)
        thump = math.sin(2 * math.pi * 130.0 * t) * math.exp(-t * 11.0 * 0.75)
        out.append(clamp((lp * 0.95 + thump * 0.55) * env))
    return out


def wind_loop():
    rng = random.Random(23)
    dur = 4.0
    n = int(RATE * dur)
    out = []
    lp = 0.0
    for i in range(n):
        t = i / RATE
        noise = rng.random() * 2.0 - 1.0
        lp += 0.05 * (noise - lp)
        lfo = 0.55 + 0.45 * math.sin(2 * math.pi * t / dur * 2.0)
        out.append(clamp(lp * 2.4 * lfo))
    return loopify(out)


def music_loop():
    dur = 8.0
    n = int(RATE * dur)
    roots = [110.0, 87.31, 130.81, 98.0]
    out = []
    for i in range(n):
        t = i / RATE
        seg = int(t / 2.0) % 4
        frac = (t % 2.0) / 2.0
        env = math.pow(math.sin(math.pi * frac), 1.5)
        root = roots[seg]
        v = (
            math.sin(2 * math.pi * root * t)
            + 0.6 * math.sin(2 * math.pi * root * 1.5 * t)
            + 0.35 * math.sin(2 * math.pi * root * 2.0 * t)
        )
        out.append(clamp(v * 0.16 * env))
    return out


def main():
    write_wav("tone.wav", tone())
    write_wav("shot.wav", shot())
    write_wav("wind_loop.wav", wind_loop())
    write_wav("music_loop.wav", music_loop())


if __name__ == "__main__":
    main()
