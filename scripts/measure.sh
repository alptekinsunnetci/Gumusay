#!/usr/bin/env bash
# Copyright (c) 2026 Alptekin Sünnetci
# SPDX-License-Identifier: AGPL-3.0-only
#
# Prints how long the window does not answer while something is done with a
# project of 50 tracks and 5000 clips.
#
#   bash scripts/measure.sh <disk image of the app>

set -euo pipefail
WORK="$(mktemp -d)"
mkdir "$WORK/mount"
hdiutil attach -nobrowse -readonly -mountpoint "$WORK/mount" "$1" >/dev/null
ditto "$WORK/mount/Gumusay.app" "$WORK/Gumusay.app"
hdiutil detach "$WORK/mount" >/dev/null
python3 - "$WORK/tone.wav" <<'PY'
import math, struct, sys, wave
with wave.open(sys.argv[1], "wb") as out:
    out.setparams((1, 2, 44100, 0, "NONE", ""))
    out.writeframes(b"".join(struct.pack("<h", int(12000 * math.sin(i / 20) * (i % 22050) / 22050)) for i in range(441000)))
PY
rm -rf "$HOME/Library/Application Support/Gumusay/Recovery"
"$WORK/Gumusay.app/Contents/MacOS/Gumusay" "--measure=$WORK/tone.wav" > "$WORK/log" 2>&1 &
pid=$!
for _ in $(seq 150); do kill -0 $pid 2>/dev/null || break; sleep 1; done
grep "^measure" "$WORK/log" || { tail -20 "$WORK/log"; exit 1; }
grep -q "while it plays" "$WORK/log" || { echo "FAIL: it did not end"; kill $pid; exit 1; }
