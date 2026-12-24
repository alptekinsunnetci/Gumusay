#!/usr/bin/env python3
# Copyright (c) 2026 Alptekin Sünnetci
# SPDX-License-Identifier: AGPL-3.0-only
"""Checks that the voice of make-demo.py is in tune after it was corrected:
python3 scripts/check-tune.py <file.wav> [<steps of the scale>]

The middle of every note has to be closer than a tenth of a semitone to the
note that was meant; it was sung 0.2 to 0.4 beside it. With a second voice that
is so many steps of C major higher it may be 0.15, because that wanders."""
import math
import statistics
import struct
import sys

SUNG = [57, 60, 64, 62, 60, 57, 59, 60, 62, 64, 65, 64, 62, 60, 59, 57]

if len(sys.argv) > 2:
    SCALE = [note for note in range(24, 108) if note % 12 in (0, 2, 4, 5, 7, 9, 11)]
    SUNG = [SCALE[SCALE.index(note) + int(sys.argv[2])] for note in SUNG]


def period(x, near):
    """After how many samples x is most like itself, with a fraction."""
    count = len(x) - 2 * int(near) - 4
    lags = range(int(near * 0.9), int(near * 1.1) + 2)
    unlike = [sum((x[i] - x[i + lag]) ** 2 for i in range(0, count, 2)) for lag in lags]
    best = min(range(1, len(unlike) - 1), key=lambda i: unlike[i])
    a, b, c = unlike[best - 1:best + 2]
    return lags[best] + 0.5 * (a - c) / (a - 2 * b + c)


data = open(sys.argv[1], "rb").read()
at = 12
while at + 8 <= len(data):
    name, size = struct.unpack_from("<4sI", data, at)
    if name == b"fmt ":
        channels, rate, bits = struct.unpack_from("<HI6xH", data, at + 10)
    elif name == b"data":
        sound = data[at + 8:at + 8 + size]
    at += 8 + size + size % 2
width = bits // 8
frame = width * channels


def sample(index):
    return int.from_bytes(sound[index * frame:index * frame + width], "little", signed=True) / 2 ** (bits - 1)


worst = 0.0
for note, key in enumerate(SUNG):
    hertz = 440 * 2 ** ((key - 69) / 12)
    keys = []
    # Two whole waves of the vibrato.
    for part in range(12):
        start = round((note + 0.35 + part / 12 * 2 / 5.5) * rate)
        x = [sample(start + i) for i in range(round(0.03 * rate))]
        keys.append(69 + 12 * math.log2(rate / period(x, rate / hertz) / 440))
    off = statistics.mean(keys) - key
    worst = max(worst, abs(off))
    print(f"{key}: {off:+.3f}")
print("Furthest from its note:", round(worst, 3), "semitones")
if worst > (0.15 if len(sys.argv) > 2 else 0.1):
    sys.exit("FAIL: a note is out of tune")
