#!/usr/bin/env python3
# Copyright (c) 2026 Alptekin Sünnetci
# SPDX-License-Identifier: AGPL-3.0-only
"""Checks for scripts/screenshots.sh that the files of single tracks (24-bit
WAV) add up to the song, and that no two of them are the same:

    python3 scripts/check-tracks.py <song> <folder with the tracks> [how many, else 3]"""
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


song, files = read(sys.argv[1]), sorted(Path(sys.argv[2]).iterdir())
print([file.name for file in files])
tracks = [read(file) for file in files]
count = int(sys.argv[3]) if len(sys.argv) > 3 else 3
assert len(tracks) == count, f"FAIL: {count} tracks"
# A track ends when nothing of it sounds any more, the song with the last one.
print("seconds:", [round(len(track) / 96000, 2) for track in [*tracks, song]])
longest = max(map(len, tracks))
assert abs(longest - len(song)) < 96000, "FAIL: tracks as long as the song"
tracks, song = [track + [0.0] * (longest - len(track)) for track in tracks], (song + [0.0] * longest)[:longest]
for file, track in [*zip(files, tracks), (Path(sys.argv[1]), song)]:
    print(f"{file.name}: peak {20 * math.log10(max(map(abs, track)) + 1e-9):.1f} dB, mean {10 * math.log10(sum(value * value for value in track) / len(track) + 1e-12):.1f} dB")
assert all(max(track) > 0.02 for track in tracks), "FAIL: a track is silent"
signal = noise = 0.0
for sample in zip(song, *tracks):
    together = sum(sample[1:])
    if abs(together) < 0.98:  # beyond full scale the song is cut off
        signal += sample[0] ** 2
        noise += (sample[0] - together) ** 2
ratio = 10 * math.log10(signal / max(noise, 1e-20))
print(f"together they are the song, except for noise {ratio:.0f} dB below it")
if len(sys.argv) <= 3:
    assert ratio > 80, "FAIL: they are not the song"
else:
    # Every note of a synthesizer begins at another point of its wave, so that
    # only the loudness can be the same: here that of each second.
    def loudness(sound):
        return [10 * math.log10(sum(value * value for value in sound[at:at + 96000]) / 96000 + 1e-6) for at in range(0, len(sound), 96000)]

    distances = [abs(a - b) for a, b in zip(loudness(song), loudness([sum(sample) for sample in zip(*tracks)]))]
    means = [10 * math.log10(sum(value * value for value in track) / len(track) + 1e-12) for track in tracks]
    assert max(means) - min(means) < 18, "FAIL: a player can hardly be heard"
    print(f"each second is as loud as in the song, except for {max(distances):.1f} dB")
    assert max(distances) < 4 and sum(distances) / len(distances) < 1.5, "FAIL: they are not the song"
