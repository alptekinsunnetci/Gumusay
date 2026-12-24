#!/usr/bin/env python3
# Copyright (c) 2026 Alptekin Sünnetci
# SPDX-License-Identifier: AGPL-3.0-only
"""Checks a WAV file that the app exported of Pad.wav of make-demo.py, played
faster and higher, for scripts/screenshots.sh: its length, and in the middle of
each of its chords the three tones that belong there.

    python3 scripts/check-stretch.py <WAV file> <speed> <semitones>"""
import math
import struct
import sys

data = open(sys.argv[1], "rb").read()
speed, semitones = float(sys.argv[2]), float(sys.argv[3])
at = 12
while at + 8 <= len(data):
    name, size = struct.unpack_from("<4sI", data, at)
    if name == b"fmt ":
        channels, rate, bits = struct.unpack_from("<HI6xH", data, at + 10)
        assert bits == 24, f"{bits} bits"
    elif name == b"data":
        sound = data[at + 8:at + 8 + size]
    at += 8 + size + size % 2
frame = 3 * channels
frames = len(sound) // frame
print(f"{frames / rate:.3f} seconds at {rate} Hz")
assert abs(frames / rate - 16 / speed) < 0.05, f"FAIL: expected {16 / speed} seconds"


def sample(index):
    return int.from_bytes(sound[index * frame:index * frame + 3], "little", signed=True) / 2**23


def level(samples, hertz):
    """How much of a tone there is (Goertzel)."""
    turn = 2 * math.cos(2 * math.pi * hertz / rate)
    a = b = 0.0
    for value in samples:
        a, b = value + turn * a - b, a
    return math.sqrt(max(0, a * a + b * b - turn * a * b)) / len(samples) * 2


for chord in range(8):
    first = int((2 * chord + 0.8) / speed * rate)
    samples = [sample(index) for index in range(first, first + int(0.6 / speed * rate))]
    levels = {note: level(samples, 440 * 2 ** ((note + semitones - 69) / 12)) for note in range(50, 76)}
    root = (45, 41, 48, 43)[chord % 4]
    heard = sorted(sorted(levels, key=levels.get)[-3:])
    print(f"{2 * chord / speed:5.2f} s: {heard}, " + " ".join(f"{levels[note]:.3f}" for note in heard))
    assert heard == [root + step for step in (12, 19, 24)], "FAIL: these are other notes"
    assert min(levels[note] for note in heard) > 0.03, "FAIL: too quiet"
