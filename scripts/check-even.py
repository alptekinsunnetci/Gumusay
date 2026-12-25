#!/usr/bin/env python3
# Copyright (c) 2026 Alptekin Sünnetci
# SPDX-License-Identifier: AGPL-3.0-only
"""Compares the uneven phrases of make-demo.py with what the app made of them:
python3 scripts/check-even.py <Uneven.wav> <the exported file.wav>

They have to come at least three times as near to each other."""
import math
import struct
import sys


def phrases(path):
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

    def level(start, end):
        """In dB, of the left channel."""
        places = range(int(start * rate) * frame, int(end * rate) * frame, frame * 4)
        return 10 * math.log10(sum((int.from_bytes(sound[i:i + width], "little", signed=True) / 2 ** (bits - 1)) ** 2 for i in places) / len(places) + 1e-15)

    return [level(start + 0.2, start + 2.8) for start in (0, 4, 8, 12)]


before, after = phrases(sys.argv[1]), phrases(sys.argv[2])
for name, levels in (("before", before), ("after", after)):
    print(name, " ".join(f"{level:.1f}" for level in levels), "dB")
if max(after) - min(after) > (max(before) - min(before)) / 3:
    sys.exit("FAIL: the phrases are as uneven as before")
