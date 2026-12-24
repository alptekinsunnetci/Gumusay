#!/usr/bin/env python3
# Copyright (c) 2026 Alptekin Sünnetci
# SPDX-License-Identifier: AGPL-3.0-only
"""Writes a short synthetic song as three WAV files, for pictures and trying
things out:  python3 scripts/make-demo.py <folder> [--mix] [--project]

--mix also writes Song.wav, all three together. --live also writes Live.wav,
three times that song by people who get faster and slower. --project also writes
Demo.gumusay, a project with the three files in several clips."""
import json
import math
import random
import shutil
import struct
import sys
import uuid
import wave
from pathlib import Path

RATE, BEAT, BEATS = 22050, 0.5, 32
folder = Path(sys.argv[1])
folder.mkdir(parents=True, exist_ok=True)
noise = random.Random(1)


def save(name, sample):
    data = b"".join(struct.pack("<h", int(32767 * max(-1, min(1, sample(i / RATE))))) for i in range(int(RATE * BEAT * BEATS)))
    with wave.open(str(folder / name), "wb") as out:
        out.setparams((1, 2, RATE, 0, "NONE", ""))
        out.writeframes(data)


def tone(note, t):
    return math.sin(2 * math.pi * 440 * 2 ** ((note - 69) / 12) * t)


def drums(t):
    beat, at = divmod(t, BEAT)
    if beat % 2 == 0:
        return 0.9 * math.exp(-at * 14) * math.sin(2 * math.pi * 55 * at + 6 * (1 - math.exp(-at * 30)))
    return 0.5 * math.exp(-at * 22) * noise.uniform(-1, 1)


ROOTS = [45, 41, 48, 43]  # A minor, F, C, G


def root(t):
    return ROOTS[int(t / BEAT / 4) % 4]


save("Drums.wav", drums)
save("Bass.wav", lambda t: 0.6 * math.exp(-(t % (BEAT / 2)) * 5) * tone(root(t) - 12, t))
save("Pad.wav", lambda t: 0.14 * min(1, (t % (BEAT * 4)) * 2) * sum(tone(root(t) + n, t) for n in (12, 19, 24)))
if "--mix" in sys.argv:
    parts = []
    for name in ("Drums.wav", "Bass.wav", "Pad.wav"):
        with wave.open(str(folder / name)) as part:
            parts.append(struct.unpack(f"<{part.getnframes()}h", part.readframes(part.getnframes())))
    save("Song.wav", lambda t: 0.6 * sum(part[round(t * RATE)] for part in parts) / 32768)
if "--live" in sys.argv:
    with wave.open(str(folder / "Song.wav")) as part:
        song = struct.unpack(f"<{part.getnframes()}h", part.readframes(part.getnframes())) * 3
    place, live = 0.0, bytearray()
    while place < len(song) - 1:
        live += struct.pack("<h", song[int(place)])
        place += 1 + 0.12 * math.sin(2 * math.pi * place / len(song))
    with wave.open(str(folder / "Live.wav"), "wb") as out:
        out.setparams((1, 2, RATE, 0, "NONE", ""))
        out.writeframes(live)
if "--project" in sys.argv:
    def new_id():
        return str(uuid.UUID(int=noise.getrandbits(128), version=4)).upper()

    # (start, offset, length, muted) of the clips
    clips = {
        "Drums": [(0, 0, 4, False), (4, 0, 4, False), (10, 8, 6, False)],
        "Bass": [(2, 2, 6, False), (8, 8, 2, True), (10, 10, 6, False)],
        "Pad": [(0, 0, 16, False)],
    }
    package = folder / "Demo.gumusay"
    (package / "Audio").mkdir(parents=True, exist_ok=True)
    project = {"files": [], "tracks": []}
    for name, parts in clips.items():
        file = {"id": new_id(), "path": name + ".wav", "length": BEAT * BEATS}
        shutil.copy(folder / file["path"], package / "Audio")
        project["files"].append(file)
        project["tracks"].append({
            "id": new_id(), "name": name, "volume": -3, "pan": 0, "mute": False, "solo": False, "effects": [],
            "clips": [{"id": new_id(), "file": file["id"], "start": start, "offset": offset, "length": length, "mute": mute}
                      for start, offset, length, mute in parts]})
    (package / "project.json").write_text(json.dumps({"format": 1, "project": project}, indent=2))
