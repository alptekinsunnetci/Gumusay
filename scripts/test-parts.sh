#!/usr/bin/env bash
# Copyright (c) 2026 Alptekin Sünnetci
# SPDX-License-Identifier: AGPL-3.0-only
#
# Lets the AI service write a part for a small song, and a song from nothing
# but words, as the app does. The first time it downloads the model (6.7 GB) into the given folder.
#
#   bash scripts/test-parts.sh <GumusayAI.app> <models folder>

set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
AI="$1/Contents/MacOS/gumusay-ai"
MODELS="$2"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
fail() { echo "FAIL: $1"; exit 1; }
PART=("$AI" part --instrument bass --description "warm electric bass guitar that follows the root notes of the chords" --tempo 120 --beats 4 --seed 7)
part() { "${PART[@]}" "$@"; }

python3 scripts/make-demo.py "$WORK/song"
SONG="$WORK/song/Pad.wav"

echo "==> no download without consent"
if part --models "$WORK/none" --output "$WORK/part.wav" "$SONG" >"$WORK/log"; then fail "it went on"; fi
grep '"failed"' "$WORK/log"
[ ! -e "$WORK/none" ] || fail "it downloaded something"

if [ ! -e "$MODELS/ace-step/config.json" ]; then
	echo "==> a download that is interrupted goes on"
	# Not the function: $! is to be the service itself.
	"${PART[@]}" --models "$MODELS" --download --output "$WORK/part.wav" "$SONG" >"$WORK/log" &
	JOB=$!
	for _ in $(seq 600); do [ "$(grep -c '"downloading"' "$WORK/log")" -gt 20 ] && break; sleep 0.1; done
	kill "$JOB"
	wait "$JOB" || true
	tail -n 1 "$WORK/log"
	BEFORE="$(stat -f %z "$MODELS/ace-step/model.safetensors.part")"
	[ "$BEFORE" -gt 50000000 ] || fail "only $BEFORE bytes were kept"
fi

echo "==> a part for the whole song"
time part --models "$MODELS" --download --output "$WORK/part.wav" "$SONG" >"$WORK/log" || { cat "$WORK/log"; fail "no part"; }
head -n 1 "$WORK/log"
tail -n 1 "$WORK/log"
if [ -n "${BEFORE:-}" ]; then
	python3 - "$WORK/log" "$BEFORE" <<-'END'
		import json, sys
		first = json.loads(open(sys.argv[1]).readline())
		assert first["event"] == "downloading" and first["fraction"] * 6_669_355_440 >= int(sys.argv[2]), "it began again"
	END
fi
grep '"chosen"' "$WORK/log" || fail "it did not choose from several takes"
python3 scripts/check-part.py "$WORK/part.wav" 16 6
[ -z "$(find "$MODELS" -name '*.part')" ] || fail "it left something of the download behind"

echo "==> a part from the third bar on, without the network"
part --models "$MODELS" --from 4 --length 3.5 --output "$WORK/short.wav" "$SONG" | tail -n 1
python3 scripts/check-part.py "$WORK/short.wav" 3.5 0 2

echo "==> something new in the third and fourth bar"
part --models "$MODELS" --seed 8 --part "$WORK/part.wav" --new-from 4 --new-length 4 --output "$WORK/again.wav" "$SONG" >"$WORK/log" || { cat "$WORK/log"; fail "no passage"; }
grep '"chosen"' "$WORK/log" || fail "it did not choose from several takes"
python3 scripts/check-part.py "$WORK/again.wav" 16 6
python3 - "$WORK/part.wav" "$WORK/again.wav" <<'END'
import struct, sys
def read(path):
    data = open(path, "rb").read()
    start = data.index(b"data") + 8
    return struct.unpack(f"<{(len(data) - start) // 4}f", data[start:])
old, new = map(read, sys.argv[1:])
at = lambda seconds: round(seconds * 48000) * 2
assert len(old) == len(new)
assert old[:at(3.2)] == new[:at(3.2)] and old[at(8.8):] == new[at(8.8):], "it changed something else"
size = lambda values: sum(v * v for v in values) ** 0.5
now, change = new[at(4):at(8)], [a - b for a, b in zip(old[at(4):at(8)], new[at(4):at(8)])]
print(f"the passage differs by {size(change) / size(old[at(4):at(8)]):.0%}, its loudness is {size(now) / size(old[at(4):at(8)]):.0%}")
assert size(change) > 0.3 * size(now), "it is the old passage"
around = old[:at(4)] + old[at(8):]
louder = size(now) / len(now) ** 0.5 / (size(around) / len(around) ** 0.5)
print(f"it is {louder:.2f} times as loud as what is around it")
assert louder < 1.3, "it is too loud"
steps = [abs(new[i + 2] - new[i]) for i in range(at(3), at(9), 2)]
largest = max(abs(old[i + 2] - old[i]) for i in range(0, len(old) - 2, 2))
print(f"largest step between two samples: {max(steps):.3f}, before {largest:.3f}")
assert max(steps) < 2 * largest + 0.02, "a click"
END

echo "==> a voice with lyrics"
"$AI" part --instrument vocals --description "clear warm lead vocal" --lyrics $'[Verse]\nMorning light is on the river\nI can hear the city wake' --language en \
	--tempo 120 --beats 4 --seed 2 --models "$MODELS" --output "$WORK/voice.wav" "$SONG" >"$WORK/log" || { cat "$WORK/log"; fail "no voice"; }
if grep '"chosen"' "$WORK/log"; then fail "a melody has other notes than the chords"; fi
python3 scripts/check-part.py "$WORK/voice.wav" 16 0

echo "==> a song from words"
"$AI" song --description "upbeat funk, slap electric bass, clean guitar, tight drums" --length 8 --tempo 120 --beats 4 --key "A minor" --seed 1 \
	--models "$MODELS" --output "$WORK/song.wav" | tail -n 1
python3 scripts/check-part.py "$WORK/song.wav" 8 0
if "$AI" song --description pop --length 8 --seed 1 --models "$MODELS" --output "$WORK/song.wav" "$SONG" >"$WORK/log"; then fail "a new song needs no other one"; fi

echo "==> cancelling"
"${PART[@]}" --models "$MODELS" --output "$WORK/cancelled/part.wav" "$SONG" >"$WORK/log" &
JOB=$!
for _ in $(seq 600); do [ "$(grep -c '"playing"' "$WORK/log")" -gt 5 ] && break; sleep 0.1; done
kill "$JOB"
STATUS=0
wait "$JOB" || STATUS=$?
[ "$STATUS" = 2 ] || fail "status $STATUS"
[ -z "$(ls -A "$WORK/cancelled" 2>/dev/null)" ] || fail "it left something behind"
echo "PASS"
