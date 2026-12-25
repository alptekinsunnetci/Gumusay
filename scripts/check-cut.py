#!/usr/bin/env python3
# Copyright (c) 2026 Alptekin Sünnetci
# SPDX-License-Identifier: AGPL-3.0-only
"""Checks that a song (24-bit WAV) is another one from which a part was taken
out: the same before the cut and after it, and so much shorter:

    python3 scripts/check-cut.py <song> <cut song> <time of the cut> <least> <most>

All in seconds."""
import array
import math
import struct
import sys
from pathlib import Path


def read(path):
    data, at = Path(path).read_bytes(), 12
    while at + 8 <= len(data):
        name, size = struct.unpack_from("<4sI", data, at)
        if name == b"fmt ":
            channels, rate, bits = struct.unpack_from("<HI6xH", data, at + 10)
            assert (channels, bits) == (2, 24), f"{path}: {channels} channels, {bits} bits"
        elif name == b"data":
            sound = data[at + 8:at + 8 + size]
        at += 8 + size + size % 2
    # The three bytes of a sample are the upper ones of a 32-bit number.
    wide = bytearray(len(sound) // 3 * 4)
    for byte in range(3):
        wide[byte + 1::4] = sound[byte::3]
    return [value / 2**31 for value in array.array("i", bytes(wide))[::2]], rate


(song, rate), (other, same) = read(sys.argv[1]), read(sys.argv[2])
cut, least, most = map(float, sys.argv[3:])
assert rate == same, "FAIL: another rate"
gone = (len(song) - len(other)) / rate
print(f"{gone:.3f} s shorter")
assert least <= gone <= most, f"FAIL: not between {least} and {most} s"
place = round(cut * rate)
for name, a, b in (("before", song[:place], other[:place]), ("after", song[place + len(song) - len(other):], other[place:])):
    signal, noise = sum(value * value for value in a), sum((x - y) ** 2 for x, y in zip(a, b))
    ratio = 10 * math.log10(max(signal, 1e-20) / max(noise, 1e-20))
    print(f"{name} the cut it differs {ratio:.0f} dB below the song")
    assert signal > 1, "FAIL: there is no sound"
    # Close to the cut one sound turns into the other.
    assert ratio > 25, "FAIL: it is not the same song"
