#!/usr/bin/env python3
# Copyright (c) 2026 Alptekin Sünnetci
# SPDX-License-Identifier: AGPL-3.0-only
"""Compares the noisy notes of make-demo.py with what the app made of them:
python3 scripts/check-noise.py <Noisy.wav> <the cleaned file.wav>

The pauses have to be at least 12 dB quieter, and the notes as loud as before."""
import math
import struct
import sys


def read(path):
    data, at = open(path, "rb").read(), 12
    while at + 8 <= len(data):
        name, size = struct.unpack_from("<4sI", data, at)
        if name == b"fmt ":
            channels, rate, bits = struct.unpack_from("<HI6xH", data, at + 10)
        elif name == b"data":
            sound = data[at + 8:at + 8 + size]
        at += 8 + size + size % 2
    width = bits // 8
    frame = width * channels

    def level(second, start, end):
        """In dB, of the left channel."""
        places = range(int((second + start) * rate) * frame, int((second + end) * rate) * frame, frame)
        return 10 * math.log10(sum((int.from_bytes(sound[i:i + width], "little", signed=True) / 2 ** (bits - 1)) ** 2 for i in places) / len(places) + 1e-15)

    return [(level(second, 0.15, 0.4), level(second, 0.52, 0.9)) for second in range(1, 15)]


before, after = read(sys.argv[1]), read(sys.argv[2])
# Panning in the middle may change the level of both alike.
notes = [b[1] - a[1] for b, a in zip(before, after)]
pauses = [b[0] - a[0] for b, a in zip(before, after)]
print("Notes quieter by", " ".join(f"{one:.2f}" for one in notes))
print("Pauses quieter by", " ".join(f"{one:.1f}" for one in pauses))
if max(notes) - min(notes) > 0.3 or abs(notes[0]) > 3.2 or min(pauses) - max(notes) < 12:
    sys.exit("FAIL: the noise is still there, or the notes have changed")
