#!/usr/bin/env bash
# Copyright (c) 2026 Alptekin Sünnetci
# SPDX-License-Identifier: AGPL-3.0-only
#
# Edits a project in the window with the mouse and the keyboard, and looks at
# what is saved: move a clip to another track, undo and redo, trim, split,
# delete, rename, and recover after a crash. It takes over the mouse, and the
# positions fit the 1024 x 768 screen of a GitHub runner, so it is not for the
# Mac you work on.
#
#   bash scripts/test-ui.sh <disk image of the app> <folder for pictures>

set -euo pipefail
[ -n "${CI:-}" ] || { echo "This test takes over the mouse. It only runs with CI=1."; exit 1; }
HERE="$(cd "$(dirname "$0")" && pwd)"
WORK="$(mktemp -d)"
OUT="$2"
mkdir -p "$OUT" "$WORK/mount"
hdiutil attach -nobrowse -readonly -mountpoint "$WORK/mount" "$1" >/dev/null
ditto "$WORK/mount/Gumusay.app" "$WORK/Gumusay.app"
hdiutil detach "$WORK/mount" >/dev/null
python3 "$HERE/make-demo.py" "$WORK/song" --project
swiftc -o "$WORK/ui" "$HERE/ui-events.swift"

PROJECT="$WORK/song/Demo.gumusay"
RECOVERY="$HOME/Library/Application Support/Gumusay/Recovery/project.json"
ui() { "$WORK/ui" "$@"; }
undo() { ui key 6 command; }
start() {
	open -a "$WORK/Gumusay.app" "$@" --args -AppleLanguages "(en)"
	sleep 6
	pgrep -x Gumusay >/dev/null || { echo "FAIL: the app has quit"; exit 1; }
}

# clips <file>: every track with "start+offset:length" of its clips
clips() {
	python3 - "$1" <<'END'
import json, sys
root = json.load(open(sys.argv[1]))
project = root.get("project") or root["document"]["project"]
print("; ".join(t["name"] + " " + " ".join(f"{round(c['start'], 1):g}+{round(c['offset'], 1):g}:{round(c['length'], 1):g}"
      for c in t["clips"]) for t in project["tracks"]))
END
}

# expect <what was done> <clips>: saves, and compares what is in the project
expect() {
	ui key 1 command
	sleep 1
	local now
	now="$(clips "$PROJECT/project.json")"
	if [ "$now" != "$2" ]; then
		screencapture -x "$OUT/ui-failed.png"
		printf 'FAIL: %s\n  expected %s\n  found    %s\n' "$1" "$2" "$now"
		exit 1
	fi
	echo "PASS: $1"
}

# A second is 40 points wide and starts at 250; a track is 96 points high.
BASS="Bass 2+2:6 8+8:2 10+10:6" PAD="Pad 0+0:16"
START="Drums 0+0:4 4+0:4 10+8:6; $BASS; $PAD"
start "$PROJECT"
expect "open and save" "$START"
MOVED="Drums 0+0:4 4+0:4; Bass 2+2:6 8+8:2 10+10:2 12+8:6; $PAD"
ui drag 770 176 80 96
expect "drag a clip to another track" "$MOVED"
undo
expect "undo" "$START"
ui key 6 command shift
expect "redo" "$MOVED"
undo
ui drag 770 176 -76 0
expect "a clip snaps to its neighbour" "Drums 0+0:4 4+0:4 8+8:6; $BASS; $PAD"
undo
ui drag 886 176 -80 0
expect "trim the end" "Drums 0+0:4 4+0:4 10+8:4; $BASS; $PAD"
ui drag 653 176 40 0
expect "trim the beginning" "Drums 0+0:4 4+0:4 11+9:3; $BASS; $PAD"
ui click 730 115
ui key 17 command
expect "split at the playhead" "Drums 0+0:4 4+0:4 11+9:1 12+10:2; $BASS; $PAD"
ui key 51
expect "delete the selected clip" "Drums 0+0:4 4+0:4 12+10:2; $BASS; $PAD"
ui doubleclick 28 154
ui key 0 command
ui type "My Beat"
screencapture -x "$OUT/rename-en.png"
ui key 36
EDITED="My Beat 0+0:4 4+0:4 12+10:2; $BASS; $PAD"
expect "rename a track" "$EDITED"

ui click 450 176
ui key 51
sleep 2
pkill -9 -x Gumusay
sleep 1
LOST="My Beat 0+0:4 12+10:2; $BASS; $PAD"
[ "$(clips "$RECOVERY")" = "$LOST" ] || { echo "FAIL: the recovery copy has $(clips "$RECOVERY")"; exit 1; }
start
ui key 36
sleep 2
screencapture -x "$OUT/recovered-en.png"
expect "recover after a crash" "$LOST"
[ ! -e "$RECOVERY" ] || { echo "FAIL: the recovery copy is still there"; exit 1; }

ui key 12 command
sleep 2
! pgrep -x Gumusay >/dev/null || { screencapture -x "$OUT/ui-failed.png"; echo "FAIL: the app did not quit"; exit 1; }
echo "PASS: quit without a question"
rm -rf "$WORK"
