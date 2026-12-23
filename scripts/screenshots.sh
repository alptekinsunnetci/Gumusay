#!/usr/bin/env bash
# Copyright (c) 2026 Alptekin Sünnetci
# SPDX-License-Identifier: AGPL-3.0-only
#
# Opens the app in each language and takes a picture of the screen. The
# Build workflow uses it to show what a version looks like.
#
#   bash scripts/screenshots.sh <disk image of the app> <folder>

set -euo pipefail
WORK="$(mktemp -d)"
mkdir -p "$2" "$WORK/mount"
hdiutil attach -nobrowse -readonly -mountpoint "$WORK/mount" "$1" >/dev/null
ditto "$WORK/mount/Gumusay.app" "$WORK/Gumusay.app"
hdiutil detach "$WORK/mount" >/dev/null

for language in en tr; do
	"$WORK/Gumusay.app/Contents/MacOS/Gumusay" -AppleLanguages "($language)" &
	PID=$!
	sleep 8
	kill -0 "$PID" || { echo "FAIL: the app has quit"; exit 1; }
	screencapture -x "$2/main-$language.png"
	kill "$PID"
	wait "$PID" || true
done
rm -rf "$WORK"
