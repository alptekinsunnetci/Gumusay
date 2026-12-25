#!/usr/bin/env python3
# Copyright (c) 2026 Alptekin Sünnetci
# SPDX-License-Identifier: AGPL-3.0-only
"""Whether the beatbox of make-demo.py became the drums that were said:
python3 scripts/check-beatbox.py <project.json>"""
import json
import sys

project = json.load(open(sys.argv[1], encoding="utf-8"))["project"]
spoken, drums = project["tracks"][:2]
notes = sorted((round(note["start"] * 4, 3), note["pitch"]) for clip in drums["clips"] for note in clip["notes"])
wanted = [(16 * bar + step, {"b": 36, "k": 38, "t": 42}[letter]) for bar in range(8) for step, letter in enumerate("b.t.k.t.b.b.k.t.") if letter != "."]
right = len(set(notes) & set(wanted))
print(f"{len(notes)} notes, {right} of {len(wanted)} are as they were said")
if right < 0.95 * len(wanted) or len(notes) > 1.05 * len(wanted):
    sys.exit(f"FAIL: {notes[:16]}")
if not spoken["clips"][0].get("mute"):
    sys.exit("FAIL: the recording is not muted")
