#!/usr/bin/env python3
"""Genera el sonido «filamento» de la línea de volumen y de brillo: la muesca de un regulador de
lámpara. Un archivo por paso (00 = 0 %, 16 = 100 %) en assets/sounds/filamento: con más nivel, el
roce se aclara y el cuerpo sube un poco de tono.

Uso: python3 tools/generar-sonidos-nivel.py
"""
import math, random, struct, wave
from pathlib import Path

SR = 44100
TAU = 2 * math.pi
STEPS = 16
PEAK = 0.4
OUT = Path(__file__).resolve().parent.parent / "assets" / "sounds" / "filamento"


def env(t, attack, tau, dur):
    a = 0.5 - 0.5 * math.cos(math.pi * min(1, t / attack))
    tail = min(1, max(0, (dur - t) / 0.006))  # cierre sin chasquido
    return a * math.exp(-t / tau) * tail


def semis(n):
    return 2 ** (n / 12)


def filamento(x):
    dur = 0.05
    rnd = random.Random(7)
    f = 430 * semis(-2 + 4 * x)
    k = 1 - math.exp(-TAU * (900 + 5200 * x) / SR)
    lp = slow = 0.0
    out = []
    for i in range(int(SR * dur)):
        t = i / SR
        lp += k * (rnd.uniform(-1, 1) - lp)
        slow += 0.06 * (lp - slow)
        s = 0.9 * (lp - slow) * env(t, 0.0006, 0.0035, dur)  # el roce
        s += 0.8 * math.sin(TAU * f * t) * env(t, 0.0015, 0.009, dur)  # el cuerpo
        out.append(s)
    return out


steps = [filamento(i / STEPS) for i in range(STEPS + 1)]
gain = PEAK / max(abs(v) for s in steps for v in s)
OUT.mkdir(parents=True, exist_ok=True)
for i, samples in enumerate(steps):
    with wave.open(str(OUT / f"{i:02d}.wav"), "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(b"".join(struct.pack("<h", int(v * gain * 32767)) for v in samples))
