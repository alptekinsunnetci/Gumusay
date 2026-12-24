#!/usr/bin/env python3
# Copyright (c) 2026 Alptekin Sünnetci
# SPDX-License-Identifier: AGPL-3.0-only
"""Checks that a song (WAV) has come nearer to the tone of another one:

    python3 scripts/check-tone.py <song before> <song after> <the other song>

What counts is how much louder the highs are than the lows."""
import math
import struct
import sys


def tone(path):
    data, at = open(path, "rb").read(), 12
    while at + 8 <= len(data):
        name, size = struct.unpack_from("<4sI", data, at)
        if name == b"fmt ":
            channels, rate, bits = struct.unpack_from("<HI6xH", data, at + 10)
        elif name == b"data":
            sound = data[at + 8:at + 8 + size]
        at += 8 + size + size % 2
    width = bits // 8
    low = lows = highs = 0.0
    share = 1 - math.exp(-2 * math.pi * 500 / rate)
    for place in range(0, len(sound) - width + 1, width * channels):
        sample = int.from_bytes(sound[place:place + width], "little", signed=True) / 2 ** (bits - 1)
        low += share * (sample - low)
        lows += low * low
        highs += (sample - low) ** 2
    return 10 * math.log10(highs / lows)


before, after, other = (tone(path) for path in sys.argv[1:4])
print(f"highs beside lows: {before:.1f} dB before, {after:.1f} dB after, {other:.1f} dB in the other song")
if abs(after - other) > 0.8 * abs(before - other):
    sys.exit("FAIL: the tone has not come nearer")
