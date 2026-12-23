#!/usr/bin/env python3
# Copyright (c) 2026 Alptekin Sünnetci
# SPDX-License-Identifier: AGPL-3.0-only
"""Checks what the AI service heard in Pad.wav of make-demo.py, for
scripts/test-ai.sh: in each of its chords, and only there, three keys.

    python3 scripts/check-notes.py <output of gumusay-ai notes>"""
import array
import sys
from pathlib import Path

KEYS, RATE = 88, 22050
data = array.array("f", Path(sys.argv[1]).read_bytes())
frames = len(data) // (2 * KEYS)
sounds = data[:frames * KEYS]


def frame(time):
    """142 frames for each window, whose beginnings are 36164 samples apart."""
    window, rest = divmod(int(time * RATE), 36164)
    return window * 142 + min(rest // 256, 141)


assert abs(frames - frame(16)) < 5, f"{frames} frames for 16 seconds"
for chord in range(8):
    root = (45, 41, 48, 43)[chord % 4]
    expected = [root + step for step in (12, 19, 24)]
    middle = [sum(sounds[f * KEYS + key] for f in range(frame(2 * chord + 0.7), frame(2 * chord + 1.7))) for key in range(KEYS)]
    loudest = sorted(sorted(range(KEYS), key=middle.__getitem__)[-3:])
    heard = [key + 21 for key in loudest]
    print(f"{2 * chord:2} s: {heard}")
    assert heard == expected, f"FAIL: expected {expected}"
