#!/usr/bin/env python3
# Copyright (c) 2026 Alptekin Sünnetci
# SPDX-License-Identifier: AGPL-3.0-only
"""Compares two WAV files (32-bit float) that should sound the same:

    compare-audio.py <reference> <other> <least signal-to-noise ratio in dB>

Prints how far apart they are in time and how much they differ, and fails if
they are not in step or differ too much."""
import math
import struct
import sys


def left(path):
    # The module wave of Python does not read floating point.
    data = open(path, "rb").read()
    assert data[:4] == b"RIFF" and data[8:12] == b"WAVE", path
    at, channels = 12, 0
    while at + 8 <= len(data):
        name, size = struct.unpack_from("<4sI", data, at)
        if name == b"fmt ":
            channels, bits = struct.unpack_from("<H10xH", data, at + 10)
            assert bits == 32, f"{path}: {bits} bits"
        elif name == b"data":
            samples = struct.unpack_from(f"<{size // 4}f", data, at + 8)
            return samples[::channels]
        at += 8 + size + size % 2
    raise ValueError(f"{path} has no sound")


reference, other = left(sys.argv[1]), left(sys.argv[2])
size = min(len(reference), len(other))
part = range(size // 3, size // 3 + 12000)  # a quarter of a second is enough to find the offset
correlation = {lag: sum(reference[i] * other[i + lag] for i in part) for lag in range(-2400, 2401, 4)}
near = max(correlation, key=correlation.get)
lag = max(range(near - 4, near + 5), key=lambda n: sum(reference[i] * other[i + n] for i in part))
noise = sum((a - b) ** 2 for a, b in zip(reference, other))
ratio = 10 * math.log10(sum(a * a for a in reference) / max(noise, 1e-20))
print(f"length {len(reference)} and {len(other)} samples, offset {lag} samples, signal-to-noise {ratio:.1f} dB")
if abs(lag) > 2 or ratio < float(sys.argv[3]):
    sys.exit("FAIL: the files are not the same")
