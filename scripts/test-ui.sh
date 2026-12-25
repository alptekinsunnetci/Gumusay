#!/usr/bin/env bash
# Copyright (c) 2026 Alptekin Sünnetci
# SPDX-License-Identifier: AGPL-3.0-only
#
# Edits a project in the window with the mouse and the keyboard, and looks at
# what is saved: move a clip to another track, undo and redo, trim, split,
# delete, rename, loop, change the tempo, fade, automate, add a VST3 plug-in,
# repeat a section, record, and recover after a crash. It takes over the mouse,
# and the positions fit the 1024 x 768 screen of a GitHub runner, so it is not
# for the Mac you work on.
#
#   bash scripts/test-ui.sh <disk image of the app> <folder for pictures> <folder with the test plug-ins>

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
# macOS asks a person before an app may record. A runner has none.
for data in "$HOME/Library" /Library; do
	sudo sqlite3 "$data/Application Support/com.apple.TCC/TCC.db" "insert or replace into access
		(service, client, client_type, auth_value, auth_reason, auth_version, indirect_object_identifier)
		values ('kTCCServiceMicrophone', 'net.sunnetci.Gumusay', 0, 2, 3, 1, 'UNUSED')"
done
mkdir -p "$HOME/Library/Audio/Plug-Ins/VST3"
cp -R "$3"/*.vst3 "$HOME/Library/Audio/Plug-Ins/VST3/"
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

# soon <what was done> <check ...>: saves until the check passes. A runner
# that does several things at once can need some seconds for a click.
soon() {
	local what="$1" said
	shift
	for _ in 1 2 3 4 5 6 7 8; do
		ui key 1 command
		sleep 1
		if said="$("$@" 2>&1)"; then
			[ -z "$said" ] || echo "$said"
			echo "PASS: $what"
			return
		fi
	done
	FAILED=$((${FAILED:-0} + 1))
	screencapture -x "$OUT/ui-failed-$FAILED.png"
	printf 'FAIL: %s\n%s\n' "$what" "$said"
}

# same <expected> <found>
same() { [ "$1" = "$2" ] || { printf '  expected %s\n  found    %s\n' "$1" "$2"; return 1; }; }

# expect <what was done> <clips>: compares what is in the project
expect() { soon "$1" has_clips "$2"; }
has_clips() { same "$1" "$(clips "$PROJECT/project.json")"; }

# A second is 40 points wide and starts at 250; a track is 96 points high.
BASS="Bass 2+2:6 8+8:2 10+10:6" PAD="Pad 0+0:16"
START="Drums 0+0:4 4+0:4 10+8:6; $BASS; $PAD"
start "$PROJECT"
expect "open and save" "$START"
MOVED="Drums 0+0:4 4+0:4; Bass 2+2:6 8+8:2 10+10:2 12+8:6; $PAD"
ui drag 770 190 80 96
expect "drag a clip to another track" "$MOVED"
undo
expect "undo" "$START"
ui key 6 command shift
expect "redo" "$MOVED"
undo
ui drag 770 190 -76 0
expect "a clip snaps to its neighbour" "Drums 0+0:4 4+0:4 8+8:6; $BASS; $PAD"
undo
ui drag 886 190 -80 0
expect "trim the end" "Drums 0+0:4 4+0:4 10+8:4; $BASS; $PAD"
ui drag 653 190 40 0
expect "trim the beginning" "Drums 0+0:4 4+0:4 11+9:3; $BASS; $PAD"
ui click 730 129
ui key 17 command
expect "split at the playhead" "Drums 0+0:4 4+0:4 11+9:1 12+10:2; $BASS; $PAD"
ui key 51
expect "delete the selected clip" "Drums 0+0:4 4+0:4 12+10:2; $BASS; $PAD"
ui click 330 200
ui key 8 command
ui click 650 190
ui key 9 command
expect "copy and paste a clip" "Drums 0+0:4 4+0:4 10+0:4; $BASS; $PAD"
undo
ui click 330 200
ui key 7 command
expect "cut it" "Drums 4+0:4 12+10:2; $BASS; $PAD"
undo
ui doubleclick 28 168
ui key 0 command
ui type "My Beat"
screencapture -x "$OUT/rename-en.png"
ui key 36
EDITED="My Beat 0+0:4 4+0:4 12+10:2; $BASS; $PAD"
expect "rename a track" "$EDITED"

# A copy of the track, which then goes two places down.
COPY="My Beat 2 0+0:4 4+0:4 12+10:2"
ui click 330 200
ui key 45 command shift
expect "duplicate a track" "${EDITED%%;*}; $COPY;${EDITED#*;}"
ui drag 28 264 0 192
expect "drag a track to another place" "$EDITED; $COPY"
screencapture -x "$OUT/tracks-en.png"
undo
undo
expect "undo both" "$EDITED"

# Into a folder, the one below it too, and the folder closed.
# foldered <what was done> <what there is>
foldered() { soon "$1" has_folders "$2"; }
has_folders() {
	same "$1" "$(python3 - "$PROJECT/project.json" <<'END'
import json, sys
project = json.load(open(sys.argv[1]))["project"]
print("; ".join(f["name"] + (" (closed)" if f["isClosed"] else "") + ": " + ", ".join(t["name"] for t in project["tracks"] if t.get("folder") == f["id"])
    for f in project["folders"]))
END
)"
}
ui click 330 200
ui key 5 command shift
sleep 1
ui key 0 command
ui type "Mine"
ui key 36
foldered "put a track into a folder" "Mine: My Beat"
ui drag 28 296 0 -96
foldered "drag a track into the folder" "Mine: Bass, My Beat"
screencapture -x "$OUT/folder-en.png"
ui click 15 158
foldered "close the folder" "Mine (closed): Bass, My Beat"
screencapture -x "$OUT/folder-closed-en.png"
undo
undo
undo
expect "undo the folder" "$EDITED"

# Low tracks are 52 points high: the second one is dragged up by as much.
ui key 27 command control
sleep 1
screencapture -x "$OUT/low-en.png"
ui drag 28 217 0 -52
sleep 1
ui key 24 command control shift
ui key 24 command control shift
sleep 1
screencapture -x "$OUT/high-en.png"
ui key 27 command control
undo
expect "drag a low track and undo it" "$EDITED"

# The arrows go from clip to clip: to the next one, down, and to the next one.
ui click 330 200
ui key 124
ui key 125
ui key 124
ui key 51
expect "delete the clip that the arrows found" "${EDITED/ 8+8:2/}"
undo
ui click 330 200
ui key 125 shift
ui key 46
# muted <what was done> <tracks>
muted() { soon "$1" has_muted "$2"; }
has_muted() { same "$1" "$(python3 -c 'import json, sys; print(", ".join(t["name"] for t in json.load(open(sys.argv[1]))["project"]["tracks"] if t["mute"]))' "$PROJECT/project.json")"; }
muted "mute the tracks of two clips" "My Beat, Bass"
ui key 46
muted "and not any more" ""

# What is typed is text, also where a letter alone is a command.
mixer="$(defaults read net.sunnetci.Gumusay mixer 2>/dev/null || true)"
ui key 44 command shift
sleep 2
ui click 230 122
ui type "mixer rack"
sleep 1
screencapture -x "$OUT/typed-en.png"
[ "$(defaults read net.sunnetci.Gumusay mixer 2>/dev/null || true)" = "$mixer" ] || { echo "FAIL: typing opened the mixer"; exit 1; }
ui key 44 command shift
sleep 1
expect "type in the help" "$EDITED"

# The state of now gets a name, which is kept in the package.
ui key 1 command option
sleep 2
ui type "Before the mix"
ui key 36
sleep 2
screencapture -x "$OUT/versions-en.png"
python3 - "$PROJECT" <<'END' || { echo "FAIL: keep a version under a name"; exit 1; }
import json, sys
from pathlib import Path
files = list((Path(sys.argv[1]) / "Versions").glob("* named.json"))
print("     ", [f.name for f in files])
assert len(files) == 1
version = json.loads(files[0].read_text())
assert version["name"] == "Before the mix" and version["project"]["tracks"][0]["name"] == "My Beat"
END
echo "PASS: keep a version under a name"
ui key 53
sleep 1
expect "the project is the same" "$EDITED"

# song <what was done> <tempo> <loop>
song() { soon "$1" has_song "$2 $3"; }
has_song() {
	same "$1" "$(python3 - "$PROJECT/project.json" <<'END'
import json, sys
project = json.load(open(sys.argv[1]))["project"]
tempo, loop = project["tempo"], project.get("loop")
print(f"{tempo['bpm']:g} {tempo['beats']}/{tempo['unit']}", loop and f"{loop['start']:g}-{loop['end']:g} {'on' if loop['on'] else 'off'}")
END
)"
}
ui drag 333 109 158 0 # 2.1 to 6 seconds; it goes to the beats
song "choose a loop" "120 4/4" "2-6 on"
ui drag 410 109 80 0
song "move the loop" "120 4/4" "4-8 on"
ui key 49
sleep 6
screencapture -x "$OUT/loop-en.png"
ui key 49
ui key 8
song "turn the loop off" "120 4/4" "4-8 off"
ui key 17 command option
sleep 1
ui key 0 command
ui type "90"
screencapture -x "$OUT/tempo-en.png"
ui key 36
ui key 53
song "change the tempo" "90 4/4" "4-8 off"
undo
song "undo the tempo" "120 4/4" "4-8 off"
expect "the clips stay where they are" "$EDITED"
for _ in 1 2 3; do ui key 24 command shift; done
sleep 1
screencapture -x "$OUT/zoom-en.png"
for _ in 1 2 3; do ui key 27 command; done
sleep 2

# Fades and the level of a clip.
ui click 330 200
ui drag 264 155 40 0
ui drag 396 155 -20 0
for _ in 1 2 3; do ui key 126 command option; done
has_fades() {
	python3 - "$PROJECT/project.json" <<'END'
import json, sys
clip = json.load(open(sys.argv[1]))["project"]["tracks"][0]["clips"][0]
print("     ", {name: round(clip[name], 2) for name in ("fadeIn", "fadeOut", "gain")})
assert abs(clip["fadeIn"] - 1) < 0.1 and abs(clip["fadeOut"] - 0.5) < 0.1 and clip["gain"] == 3
END
}
soon "fades and the level of a clip" has_fades
screencapture -x "$OUT/fades-en.png"
for _ in 1 2 3 4 5; do undo; done
expect "undo them" "$EDITED"

# Volume automation on the first track, whose lane goes from 142 to 237.
# points <what was done> <time:value ...>
points() { soon "$1" has_points "$2"; }
has_points() {
	python3 - "$PROJECT/project.json" "$1" <<'END'
import json, sys
found = [p for a in json.load(open(sys.argv[1]))["project"]["tracks"][0].get("automation", []) for p in a["points"]]
found = " ".join(f"{round(p['time'], 1):g}:{round(p['value'], 1):g}" for p in found)
assert found == sys.argv[2], f"expected {sys.argv[2]}, found {found}"
END
}
ui key 0
sleep 1
ui click 330 151
ui click 410 228
points "add points" "2:1 4:0"
ui drag 410 228 40 -39
points "move a point" "2:1 5:0.5"
screencapture -x "$OUT/automation-en.png"
ui doubleclick 330 151
points "remove a point" "5:0.5"
for _ in 1 2 3 4; do undo; done
points "undo the automation" ""

# The fader writes automation while the song plays.
ui key 36
ui key 13
ui key 49
sleep 1
ui drag 96 188 -50 0
screencapture -x "$OUT/writing-en.png"
ui key 49
ui key 13
has_written() {
	python3 - "$PROJECT/project.json" <<'END'
import json, sys
points = json.load(open(sys.argv[1]))["project"]["tracks"][0]["automation"][0]["points"]
print("     ", [(round(p["time"], 2), round(p["value"], 2)) for p in points])
assert 3 <= len(points) <= 14 and 0.5 < points[0]["time"] < 6 and points[-1]["time"] - points[0]["time"] > 0.4, "FAIL: when it was written"
assert abs(points[0]["value"] - 0.64) < 0.01 and points[-1]["value"] < 0.4, "FAIL: what was written"
assert [p["time"] for p in points] == sorted(p["time"] for p in points)
END
}
soon "write automation with a fader" has_written
undo
points "undo what was written" ""
ui click 525 129
ui key 0

# Of the two VST3 plug-ins one crashes, which must not take the app with it.
# The menu has a menu for each maker.
ui click 28 206
sleep 1
ui type "Gumusay"
ui key 124
sleep 1
screencapture -x "$OUT/plugin-menu-en.png"
ui key 36
sleep 3
screencapture -x "$OUT/plugin-en.png"
has_plugin() {
	python3 - "$PROJECT/project.json" <<'END'
import json, sys
effects = json.load(open(sys.argv[1]))["project"]["tracks"][0]["effects"]
print("     ", [(e["name"], e["plugin"], len(e["state"])) for e in effects])
assert [e["name"] for e in effects] == ["Gumusay TestGain"] and effects[0]["state"]
END
}
soon "add a VST3 plug-in" has_plugin
grep -q TestCrash "$HOME/Library/Application Support/Gumusay/VST3.xml" || { echo "FAIL: the broken plug-in is not known"; exit 1; }
[ -z "$(find "$HOME/Library/Logs/DiagnosticReports" -iname "gumusay*")" ] || { echo "FAIL: its crash was reported"; exit 1; }
echo "PASS: a broken plug-in does not take the app with it"
undo
expect "undo it" "$EDITED"

# Three effects of the app, whose windows float over the main one.
# effect <what was done> <what has to be true of the last effect e and its settings s, in Python>
effect() { soon "$1" has_effect "$2"; }
has_effect() {
	python3 - "$PROJECT/project.json" "$1" <<'END'
import json, sys
effects = json.load(open(sys.argv[1]))["project"]["tracks"][0]["effects"]
e = effects[-1] if effects else None
s = {k: float(v) for k, v in (p.split("=") for p in e["state"].split(";"))} if e else {}
print("     ", e and e["plugin"], s)
assert eval(sys.argv[2])
END
}
ui click 28 206
sleep 1
ui type "Equal"
screencapture -x "$OUT/effect-menu-en.png"
ui key 36
sleep 2
screencapture -x "$OUT/equalizer-en.png"
effect "add an equalizer" "e['plugin'] == 'Gumusay:eq' and s['lowGain'] == 0 and s['highCut'] == 20000"
undo
effect "undo the equalizer" "not effects"
ui click 28 206
sleep 1
ui type "Compr"
ui key 36
sleep 1
ui key 49
sleep 2
screencapture -x "$OUT/compressor-en.png"
ui key 49
effect "add a compressor" "e['plugin'] == 'Gumusay:compressor' and s['ratio'] == 3"
undo
effect "undo the compressor" "not effects"
ui click 28 206
sleep 1
ui type "De-E"
ui key 36
sleep 1
ui key 49
sleep 2
screencapture -x "$OUT/de-esser-en.png"
ui key 49
effect "add a de-esser" "e['plugin'] == 'Gumusay:de-esser' and s['frequency'] == 5000 and s['range'] == -8"
undo
effect "undo the de-esser" "not effects"
ui click 28 206
sleep 1
ui type "Duck"
ui key 36
sleep 2
screencapture -x "$OUT/ducker-en.png"
effect "add a ducker" "e['plugin'] == 'Gumusay:ducker' and s['range'] == -8"
undo
effect "undo the ducker" "not effects"
ui click 28 206
sleep 1
ui type "Guitar"
ui key 36
sleep 2
screencapture -x "$OUT/amp-en.png"
effect "add a guitar amp" "e['plugin'] == 'Gumusay:amp' and s['drive'] == 18 and s['cabinet'] == 0"
undo
effect "undo the guitar amp" "not effects"

# An instrument from the sound of a clip: a new track below it that is armed,
# and its window. An A on the keys of the computer plays it.
sampler() { soon "$1" has_sampler "$2"; }
has_sampler() {
	python3 - "$PROJECT/project.json" "$1" <<'END'
import json, sys
document = json.load(open(sys.argv[1]))
tracks = document["project"]["tracks"]
i = tracks[1].get("instrument") or {}
print("     ", document["format"], len(tracks), i.get("plugin"), i.get("state"), i.get("sample"))
assert eval(sys.argv[2])
END
}
ui click 330 200
ui key 34 command option
sleep 2
screencapture -x "$OUT/sampler-en.png"
sampler "make an instrument from a clip" "document['format'] == 4 and i['plugin'] == 'Gumusay:sampler' and i['sample']['length'] > 1 and 'root=60' in i['state']"
ui key 53
undo
sampler "undo the instrument" "document['format'] == 1 and not i"

# The same clip with a key for every hit: two bars of drums on every beat.
ui click 330 200
ui key 34 command option shift
sleep 2
screencapture -x "$OUT/pads-en.png"
sampler "put the hits on the keys" "document['format'] == 5 and len(i['sample']['pads']) == len(tracks[1]['clips'][0]['notes']) == 8 and tracks[0]['clips'][0]['mute']"
undo
sampler "undo the keys" "document['format'] == 1 and not i and not tracks[0]['clips'][0]['mute']"

# A first mix: it listens to the three tracks, then the window asks.
faders() { soon "$1" has_faders "$2"; }
has_faders() {
	python3 - "$PROJECT/project.json" "$1" <<'END'
import json, sys
v = [round(t["volume"], 1) for t in json.load(open(sys.argv[1]))["project"]["tracks"]]
print("     ", v)
assert eval(sys.argv[2])
END
}
ui key 37 command option
sleep 12
screencapture -x "$OUT/balance-en.png"
ui key 36
sleep 1
screencapture -x "$OUT/balanced-en.png"
faders "balance the tracks" "len(v) == 3 and v != [-3, -3, -3] and max(v) <= 6 and min(v) > -40"
undo
faders "undo the balance" "v == [-3, -3, -3]"
expect "the song is still as it was" "$EDITED"

# An instrument: a new track from the menu of the plus, a clip of four bars,
# and notes in the piano roll. Its grid is from 58, 423 to 1024, 651, with the
# whole clip of 16 quarter notes in it.
# notes <what was done> <what the notes have to be, in Python>
notes() { soon "$1" has_notes "$2"; }
has_notes() {
	python3 - "$PROJECT/project.json" "$1" <<'END'
import json, sys
document = json.load(open(sys.argv[1]))
track = document["project"]["tracks"][-1]
clip = track["clips"][0] if track["clips"] else {"notes": []}
n = [(round(n["start"], 2), round(n["length"], 2), n["pitch"], n["velocity"]) for n in clip["notes"]]
print("     ", track["name"], track.get("instrument", {}).get("plugin"), n)
assert document["format"] == 2 and eval(sys.argv[2])
END
}
ui click 232 123
sleep 1
ui type "Instrument"
ui key 124
sleep 1
ui type "Electric"
screencapture -x "$OUT/instrument-menu-en.png"
ui key 36
sleep 1
notes "a track with an instrument" "track['instrument']['plugin'] == 'Gumusay:electric-piano' and 'ampAttack=' in track['instrument']['state']"
ui doubleclick 300 480
sleep 1
ui doubleclick 65 540
ui doubleclick 125 520
ui doubleclick 185 500
screencapture -x "$OUT/notes-en.png"
notes "write notes" "[x[:2] for x in n] == [(0, 1), (1, 1), (2, 1)] and n[0][2] < n[1][2] < n[2][2]"
ui click 897 391
sleep 1
screencapture -x "$OUT/shape-en.png"
ui key 53
sleep 1
# The lane below shows the pedal, and then the wheel.
controls() { notes "$1" "[(c['kind'], round(c['time'], 1), c['value']) for c in clip['controls']] $2"; }
ui click 810 391
sleep 1
ui type "Pedal"
ui key 36
sleep 1
ui drag 64 680 118 0
controls "press the pedal" "== [(64, 0, 127), (64, 2, 0)]"
ui click 810 391
sleep 1
ui type "Pitch"
ui key 36
sleep 1
ui drag 240 681 100 -20
notes "turn the wheel" "sum(c['kind'] == 128 for c in clip['controls']) > 5 and max(c['value'] for c in clip['controls']) > 12000"
screencapture -x "$OUT/pedal-en.png"
ui doubleclick 300 681
notes "let it go" "not any(c['kind'] == 128 for c in clip['controls'])"
ui click 810 391
sleep 1
ui type "Velocity"
ui key 36
sleep 1
ui drag 195 500 60 0
notes "move a note" "n[2][:2] == (3, 1)"
ui key 126
notes "a semitone up" "n[2][2] - n[1][2] == 3 or n[2][2] - n[1][2] == 2"
ui key 0 command
ui key 2 command
notes "repeat all notes" "len(n) == 6 and n[3][0] == 4 and n[3][2:] == n[0][2:]"
ui key 49
sleep 3
screencapture -x "$OUT/piano-roll-en.png"
ui key 49
ui key 51
notes "delete the new notes" "len(n) == 3"
ui click 150 391
sleep 1
ui type "Shape"
ui key 36
sleep 2
screencapture -x "$OUT/instrument-window-en.png"
ui key 53

# The keys A and D of the computer are a C and an E. The new instrument is
# armed, so this records notes and not the microphone.
ui key 36
ui key 40 command
ui key 15
sleep 1
ui key 0
sleep 1
ui key 2
sleep 1
screencapture -x "$OUT/typing-en.png"
ui key 49
sleep 1
ui key 40 command
notes "record from a keyboard" "[x[2:] for x in n] == [(60, 100), (64, 100)] and 0.5 < n[1][0] / 2 - n[0][0] / 2 < 2"
# The same keys with a chord on each of them, chosen in the bar at the bottom.
undo
ui key 36
ui key 40 command
sleep 1
ui click 85 690
sleep 1
ui type "One Key"
ui key 124
sleep 1
ui type "Triad"
screencapture -x "$OUT/easy-keys-menu-en.png"
ui key 36
sleep 1
ui key 15
sleep 1
ui key 0
sleep 1
ui key 2
sleep 1
screencapture -x "$OUT/easy-keys-en.png"
ui key 49
sleep 1
notes "a key plays a chord" "sorted(x[2] for x in n) == [60, 64, 64, 67, 67, 71]"
# One note of it after the other, without a hand.
undo
ui click 85 690
sleep 1
ui type "Held"
ui key 124
sleep 1
ui type "One by One, Up"
screencapture -x "$OUT/arpeggio-menu-en.png"
ui key 36
sleep 1
ui click 85 690
sleep 1
ui type "Go On"
ui key 36
sleep 1
ui key 36
ui key 15
sleep 1
ui key 0
sleep 2
ui key 49
sleep 1
# A key that comes a little late plays at once, so the first note can be anywhere.
notes "an arpeggio in time with the song" "len(n) >= 6 and [x[2] for x in n] == [60, 64, 67] * (len(n) // 3) + [60, 64, 67][:len(n) % 3] and all(abs(x[0] * 2 - round(x[0] * 2)) < 0.15 for x in n[1:])"
ui click 85 690
sleep 1
ui type "Keys Play Their"
ui key 36
sleep 1
ui key 40 command
for _ in $(seq 14); do undo; done
expect "undo the instrument" "$EDITED"

# A rhythm on a new drum track, and its grid of 16 points for each sixteenth
# from 124, 423 on, with 22 points for each drum: crash, ride, open and closed
# hi-hat, three toms, clap, side stick, snare, kick.
ui click 232 123
sleep 1
ui type "Drum"
ui key 124
sleep 1
ui type "Rock"
screencapture -x "$OUT/rhythm-menu-en.png"
ui key 36
sleep 2
screencapture -x "$OUT/rhythm-en.png"
notes "a rhythm on a new track" "track['instrument']['plugin'] == 'Gumusay:drums' and [x[0] for x in n if x[2] == 38][:2] == [1, 3] and max(x[0] for x in n) == 31.75 and [x[0] for x in n if x[2] == 49] == [16]"
ui click 132 654
notes "a click on a hit takes it away" "[x[0] for x in n if x[2] == 36][0] == 2"
ui click 132 434
notes "a click on an empty cell adds one" "sorted(x[0] for x in n if x[2] == 49) == [0, 16]"
ui drag 132 588 64 0
notes "drag over some cells" "sorted(x[0] for x in n if x[2] == 39) == [0, 0.25, 0.5, 0.75, 1]"
screencapture -x "$OUT/beats-en.png"
undo
undo
undo
notes "undo the hits" "[x[0] for x in n if x[2] == 36][0] == 0 and not [x for x in n if x[2] == 39]"
undo
expect "undo the rhythm" "$EDITED"

# A section from 8 seconds on, which is then played twice.
sections() { soon "$1" has_sections "$2" "$3"; }
has_sections() { same "$1; $2" "$(marks "$PROJECT/project.json"); $(clips "$PROJECT/project.json")"; }
marks() {
	python3 - "$1" <<'END'
import json, sys
print(" ".join(f"{s['name']} {round(s['start'], 1):g}" for s in json.load(open(sys.argv[1]))["project"]["sections"]))
END
}
ui click 570 129
ui key 46 command shift
sections "a new section" "Section 1 8" "$EDITED"
ui key 2 command shift
sections "repeat it" "Section 1 8 Section 1 16" "My Beat 0+0:4 4+0:4 12+10:2 20+10:2; $BASS 16+8:2 18+10:6; $PAD 16+8:8"
screencapture -x "$OUT/sections-en.png"
undo
undo
expect "undo the sections" "$EDITED"

# The chords of the pad, which has no thirds: the key says which they are.
chords() { soon "$1" has_chords "$2"; }
has_chords() { same "$1" "$(chords_in "$PROJECT/project.json")"; }
chords_in() {
	python3 - "$1" <<'END'
import json, sys
print(" ".join(f"{c.get('chord', '-')} {round(c['start'], 1):g}" for c in json.load(open(sys.argv[1]))["project"]["chords"]))
END
}
ui click 450 390
ui key 40 command shift
chords "find the chords" "Am 0 F 2 C 4.7 G 6 Am 8 F 10 C 12.7 G 14"
screencapture -x "$OUT/chords-en.png"
undo
chords "undo the chords" ""
expect "the song is as it was" "$EDITED"

# Another tempo from the fifth bar on, where the playhead is.
tempos() { soon "$1" has_tempos "$2"; }
has_tempos() { same "$1" "$(tempos_in "$PROJECT/project.json")"; }
tempos_in() {
	python3 - "$1" <<'END'
import json, sys
project = json.load(open(sys.argv[1]))["project"]
print(f"{project['tempo']['bpm']:g}", *(f"{c['bar'] + 1}:{c['tempo']['bpm']:g}" for c in project["tempoChanges"]))
END
}
ui click 570 129
ui key 17 command option shift
tempos "a new tempo from here on" "120 5:120"
sleep 1
ui key 0 command
ui type "60"
ui key 36
sleep 1
screencapture -x "$OUT/tempo-change-en.png"
ui key 53
tempos "choose it" "120 5:60"
sleep 1
screencapture -x "$OUT/tempo-changed-en.png"
undo
undo
tempos "undo the tempos" "120"
expect "the clips stay where they were" "$EDITED"

ui key 7
ui key 11 command option
sleep 1
ui key 49
sleep 2
screencapture -x "$OUT/mixer-en.png"
ui key 49

ui click 450 190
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

# Records on a new track, and again where that ended, until the app is killed.
RECORDINGS="$HOME/Library/Application Support/Gumusay/Recordings"
# recorded <clips>: the recorded track has clips of 2 to 7 seconds without gaps
recorded() { soon "$2" has_recorded "$1"; }
has_recorded() {
	python3 - "$PROJECT" "$1" <<'END'
import json, struct, sys
from pathlib import Path
package, count = Path(sys.argv[1]), int(sys.argv[2])
project = json.loads((package / "project.json").read_text())["project"]
track, files = project["tracks"][-1], {f["id"]: f for f in project["files"]}
print("     ", track["name"], [(round(c["start"], 2), round(c["length"], 2)) for c in track["clips"]])
assert track["name"] == "Track 1" and len(track["clips"]) == count, "FAIL: the number of recordings"
end = 0
for clip in track["clips"]:
    assert abs(clip["start"] - end) < 0.1 and 2 < clip["length"] < 7, "FAIL: the place of a recording"
    end = clip["start"] + clip["length"]
    data = (package / "Audio" / files[clip["file"]]["path"]).read_bytes()
    sound = data.index(b"data") + 8
    length = struct.unpack("<I", data[sound - 4:sound])[0]
    assert abs(length / 3 / 48000 - clip["length"]) < 0.1 and len(data) - sound - length < 8, "FAIL: the length in the file"
END
}
ui key 36 # back to the beginning
ui key 15
sleep 3
screencapture -x "$OUT/record-en.png"
ui key 49
sleep 1
recorded 1 "record on a new track"
ui key 15
sleep 3
pkill -9 -x Gumusay
sleep 1
start "$PROJECT"
ui key 36
sleep 3
screencapture -x "$OUT/recovered-take-en.png"
recorded 2 "a crash does not lose a recording"

# Round after round in the loop, which is at 4 to 8 seconds.
# takes <what was done> <take>...: which one each clip there plays
takes() { soon "$1" has_takes "$2"; }
has_takes() {
	same "$1" "$(python3 - "$PROJECT/project.json" <<'END'
import json, sys
track = json.load(open(sys.argv[1]))["project"]["tracks"][-1]
clips = [c for c in track["clips"] if c["takes"]]
assert all(len(c["takes"]) in (2, 3) for c in clips), "FAIL: the number of takes"
assert all(abs(c["offset"] - c["takes"][c["take"]]["origin"] - c["start"] + 4) < 0.01 for c in clips), "FAIL: a take is not where it was sung"
assert clips and clips[0]["start"] == 4 and abs(clips[-1]["start"] + clips[-1]["length"] - 8) < 0.01, "FAIL: not the loop"
print(" ".join(str(c["take"] + 1) for c in clips))
END
)"
}
ui key 8
ui key 15
sleep 11
screencapture -x "$OUT/takes-recording-en.png"
ui key 49
takes "record round after round" 2
ui key 126 option
takes "choose the take before" 1
ui key 36
ui key 49
sleep 6
ui key 49
ui key 17 command
takes "cut it" "1 1"
ui key 125 option
takes "another take for one piece" "2 1"
screencapture -x "$OUT/takes-en.png"

# Only inside the loop: it begins two bars before it and stops by itself. The
# second time, what was there becomes the first take.
# punched <what was done> <takes>
punched() { soon "$1" has_punched "$2"; }
has_punched() {
	same "$1" "$(python3 - "$PROJECT/project.json" <<'END'
import json, sys
clips = json.load(open(sys.argv[1]))["project"]["tracks"][-1]["clips"]
new = [c for c in clips if c["start"] == 4]
assert len(new) == 1 and abs(new[0]["length"] - 4) < 0.01, "FAIL: not the loop"
assert all(c["start"] + c["length"] < 4.01 for c in clips if c["start"] < 4), "FAIL: the clips before it"
assert new[0]["offset"] > 3.5, "FAIL: it did not begin before the loop"
print(len(new[0]["takes"]))
END
)"
}
ui key 15 shift
ui key 15
sleep 5
screencapture -x "$OUT/inside-recording-en.png"
sleep 6
punched "record inside the loop" 0
ui key 15
sleep 11
punched "record inside it once more" 2
screencapture -x "$OUT/inside-en.png"

# Another name in the Finder: what is saved goes there, with all its sounds.
sounds="$(ls "$PROJECT/Audio" | wc -l)"
mv "$PROJECT" "$WORK/song/Renamed.gumusay"
PROJECT="$WORK/song/Renamed.gumusay"
ui key 126 option
punched "save a project that was renamed" 2
[ ! -e "$WORK/song/Demo.gumusay" ] || { echo "FAIL: it was saved at the old place"; exit 1; }
[ "$(ls "$PROJECT/Audio" | wc -l)" = "$sounds" ] || { echo "FAIL: its sounds"; ls "$PROJECT/Audio"; exit 1; }
echo "PASS: it has all its sounds"
screencapture -x "$OUT/renamed-en.png"

ui key 12 command
sleep 2
! pgrep -x Gumusay >/dev/null || { screencapture -x "$OUT/ui-failed.png"; echo "FAIL: the app did not quit"; exit 1; }
echo "PASS: quit without a question"
[ -z "$(ls "$RECORDINGS" 2>/dev/null)" ] || { echo "FAIL: recordings are left"; exit 1; }

# As if a plug-in had ended the app while the project was opened: it asks
# whether to open it without them. Return means yes.
mkdir -p "$(dirname "$RECOVERY")"
python3 -c 'import json, pathlib, sys; print(json.dumps({"package": pathlib.Path(sys.argv[1]).as_uri() + "/"}))' "$PROJECT" > "$(dirname "$RECOVERY")/loading.json"
start "$PROJECT"
screencapture -x "$OUT/without-plugins-en.png"
ui key 36
sleep 2
punched "open a project whose plug-ins ended the app" 2
[ ! -e "$(dirname "$RECOVERY")/loading.json" ] || { echo "FAIL: it would ask again"; exit 1; }
screencapture -x "$OUT/opened-without-en.png"
ui key 12 command
sleep 2
! pgrep -x Gumusay >/dev/null || { screencapture -x "$OUT/ui-failed.png"; echo "FAIL: the app did not quit"; exit 1; }
rm -rf "$WORK"

[ "${FAILED:-0}" = 0 ]
