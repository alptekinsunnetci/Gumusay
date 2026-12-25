#!/usr/bin/env bash
# Copyright (c) 2026 Alptekin Sünnetci
# SPDX-License-Identifier: AGPL-3.0-only
#
# Proves that a built app can update itself: serves a copy of it with a
# higher version number on 127.0.0.1 and lets the app install that. Also
# checks that a damaged download is refused.
#
#   bash scripts/test-update.sh <disk image of the app>

set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
IMAGE="$1"
WORK="$(mktemp -d)"
NEXT=999.0.0
PORT=8731
mkdir "$WORK/apps" "$WORK/feed" "$WORK/mount" "$WORK/next"
APP="$WORK/apps/Gumusay.app"

hdiutil attach -nobrowse -readonly -mountpoint "$WORK/mount" "$IMAGE" >/dev/null
ditto "$WORK/mount/Gumusay.app" "$APP"
hdiutil detach "$WORK/mount" >/dev/null
echo "==> installed: $("$APP/Contents/MacOS/Gumusay" --version)"

ditto "$APP" "$WORK/next/Gumusay.app"
plutil -replace CFBundleShortVersionString -string "$NEXT" "$WORK/next/Gumusay.app/Contents/Info.plist"
codesign --force --preserve-metadata=entitlements,flags --sign - "$WORK/next/Gumusay.app"
bash "$ROOT/scripts/make-dmg.sh" "$WORK/next/Gumusay.app" "$WORK/feed/Gumusay-$NEXT.dmg"
cat >"$WORK/feed/latest.json" <<JSON
{"tag_name": "v$NEXT", "body": "Test", "assets": [
  {"name": "Gumusay-$NEXT.dmg", "size": 1, "browser_download_url": "http://127.0.0.1:$PORT/Gumusay-$NEXT.dmg"},
  {"name": "SHA256SUMS.txt", "size": 1, "browser_download_url": "http://127.0.0.1:$PORT/SHA256SUMS.txt"}]}
JSON
python3 -m http.server "$PORT" --bind 127.0.0.1 --directory "$WORK/feed" >/dev/null 2>&1 &
SERVER=$!
trap 'kill $SERVER 2>/dev/null; pkill -f "$APP" 2>/dev/null; rm -rf "$WORK"' EXIT
sleep 2
export GUMUSAY_UPDATE_FEED="http://127.0.0.1:$PORT/latest.json"

echo "==> a damaged download"
BEFORE="$("$APP/Contents/MacOS/Gumusay" --version)"
printf '%064d  Gumusay-%s.dmg\n' 0 "$NEXT" >"$WORK/feed/SHA256SUMS.txt"
if "$APP/Contents/MacOS/Gumusay" --self-update; then
	echo "FAIL: installed a download with a wrong checksum"
	exit 1
fi
[ "$("$APP/Contents/MacOS/Gumusay" --version)" = "$BEFORE" ]

echo "==> a good download"
(cd "$WORK/feed" && shasum -a 256 "Gumusay-$NEXT.dmg" >SHA256SUMS.txt)
"$APP/Contents/MacOS/Gumusay" --self-update --relaunch
[ "$("$APP/Contents/MacOS/Gumusay" --version)" = "$NEXT" ]
codesign --verify --deep --strict "$APP"
for _ in $(seq 1 30); do
	pgrep -f "$APP/Contents/MacOS/Gumusay" >/dev/null && break
	sleep 1
done
pgrep -f "$APP/Contents/MacOS/Gumusay" >/dev/null || { echo "FAIL: the new version was not opened"; exit 1; }
[ "$(ls -A "$WORK/apps")" = "Gumusay.app" ] || { echo "FAIL: leftovers"; ls -lA "$WORK/apps"; exit 1; }
echo "PASS: updated itself to $NEXT and reopened"
