#!/usr/bin/env python3
# Copyright (c) 2026 Alptekin Sünnetci
# SPDX-License-Identifier: AGPL-3.0-only
"""Checks that the loose drums of make-demo.py are on the beat after they were
corrected:  python3 scripts/check-timing.py <file.wav>

Every eighth note has to begin within 3 ms of its line, and only there."""
import math
import struct
import sys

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
piece = rate // 1000


def sample(index):
    return int.from_bytes(sound[index * frame:index * frame + width], "little", signed=True) / 2 ** (bits - 1)


x = [sample(index) for index in range(len(sound) // frame)]
# How loud the changes from one sample to the next are, for every millisecond.
levels = [math.sqrt(sum((x[i] - x[i - 1]) ** 2 for i in range(max(1, start), start + piece)) / piece) for start in range(0, len(x) - piece, piece)]
hits = []
for index in range(len(levels)):
    before = max(levels[max(0, index - 5):index] or [0])
    if levels[index] > 0.02 and levels[index] > 3 * before and (not hits or index - hits[-1] > 30):
        hits.append(index)
times = [hit * piece / rate for hit in hits]
off = [time - round(time / 0.25) * 0.25 for time in times]
print(len(times), "hits, at most", round(1000 * max(map(abs, off)), 1), "ms beside their line")
print(" ".join(f"{1000 * one:+.0f}" for one in off))
if [round(time / 0.25) for time in times] != list(range(64)) or max(map(abs, off)) > 0.0035:
    sys.exit("FAIL: a hit is missing, too much or beside its line")
