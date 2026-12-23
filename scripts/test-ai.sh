#!/usr/bin/env bash
# Copyright (c) 2026 Alptekin Sünnetci
# SPDX-License-Identifier: AGPL-3.0-only
#
# Splits a small song with the AI service, as the app does, and hears its
# notes. Downloads the models (110 MB) into the given folder if they are not
# there yet.
#
#   bash scripts/test-ai.sh <GumusayAI.app> <engine_test> <models folder>

set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
AI="$1/Contents/MacOS/gumusay-ai"
ENGINE="$2"
MODELS="$3"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
separate() { "$AI" separate --model htdemucs_6s "$@"; }
fail() { echo "FAIL: $1"; exit 1; }

python3 scripts/make-demo.py "$WORK/song" --mix
afconvert -f m4af -d aac@44100 -c 2 -b 192000 "$WORK/song/Song.wav" "$WORK/song.m4a"

echo "==> no download without consent"
if separate --models "$WORK/none" --output "$WORK/out" "$WORK/song.m4a" >"$WORK/log"; then fail "it went on"; fi
grep '"failed"' "$WORK/log"
[ -z "$(ls -A "$WORK/none" 2>/dev/null)" ] || fail "it downloaded something"

echo "==> split"
separate --models "$MODELS" --download --output "$WORK/out" "$WORK/song.m4a" >"$WORK/log" || { cat "$WORK/log"; fail "split"; }
echo "$(grep -c '"downloading"' "$WORK/log") reports of the download"
tail -n 1 "$WORK/log" >"$WORK/last"
cat "$WORK/last"
grep -q '"finished"' "$WORK/last" || fail "no result"
[ "$(cd "$WORK/out" && echo *)" = "bass.wav drums.wav guitar.wav other.wav piano.wav vocals.wav" ] || fail "the stems are not there"

echo "==> together the stems are the song, in step with it"
"$ENGINE" --mix "$WORK/song-mix.wav" "$WORK/song.m4a"
"$ENGINE" --mix "$WORK/stems-mix.wav" "$WORK"/out/*.wav
python3 scripts/compare-audio.py "$WORK/song-mix.wav" "$WORK/stems-mix.wav" 10

echo "==> notes"
if "$AI" notes --models "$WORK/none" --output "$WORK/pad.pitch" "$WORK/song/Pad.wav" >"$WORK/log"; then fail "it went on without a model"; fi
grep '"failed"' "$WORK/log"
"$AI" notes --models "$MODELS" --download --output "$WORK/pad.pitch" "$WORK/song/Pad.wav" >"$WORK/log" || { cat "$WORK/log"; fail "notes"; }
tail -n 1 "$WORK/log"
python3 scripts/check-notes.py "$WORK/pad.pitch"
afconvert -f m4af -d aac@48000 -c 2 "$WORK/song/Pad.wav" "$WORK/pad.m4a"
"$AI" notes --models "$MODELS" --output "$WORK/pad2.pitch" "$WORK/pad.m4a" | tail -n 1
python3 scripts/check-notes.py "$WORK/pad2.pitch"

echo "==> a file that is not audio"
echo "no audio" >"$WORK/text.wav"
if separate --models "$MODELS" --output "$WORK/bad" "$WORK/text.wav" >"$WORK/log"; then fail "it went on"; fi
grep '"unreadable"' "$WORK/log"
[ ! -e "$WORK/bad" ] || fail "it left something behind"

echo "==> cancelling"
"$AI" separate --model htdemucs_6s --models "$MODELS" --output "$WORK/cancelled/out" "$WORK/song.m4a" >"$WORK/log" &
JOB=$!
for _ in $(seq 100); do grep -q '"separating"' "$WORK/log" && break; sleep 0.1; done
kill "$JOB"
STATUS=0
wait "$JOB" || STATUS=$?
[ "$STATUS" = 2 ] || fail "status $STATUS"
[ -z "$(ls -A "$WORK/cancelled" 2>/dev/null)" ] || fail "it left something behind"

echo "==> the app that started it is gone"
bash -c '"$0" separate --model htdemucs_6s --models "$1" --output "$2" "$3" >"$4" & echo $! >"$5"; sleep 0.5' \
	"$AI" "$MODELS" "$WORK/orphan/out" "$WORK/song.m4a" "$WORK/log" "$WORK/pid"
for _ in $(seq 100); do kill -0 "$(cat "$WORK/pid")" 2>/dev/null || break; sleep 0.1; done
! kill -0 "$(cat "$WORK/pid")" 2>/dev/null || fail "it still runs"
[ -z "$(ls -A "$WORK/orphan" 2>/dev/null)" ] || fail "it went on"
echo "PASS"
