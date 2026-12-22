#!/usr/bin/env python3
"""Genera assets/sounds/dictado/start.wav: el doble tic que suena cuando el dictado empieza a escuchar.

Dos toques cortos y afinados, el segundo una quinta más arriba: suben, como una pregunta. Sin dependencias:
    python3 tools/generar-sonido-dictado.py
"""
import math
import random
import struct
import wave
from pathlib import Path

RATE = 48_000
LENGTH = 0.19
# Segundo en que empieza, frecuencia, cuánto tarda en apagarse y fuerza.
TICKS = [(0.004, 2_100, 0.0095, 0.62), (0.062, 3_150, 0.0135, 0.78)]
# Armónicos: (múltiplo, fuerza, qué tan rápido se apaga). El de abajo le da cuerpo; el de arriba, el toque.
PARTIALS = [(1, 1, 1), (0.5, 0.28, 0.8), (2.74, 0.16, 0.35)]


def tick(time, frequency, decay, noise):
    if time < 0:
        return 0
    attack = min(1, time / 0.0008)
    tone = sum(strength * math.sin(2 * math.pi * frequency * multiple * time) * math.exp(-time / (decay * length))
               for multiple, strength, length in PARTIALS)
    return attack * (tone + 0.12 * noise * math.exp(-time / 0.0012))


random.seed(7)
samples = []
for index in range(int(RATE * LENGTH)):
    now = index / RATE
    noise = random.uniform(-1, 1)
    samples.append(sum(level * tick(now - start, frequency, decay, noise) for start, frequency, decay, level in TICKS))
peak = max(abs(sample) for sample in samples)

path = Path(__file__).resolve().parent.parent / "assets/sounds/dictado/start.wav"
path.parent.mkdir(parents=True, exist_ok=True)
with wave.open(str(path), "wb") as file:
    file.setnchannels(1)
    file.setsampwidth(2)
    file.setframerate(RATE)
    file.writeframes(b"".join(struct.pack("<h", round(sample / peak * 0.8 * 32_767)) for sample in samples))
print(path)
