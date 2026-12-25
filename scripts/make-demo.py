#!/usr/bin/env python3
# Copyright (c) 2026 Alptekin Sünnetci
# SPDX-License-Identifier: AGPL-3.0-only
"""Writes a short synthetic song as three WAV files, for pictures and trying
things out:  python3 scripts/make-demo.py <folder> [--mix] [--project]

--mix also writes Song.wav, all three together. --live also writes Live.wav,
three times that song by people who get faster and slower. --voice also writes
Voice.wav, a voice that sings out of tune, and Uneven.wav, the same with loud
and soft phrases. --loose also writes Loose.wav, drums
that are played beside the beat. --noisy also writes Noisy.wav, plucked notes
with hiss and hum. --beatbox also writes Beatbox.wav, "boom ts ka ts" as
somebody would say it. --project also writes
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
if "--voice" in sys.argv:
    # Someone who sings "ah", with vibrato, and misses each note by up to 40
    # hundredths of a semitone.
    SUNG = [57, 60, 64, 62, 60, 57, 59, 60, 62, 64, 65, 64, 62, 60, 59, 57]
    MISSED = [0.3, -0.35, 0.2, 0.4, -0.25, -0.4, 0.35, -0.3]
    phase = [0.0]

    def voice(t):
        at, note = t % 1, int(t)
        key = SUNG[note] + MISSED[note % 8] + 0.25 * min(1, at * 3) * math.sin(2 * math.pi * 5.5 * t)
        hertz = 440 * 2 ** ((key - 69) / 12)
        phase[0] += hertz / RATE
        sound = 0.0
        for harmonic in range(1, int(5000 / hertz)):
            at_hertz = harmonic * hertz
            color = sum(level / (1 + ((at_hertz - middle) / width) ** 2) for middle, width, level in ((700, 110, 1), (1200, 130, 0.6), (2600, 200, 0.25)))
            sound += (color + 0.02) / harmonic ** 0.5 * math.sin(2 * math.pi * harmonic * phase[0])
        return 0.25 * sound * min(1, at * 20, (0.94 - at) * 20 if at < 0.94 else 0)

    save("Voice.wav", voice)
    # The same voice in phrases that are now near to the microphone, now far
    # from it.
    phase[0] = 0.0
    save("Uneven.wav", lambda t: voice(t) * 10 ** ((-3, -12, 0, -9)[int(t / 4) % 4] / 20) * (t % 4 < 3))
if "--noisy" in sys.argv:
    # Half a second of pause before each note; the noise is at about -46 dB.
    def noisy(t):
        at, key = t % 1 - 0.5, (57, 64, 69)[int(t) % 3]
        note = 0.0 if at < 0 else 0.3 * math.exp(-at * 4) * min(1, at * 500, (0.5 - at) * 50) * (tone(key, t) + 0.4 * tone(key + 12, t))
        return note + 0.006 * noise.uniform(-1, 1) + 0.005 * math.sin(2 * math.pi * 50 * t)

    save("Noisy.wav", noisy)
if "--beatbox" in sys.argv:
    # One letter for each sixteenth: boom, ts and ka.
    SAID = "b.t.k.t.b.b.k.t."
    dull = [0.0, 0.0, 0.0]

    def beatbox(t):
        step, at = divmod(t, BEAT / 4)
        letter, breath = SAID[int(step) % 16], noise.uniform(-1, 1)
        dull[0], dull[1], dull[2] = dull[0] + 0.5 * (breath - dull[0]), breath - dull[2], breath
        end = min(1, (BEAT / 4 - at) * 40)
        if letter == "b":
            return 0.7 * end * math.sin(2 * math.pi * (60 * at + 2.5 * (1 - math.exp(-at * 40)))) * math.exp(-at * 18)
        if letter == "k":
            return end * (0.4 * dull[0] * math.exp(-at * 16) + 0.6 * math.sin(2 * math.pi * 200 * at) * math.exp(-at * 25))
        return 0.25 * dull[1] * math.exp(-at * 60) if letter == "t" else 0.0

    save("Beatbox.wav", beatbox)
if "--loose" in sys.argv:
    # Eighth notes that are up to 24 ms too early or too late.
    LATE = [0.012, -0.02, 0.024, 0.0, -0.015, 0.018, -0.022, 0.009, -0.01, 0.02, 0.005, -0.018]
    times = [index * BEAT / 2 + LATE[index % 12] for index in range(2 * BEATS)]

    def loose(t):
        index = min(len(times) - 1, int(t / (BEAT / 2) + 0.5))
        index -= t < times[index]
        if index < 0:
            return 0.0
        at = t - times[index]
        skin = math.sin(2 * math.pi * (190 if index % 4 == 2 else 80) * at) * math.exp(-at * 14)
        return 0.5 * skin + 0.35 * noise.uniform(-1, 1) * math.exp(-at * (22 if index % 4 == 2 else 60))

    save("Loose.wav", loose)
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
