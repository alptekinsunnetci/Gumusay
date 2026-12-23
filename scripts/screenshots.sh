#!/usr/bin/env bash
# Copyright (c) 2026 Alptekin Sünnetci
# SPDX-License-Identifier: AGPL-3.0-only
#
# Opens the app and takes pictures of the screen: in Turkish with an empty
# project, in English with a small song playing, the question before a song is
# split into stems, and the stems. So it also tests that the app splits songs.
# The Build workflow uses it to show what a version looks like.
#
#   bash scripts/screenshots.sh <disk image of the app> <folder>

set -euo pipefail
WORK="$(mktemp -d)"
OUT="$2"
mkdir -p "$OUT" "$WORK/mount"
hdiutil attach -nobrowse -readonly -mountpoint "$WORK/mount" "$1" >/dev/null
ditto "$WORK/mount/Gumusay.app" "$WORK/Gumusay.app"
hdiutil detach "$WORK/mount" >/dev/null

APP="$WORK/Gumusay.app/Contents/MacOS/Gumusay"
DATA="$HOME/Library/Application Support/Gumusay"
python3 "$(dirname "$0")/make-demo.py" "$WORK/song" --mix

# picture <name> <language> <seconds to wait, or a file to wait for> <option>...
picture() {
	"$APP" -AppleLanguages "($2)" "${@:4}" &
	local pid=$! name="$1"
	if [[ "$3" = */* ]]; then
		for _ in $(seq 180); do compgen -G "$3" >/dev/null && break; sleep 1; done
		compgen -G "$3" || { echo "FAIL: no $3"; screencapture -x "$OUT/$name-failed.png"; exit 1; }
		sleep 4
	else
		sleep "$3"
	fi
	kill -0 "$pid" || { echo "FAIL: the app has quit"; exit 1; }
	screencapture -x "$OUT/$name.png"
	kill "$pid"
	wait "$pid" || true
}

picture main-tr tr 8
picture main-en en 8 --play "--open=$WORK/song/Drums.wav" "--open=$WORK/song/Bass.wav" "--open=$WORK/song/Pad.wav"
picture split-tr tr 6 "--open=$WORK/song/Song.wav" --split
picture split-en en 6 "--open=$WORK/song/Song.wav" --split
"$WORK/Gumusay.app/Contents/Helpers/GumusayAI.app/Contents/MacOS/gumusay-ai" separate --model htdemucs_6s \
	--models "$DATA/Models" --download --output "$WORK/out" "$WORK/song/Song.wav" | tail -n 1
picture stems-en en "$DATA/Stems/Song */vocals.wav" "--open=$WORK/song/Song.wav" --split=htdemucs_6s
rm -rf "$WORK"
