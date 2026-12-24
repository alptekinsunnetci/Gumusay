#!/usr/bin/env python3
# Copyright (c) 2026 Alptekin Sünnetci
# SPDX-License-Identifier: AGPL-3.0-only
"""Checks that two songs (24-bit WAV) are the same, except for differences that
are so many dB quieter:

    python3 scripts/check-same.py <song> <other> <dB> [--reversed] [--part=<start>,<end>]

With --reversed the other one is played backwards. With --part it is only that
part of the song, in seconds, and exactly so long."""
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
            channels, bits = struct.unpack_from("<H10xH", data, at + 10)
            assert (channels, bits) == (2, 24), f"{path}: {channels} channels, {bits} bits"
        elif name == b"data":
            sound = data[at + 8:at + 8 + size]
        at += 8 + size + size % 2
    # The three bytes of a sample are the upper ones of a 32-bit number.
    wide = bytearray(len(sound) // 3 * 4)
    for byte in range(3):
        wide[byte + 1::4] = sound[byte::3]
    return [value / 2**31 for value in array.array("i", bytes(wide))]


one, other = read(sys.argv[1]), read(sys.argv[2])
if "--reversed" in sys.argv:
    # Both end with the same silence, or none.
    count = min(len(one), len(other))
    one, other = one[:count], [other[index + side] for index in range(count - 2, -1, -2) for side in (0, 1)]
for option in sys.argv:
    if option.startswith("--part="):
        with open(sys.argv[1], "rb") as file:
            header = file.read(4096)
        rate = struct.unpack_from("<I", header, header.index(b"fmt ") + 12)[0]
        start, end = (2 * round(float(second) * rate) for second in option[len("--part="):].split(","))
        assert len(other) == end - start, f"FAIL: {len(other) // 2} samples instead of {(end - start) // 2}"
        one = one[start:end]
print("lengths", len(one) // 2, len(other) // 2)
for side in (0, 1):
    signal = sum(value * value for value in one[side::2])
    noise = sum((a - b) ** 2 for a, b in zip(one[side::2], other[side::2]))
    ratio = 10 * math.log10(max(signal, 1e-20) / max(noise, 1e-20))
    print(("left", "right")[side], f"differs {ratio:.0f} dB below the song")
    assert signal > 1, "FAIL: there is no sound"
    assert ratio > float(sys.argv[3]), "FAIL: it is not the same song"
