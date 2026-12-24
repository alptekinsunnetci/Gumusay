#!/usr/bin/env python3
# Copyright (c) 2026 Alptekin Sünnetci
# SPDX-License-Identifier: AGPL-3.0-only
"""Checks that a part the AI wrote for the song of make-demo.py fits it:

    check-part.py <part.wav> <seconds> <bars that have to fit> [first bar]

The part has the wanted length, sounds, and in enough bars most of what
sounds belongs to the chord of the bar."""
import math
import struct
import sys

CHORDS = [{9, 0, 4}, {5, 9, 0}, {0, 4, 7}, {7, 11, 2}]  # A minor, F, C, G
NAMES = "C C# D Eb E F F# G Ab A Bb B".split()
STEP = 8  # samples that become one: enough for the notes below 800 Hz

data = open(sys.argv[1], "rb").read()
seconds, wanted = float(sys.argv[2]), int(sys.argv[3])
first = int(sys.argv[4]) if len(sys.argv) > 4 else 0
place, form, samples = 12, None, b""
while place + 8 <= len(data):
    name, size = data[place:place + 4], struct.unpack_from("<I", data, place + 4)[0]
    if name == b"fmt ":
        form = struct.unpack_from("<HHIIHH", data, place + 8)
    if name == b"data":
        samples = data[place + 8:place + 8 + size]
    place += 8 + size + size % 2
_, channels, rate, _, _, bits = form
assert (channels, rate, bits) == (2, 48000, 32), form
values = struct.unpack(f"<{len(samples) // 4}f", samples)
length = len(values) / 2 / rate
loud = math.sqrt(sum(v * v for v in values) / len(values))
print(f"{length:.3f} s, {20 * math.log10(loud + 1e-9):.1f} dB, peak {max(map(abs, values)):.2f}")
assert abs(length - seconds) < 0.001, f"{length} s instead of {seconds}"
assert loud > 0.005, "it is silent"
assert all(map(math.isfinite, values))

slow, bar, fits = rate / STEP, 2 * rate // STEP, 0
mono = [sum(values[i:i + 2 * STEP]) for i in range(0, len(values) - 2 * STEP + 1, 2 * STEP)]
for number in range(len(mono) // bar):
    piece = mono[number * bar:(number + 1) * bar]
    strength = [0.0] * 12
    for pitch in range(28, 80):
        turn = 2 * math.cos(2 * math.pi * 440 * 2 ** ((pitch - 69) / 12) / slow)
        a = b = 0.0
        for index, value in enumerate(piece):
            window = 0.5 - 0.5 * math.cos(2 * math.pi * index / bar)
            a, b = value * window + turn * a - b, a
        strength[pitch % 12] += a * a + b * b - turn * a * b
    chord = CHORDS[(first + number) % 4]
    share = sum(strength[n] for n in chord) / sum(strength)
    fits += share > 0.6
    print(f"bar {number + 1}: mostly {NAMES[strength.index(max(strength))]}, {share:.0%} in the chord")
assert fits >= wanted, f"only {fits} bars fit"
print("PASS")
