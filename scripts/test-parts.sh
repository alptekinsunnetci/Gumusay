#!/usr/bin/env bash
# Copyright (c) 2026 Alptekin Sünnetci
# SPDX-License-Identifier: AGPL-3.0-only
#
# Lets the AI service write a part for a small song, as the app does. The
# first time it downloads the model (6.7 GB) into the given folder.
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
python3 scripts/check-part.py "$WORK/part.wav" 16 6
[ -z "$(find "$MODELS" -name '*.part')" ] || fail "it left something of the download behind"

echo "==> a part from the third bar on, without the network"
part --models "$MODELS" --from 4 --length 3.5 --output "$WORK/short.wav" "$SONG" | tail -n 1
python3 scripts/check-part.py "$WORK/short.wav" 3.5 0 2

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
