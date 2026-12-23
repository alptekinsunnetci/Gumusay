#!/usr/bin/env python3
# Copyright (c) 2026 Alptekin Sünnetci
# SPDX-License-Identifier: AGPL-3.0-only
"""Writes a short synthetic song as three WAV files, for pictures and trying
things out:  python3 scripts/make-demo.py <folder> [--mix]

--mix also writes Song.wav, all three together."""
import math
import random
import struct
import sys
import wave
from pathlib import Path

RATE, BEAT, BEATS = 22050, 0.5, 32
folder = Path(sys.argv[1])
folder.mkdir(parents=True, exist_ok=True)
noise = random.Random(1)


def save(name, sample):
    data = b"".join(struct.pack("<h", int(32767 * max(-1, min(1, sample(i / RATE))))) for i in range(int(RATE * BEAT * BEATS)))
    with wave.open(str(folder / name), "wb") as out:
        out.setparams((1, 2, RATE, 0, "NONE", ""))
        out.writeframes(data)


def tone(note, t):
    return math.sin(2 * math.pi * 440 * 2 ** ((note - 69) / 12) * t)


def drums(t):
    beat, at = divmod(t, BEAT)
    if beat % 2 == 0:
        return 0.9 * math.exp(-at * 14) * math.sin(2 * math.pi * 55 * at + 6 * (1 - math.exp(-at * 30)))
    return 0.5 * math.exp(-at * 22) * noise.uniform(-1, 1)


ROOTS = [45, 41, 48, 43]  # A minor, F, C, G


def root(t):
    return ROOTS[int(t / BEAT / 4) % 4]


save("Drums.wav", drums)
save("Bass.wav", lambda t: 0.6 * math.exp(-(t % (BEAT / 2)) * 5) * tone(root(t) - 12, t))
save("Pad.wav", lambda t: 0.14 * min(1, (t % (BEAT * 4)) * 2) * sum(tone(root(t) + n, t) for n in (12, 19, 24)))
if "--mix" in sys.argv:
    parts = []
    for name in ("Drums.wav", "Bass.wav", "Pad.wav"):
        with wave.open(str(folder / name)) as part:
            parts.append(struct.unpack(f"<{part.getnframes()}h", part.readframes(part.getnframes())))
    save("Song.wav", lambda t: 0.6 * sum(part[round(t * RATE)] for part in parts) / 32768)
