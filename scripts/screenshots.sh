#!/usr/bin/env bash
# Copyright (c) 2026 Alptekin Sünnetci
# SPDX-License-Identifier: AGPL-3.0-only
#
# Opens the app and takes pictures of the screen: in Turkish with an empty
# project, in English with a small song playing, a project opened from the
# Finder, the question after a crash, the export, the questions before a song is
# split into stems and before a part is written, and the stems. So it also tests
# that the app opens, saves, recovers and exports projects and splits songs.
# The Build workflow uses it to show what a version looks like.
#
#   bash scripts/screenshots.sh <disk image of the app> <folder>

set -uo pipefail
FAILED=
trap 'FAILED=1; echo "FAIL: line $LINENO"' ERR
WORK="$(mktemp -d)"
OUT="$2"
mkdir -p "$OUT" "$WORK/mount" "$WORK/exported"
hdiutil attach -nobrowse -readonly -mountpoint "$WORK/mount" "$1" >/dev/null
ditto "$WORK/mount/Gumusay.app" "$WORK/Gumusay.app"
hdiutil detach "$WORK/mount" >/dev/null

APP="$WORK/Gumusay.app/Contents/MacOS/Gumusay"
DATA="$HOME/Library/Application Support/Gumusay"
python3 "$(dirname "$0")/make-demo.py" "$WORK/song" --mix --live --voice --loose --noisy --beatbox --project

# What the last picture left for recovery; a killed app counts as crashed.
forget() { rm -rf "$DATA/Recovery"; }

# Whether anything but the menu bar and the Dock is on a picture.
shows_window() {
	sips -s format bmp -z 77 102 "$1" --out "$WORK/small.bmp" >/dev/null
	python3 - "$WORK/small.bmp" <<'END'
import struct, sys
data = open(sys.argv[1], "rb").read()
start, width, height, bits = struct.unpack_from("<I", data, 10)[0], *struct.unpack_from("<ii", data, 18), struct.unpack_from("<H", data, 28)[0]
row, step, height = (width * bits // 8 + 3) // 4 * 4, bits // 8, abs(height)
middle = [max(data[start + y * row + x * step + c] for c in range(3)) for y in range(height // 5, height * 4 // 5) for x in range(width)]
sys.exit(sum(value < 4 for value in middle) > 0.9 * len(middle))
END
}

# picture <name> <language> <seconds to wait, or a file to wait for> <option>...
picture() {
	[[ "$1" = recover-* ]] || forget
	"$APP" -AppleLanguages "($2)" "${@:4}" &
	local pid=$! name="$1"
	if [[ "$3" = */* ]]; then
		for _ in $(seq 180); do compgen -G "$3" >/dev/null && break; sleep 1; done
		compgen -G "$3" || { echo "FAIL: no $3"; screencapture -x "$OUT/$name-failed.png"; FAILED=1; }
		sleep 4
	else
		sleep "$3"
		[ "$name" != chain-en ] || sample "$pid" 2 -file "$OUT/chain-sample.txt" >/dev/null || true
	fi
	kill -0 "$pid" || { echo "FAIL: the app has quit"; FAILED=1; }
	screencapture -x "$OUT/$name.png"
	shows_window "$OUT/$name.png" || { echo "FAIL: no window on $name"; FAILED=1; }
	kill "$pid"
	wait "$pid" || true
}

picture main-tr tr 8
picture main-en en 8 --play "--open=$WORK/song/Drums.wav" "--open=$WORK/song/Bass.wav" "--open=$WORK/song/Pad.wav"

[ -s "$DATA/Recovery/project.json" ] || { echo "FAIL: no copy for recovery"; FAILED=1; }
cp -r "$DATA/Recovery" "$WORK/recovery"
picture meter-tr tr 12 --meter --play "--open=$WORK/song/Drums.wav" "--open=$WORK/song/Bass.wav" "--open=$WORK/song/Pad.wav"
picture meter-en en 12 --meter --play "--open=$WORK/song/Song.wav"
# A D string that is a little too low.
picture tuner-tr tr 6 --tuner=145.6 "--open=$WORK/song/Song.wav"
picture tuner-en en 6 --tuner=110 "--open=$WORK/song/Song.wav"
picture makam-tr tr 6 --makam=hicaz --shows-makam "--open=$WORK/song/Song.wav"
picture makam-en en 6 --makam=ussak --shows-makam "--open=$WORK/song/Song.wav"
picture transpose-tr tr 6 --transpose "--open=$WORK/song/Drums.wav" "--open=$WORK/song/Bass.wav" "--open=$WORK/song/Pad.wav"
picture transpose-en en 6 --transpose "--open=$WORK/song/Drums.wav" "--open=$WORK/song/Bass.wav" "--open=$WORK/song/Pad.wav"
# Segâh, as a bağlama plays it.
picture tuner-makam-tr tr 6 --makam=ussak --tuner=241.0 "--open=$WORK/song/Song.wav"
forget
cp -r "$WORK/recovery" "$DATA/Recovery"
picture recover-en en 6
[ -s "$DATA/Recovery/project.json" ] || { echo "FAIL: the copy went before the answer"; FAILED=1; }
forget

# A project comes back as it was saved, with its audio. Then it is opened as
# with a double click, in a place where the first one no longer is.
picture project-en en "$WORK/Saved.gumusay/project.json" "--open=$WORK/song/Demo.gumusay" "--save=$WORK/Saved.gumusay"
[ ! -e "$DATA/Recovery/project.json" ] || { echo "FAIL: a saved project was left for recovery"; FAILED=1; }
# A friend has a copy of the project and goes on working.
cp -R "$WORK/song/Demo.gumusay" "$WORK/Friend.gumusay"
python3 - "$WORK/Friend.gumusay/project.json" <<'EOF'
import copy, json, sys, uuid
document = json.load(open(sys.argv[1]))
tracks = document["project"]["tracks"]
new = json.loads(json.dumps(tracks[1]))
new["id"], new["name"] = str(uuid.uuid4()).upper(), "Second Bass"
for clip in new["clips"]:
    clip["id"] = str(uuid.uuid4()).upper()
tracks[0]["clips"][0]["gain"] = 3
tracks[1]["volume"] = -9
tracks.append(new)
json.dump(document, open(sys.argv[1], "w"))
EOF
picture tracks-from-en en 8 "--open=$WORK/song/Demo.gumusay" "--tracks-from=$WORK/Friend.gumusay"
picture tracks-added-tr tr "$WORK/Both.gumusay/project.json" "--open=$WORK/song/Demo.gumusay" "--tracks-from-now=$WORK/Friend.gumusay" "--save=$WORK/Both.gumusay"
python3 - "$WORK/Both.gumusay/project.json" <<'EOF'
import json, sys
tracks = json.load(open(sys.argv[1]))["project"]["tracks"]
found = [(track["name"], track["volume"], len(track["clips"])) for track in tracks]
print(found)
if len(tracks) != 4 or tracks[1]["volume"] != -9 or tracks[0]["clips"][0]["gain"] != 3 or tracks[3]["name"] != "Second Bass":
    sys.exit("FAIL: the tracks of the other project")
EOF
picture comments-en en 7 "--open=$WORK/song/Demo.gumusay" "--remark=all:For Ella: the drums are yours" "--remark=4:The bass comes in too loud" "--remark=8.5:A fill here?" --remarks
rm -r "$WORK/song/Demo.gumusay"
python3 - "$WORK/Saved.gumusay" <<'END'
import json, sys
from pathlib import Path
package = Path(sys.argv[1])
project = json.loads((package / "project.json").read_text())["project"]
print("Saved:", [(t["name"], len(t["clips"])) for t in project["tracks"]], sorted(f.name for f in (package / "Audio").iterdir()))
assert [(t["name"], len(t["clips"])) for t in project["tracks"]] == [("Drums", 3), ("Bass", 3), ("Pad", 1)]
assert all((package / "Audio" / f["path"]).stat().st_size > 1000 for f in project["files"])
END
forget
open -a "$WORK/Gumusay.app" "$WORK/Saved.gumusay" --args -AppleLanguages "(tr)"
sleep 8
screencapture -x "$OUT/finder-tr.png"
pkill -x Gumusay || { echo "FAIL: the app has quit"; FAILED=1; }
sleep 1
[ ! -e "$DATA/Recovery/project.json" ] || { echo "FAIL: opening changed the project"; FAILED=1; }

# With sections.
python3 - "$WORK/Saved.gumusay/project.json" <<'END'
import json, sys, uuid
document = json.load(open(sys.argv[1]))
document["project"]["sections"] = [{"id": str(uuid.uuid4()).upper(), "name": name, "start": start}
                                   for name, start in (("Intro", 0), ("Verse", 2), ("Chorus", 6), ("Verse", 10), ("Outro", 14))]
json.dump(document, open(sys.argv[1], "w"))
END
picture sections-en en 6 "--open=$WORK/Saved.gumusay"

# Words that were sung, as the AI service writes them down.
python3 - "$WORK/words.json" <<'END'
import json, sys
lines = ((2, "We were young and the night was long"), (4.6, "nobody knew where the road would go"), (8, "Come on home, come on home"), (11, "there is a light in the window"))
heard = [[{"text": " " + word, "start": start + 0.3 * i, "end": start + 0.3 * i + 0.25} for i, word in enumerate(line.split())] for start, line in lines]
json.dump({"language": "en", "lines": heard}, open(sys.argv[1], "w"))
END
picture lyrics-tr tr 12 "--open=$WORK/Saved.gumusay" "--lyrics=$WORK/words.json" --play
picture lyrics-ask-en en 6 "--open=$WORK/song/Song.wav" --lyrics

# Three words cut out of the song with their sound: from 2.6 to 3.5 seconds.
picture words-en en 7 "--open=$WORK/song/Song.wav" "--lyrics=$WORK/words.json" --words=0.2-0.4
picture words-whole-en en "$WORK/exported/Words.wav" "--open=$WORK/song/Song.wav" "--lyrics=$WORK/words.json" --words=0.2-0.4 "--export=$WORK/exported/Words.wav"
picture words-cut-en en "$WORK/exported/Cut words.wav" "--open=$WORK/song/Song.wav" "--lyrics=$WORK/words.json" --words=0.2-0.4 --cut "--export=$WORK/exported/Cut words.wav"
python3 "$(dirname "$0")/check-cut.py" "$WORK/exported/Words.wav" "$WORK/exported/Cut words.wav" 2.6 0.6 1.2
sed -e 's/" were"/" umm"/; s/" on"/" uh"/' "$WORK/words.json" > "$WORK/talk.json"
picture speech-en en 9 "--open=$WORK/song/Song.wav" "--lyrics=$WORK/talk.json" --speech
picture speech-tr tr 9 "--open=$WORK/song/Voice.wav" --speech

# The same words with chords, on paper.
cp -R "$WORK/Saved.gumusay" "$WORK/Sheet.gumusay"
python3 - "$WORK/Sheet.gumusay/project.json" "$WORK/words.json" <<'END'
import json, sys, uuid
new = lambda: str(uuid.uuid4()).upper()
document, heard = json.load(open(sys.argv[1])), json.load(open(sys.argv[2]))
project = document["project"]
project["lyrics"] = [{"id": new(), "words": [{"text": w["text"].strip(), "start": w["start"]} for w in line], "end": line[-1]["end"]} for line in heard["lines"]]
project["chords"] = [{"id": new(), "chord": chord, "start": start} for start, chord in ((0, "Bb"), (1, "F"), (2, "Gm"), (3.2, "Eb"), (4.6, "Bb"), (5.8, "F"), (8, "Eb"), (8.9, "F"), (11, "Gm"), (12.2, "Bb"))]
json.dump(document, open(sys.argv[1], "w"))
END
# Settings with one dash come first, or macOS takes them for files to open.
picture chain-en en 6 -mixer YES "--open=$WORK/song/Drums.wav" "--open=$WORK/song/Bass.wav" "--chain=Full and Bright"
picture folder-en en 9 -mixer YES "--open=$WORK/Sheet.gumusay" --folder=Band
picture folder-tr tr 9 -mixer YES "--open=$WORK/Sheet.gumusay" --folder=Grup --closed
picture low-en en 9 -trackHeight low "--open=$WORK/Sheet.gumusay"
picture high-en en 9 -trackHeight high "--open=$WORK/Sheet.gumusay"
picture sheet-en en 6 "--open=$WORK/Sheet.gumusay" --sheet

# A video with the words: 1920 x 1080, as long as the song.
picture video-en en 9 "--open=$WORK/Sheet.gumusay" --video
picture video-file-en en "$OUT/lyrics.mp4" "--open=$WORK/Sheet.gumusay" "--video=$OUT/lyrics.mp4"
afinfo "$OUT/lyrics.mp4" | grep -E "duration|Data format|bit rate"
qlmanage -t -s 960 -o "$OUT" "$OUT/lyrics.mp4" || true

# That video as a film whose sound is worked on: its pictures follow the
# playhead, and three words go from both. What is written is as much shorter.
picture film-en en 12 "--open=$OUT/lyrics.mp4" --play
picture film-cut-en en "$OUT/film.mp4" "--open=$OUT/lyrics.mp4" "--lyrics=$WORK/words.json" --words=0.2-0.4 --cut "--film=$OUT/film.mp4"
seconds() { afinfo "$1" | sed -n 's/^estimated duration: \([0-9.]*\) sec.*/\1/p'; }
python3 -c "import sys; a, b = map(float, sys.argv[1:]); print('film', a, b); assert 0.5 < a - b < 1.3, 'FAIL: the film was not cut'" "$(seconds "$OUT/lyrics.mp4")" "$(seconds "$OUT/film.mp4")"
qlmanage -t -s 960 -o "$OUT" "$OUT/film.mp4" || true
# Upright and with subtitles.
picture film-look-en en 14 "--open=$OUT/lyrics.mp4" "--lyrics=$WORK/words.json" --film
picture film-tall-en en "$OUT/tall.mp4" "--open=$OUT/lyrics.mp4" "--lyrics=$WORK/words.json" "--film=$OUT/tall.mp4" --film-look=tall,lit
sips -g pixelWidth -g pixelHeight "$OUT/tall.mp4.png" 2>/dev/null || true
qlmanage -t -s 960 -o "$OUT" "$OUT/tall.mp4" || true
sips -g pixelWidth -g pixelHeight "$OUT/tall.mp4.png"

# The knobs of a MIDI controller move the level, the pan and an effect.
picture band-en en 9 --band=pop
picture band-tr tr 9 --band=aksak
# Every player is heard, and together they are not too loud.
for style in pop duyek; do
	picture "banded-$style-tr" tr "$WORK/exported/$style.wav" "--band-now=$style" "--export=$WORK/exported/$style.wav"
	picture "banded-$style-tracks-tr" tr "$WORK/exported/$style/05*.wav" "--band-now=$style" "--export-tracks=$WORK/exported/$style"
	python3 "$(dirname "$0")/check-tracks.py" "$WORK/exported/$style.wav" "$WORK/exported/$style" 5
done
mkdir -p "$WORK/sounds/Loops/Drums" "$WORK/sounds/Loops/Bass" "$WORK/sounds/Effects"
cp "$WORK/song/Drums.wav" "$WORK/sounds/Loops/Drums/Demo drums 120bpm.wav"
cp "$WORK/song/Bass.wav" "$WORK/sounds/Loops/Bass/Demo bass 120 Am.wav"
cp "$WORK/song/Pad.wav" "$WORK/sounds/Effects/Demo pad.wav"
picture sounds-en en 9 "--sounds=$WORK/sounds" "--open=$WORK/song/Pad.wav"
picture sounds-tr tr 6 "--sounds=$WORK/sounds"
# A loop takes the tempo of the song: the bass begins with a number that is one.
picture sound-placed-tr tr "$WORK/Placed.gumusay/project.json" "--sound=$WORK/sounds/Loops/Bass/Demo bass 120 Am.wav" "--save=$WORK/Placed.gumusay"
python3 -c 'import json, sys; clip = json.load(open(sys.argv[1]))["project"]["tracks"][0]["clips"][0]; print(clip); assert clip["tempo"] == 120 and clip["length"] == 16' "$WORK/Placed.gumusay/project.json"
# The empty window, and what each template begins with.
picture start-en en 6
picture start-tr tr 6
for template in song band beat turkish podcast; do
	picture "template-$template-en" en "$WORK/$template.gumusay/project.json" "--template=$template" "--save=$WORK/$template.gumusay" -mixer YES
done
# With a frozen track the song is as loud as before.
picture easy-keys-en en 9 --band-now=pop --typing --easy=triad
picture frozen-en en "$WORK/exported/frozen.wav" --band-now=pop --freeze "--export=$WORK/exported/frozen.wav"
python3 "$(dirname "$0")/check-tracks.py" "$WORK/exported/frozen.wav" "$WORK/exported/pop" 5
# A song that is 6 dB louder than the mix.
python3 - "$WORK/song/Pad.wav" "$WORK/Reference.wav" <<'END'
import array, sys, wave
with wave.open(sys.argv[1]) as old, wave.open(sys.argv[2], "wb") as new:
    assert old.getsampwidth() == 2
    new.setparams(old.getparams())
    samples = array.array("h", old.readframes(old.getnframes()))
    new.writeframes(array.array("h", [max(-32768, min(32767, 2 * sample)) for sample in samples]).tobytes())
END
picture compare-en en 12 "--open=$WORK/song/Pad.wav" "--compare=$WORK/Reference.wav"
picture compare-tr tr 12 "--open=$WORK/song/Drums.wav" "--compare=$WORK/song/Bass.wav"
picture metronome-en en 8 --rhythm=aksak --tempo
picture trainer-en en 8 "--open=$WORK/song/Bass.wav" --trainer
# Notes on staves, drawn by Verovio.
picture score-en en 14 --band-now=pop --score
picture score-tr tr 14 --band-now=aksak --makam=hicaz --score
picture score-file-en en "$WORK/exported/score.pdf" --band-now=pop "--score=$WORK/exported/score.pdf"
cp "$WORK/exported/score.pdf" "$WORK/exported/score.musicxml" "$OUT/"
grep -q "<harmony>" "$OUT/score.musicxml" || { echo "FAIL: no chords above the notes"; FAILED=1; }
# Other programs pack it like this. It has to come back with all its notes.
mkdir -p "$WORK/packed/META-INF"
cp "$OUT/score.musicxml" "$WORK/packed/Skor ığü.xml"
echo '<?xml version="1.0"?><container><rootfiles><rootfile full-path="Skor ığü.xml"/></rootfiles></container>' >"$WORK/packed/META-INF/container.xml"
(cd "$WORK/packed" && zip -q -r "$WORK/Score.mxl" .)
picture score-opened-en en 9 "--open=$WORK/Score.mxl" "--save=$WORK/Score.gumusay"
python3 - "$WORK/Score.gumusay/project.json" "$OUT/score.musicxml" <<'END'
import json, re, sys
project, music = json.load(open(sys.argv[1]))["project"], open(sys.argv[2]).read()
notes = [note for note in re.findall("<note>.*?</note>", music) if "<rest" not in note and '<tie type="stop"/>' not in note]
found = [len(clip["notes"]) for track in project["tracks"] for clip in track["clips"]]
print(found, "notes,", len(notes), "were written;", len(project["chords"]), "chords")
assert sum(found) == len(notes) and len(found) == 5 and project["chords"], "FAIL: the sheet music is not the same"
END

# A loop becomes a song.
picture build-en en 9 --band-now=pop --build=pop
picture built-tr tr "$WORK/Built.gumusay/project.json" --band-now=pop --build-now=pop "--built=$WORK/Built.gumusay"
python3 - "$WORK/Built.gumusay/project.json" <<'END'
import json, sys
project = json.load(open(sys.argv[1]))["project"]
print([(section["name"], section["start"]) for section in project["sections"]], [len(track["clips"]) for track in project["tracks"]])
drums = project["tracks"][0]["clips"]
assert any(note["pitch"] == 49 for clip in drums for note in clip["notes"]), "FAIL: no fill, no cymbal"
assert len(project["sections"]) == 8 and len({len(track["clips"]) for track in project["tracks"]}) > 1, "FAIL: this is not the song"
END

# What was played while nothing was recorded comes back where it was heard.
# One key plays one note again.
defaults delete net.sunnetci.Gumusay easyKeys
picture capture-en en "$WORK/Captured.gumusay/project.json" --band-now=pop --capture "--captured=$WORK/Captured.gumusay"
python3 - "$WORK/Captured.gumusay/project.json" <<'END'
import json, sys
project = json.load(open(sys.argv[1]))["project"]
wanted = [69, 72, 76, 74, 72, 71]
found = [clip for track in project["tracks"] for clip in track["clips"] if [note["pitch"] for note in clip.get("notes", [])] == wanted]
assert len(found) == 1, "FAIL: what was played was not captured"
starts = [note["start"] for note in found[0]["notes"]]
print("captured at", found[0]["start"], "with", len(found[0].get("takes", [])), "takes, notes at", [round(start, 2) for start in starts])
assert all(a < b for a, b in zip(starts, starts[1:])) and 0 <= starts[0] < 4 and starts[-1] - starts[0] < 12, "FAIL: they are in the wrong places"
END

# The song that a newcomer hears first.
picture example-en en 10 --example
picture example-heard-tr tr "$WORK/exported/Example.m4a" --example "--export=$WORK/exported/Example.m4a" --target=streaming
afinfo "$WORK/exported/Example.m4a" | grep -E "Data format|duration"
cp "$WORK/exported/Example.m4a" "$OUT/example.m4a"

# Notes that take over the feel of a recording.
picture feel-en en 8 "--open=$WORK/song/Drums.wav" --band-now=pop --feel

picture knobs-en en 6 "--open=$WORK/Saved.gumusay" --knobs=21=64,22=20,23=127

# All keys on one page. None may call two commands.
picture shortcuts-en en 6 "--open=$WORK/song/Song.wav" --shortcuts
picture shortcuts-tr tr 6 "--open=$WORK/song/Song.wav" --shortcuts "--shortcuts=$WORK/shortcuts.txt"
cat "$WORK/shortcuts.txt"
[ "$(grep -c "⌘" "$WORK/shortcuts.txt")" -gt 40 ] || { echo "FAIL: shortcuts are missing"; FAILED=1; }
# With the report of a crash, as macOS writes it.
mkdir -p "$HOME/Library/Logs/DiagnosticReports"
CRASH="$HOME/Library/Logs/DiagnosticReports/Gumusay-test.ips"
{
	echo "{\"app_name\":\"Gumusay\",\"timestamp\":\"$(date "+%Y-%m-%d %H:%M:%S.00 %z")\",\"app_version\":\"0.1.0\"}"
	echo '{"faultingThread":0,"exception":{"type":"EXC_CRASH","signal":"SIGABRT"},"usedImages":[{"name":"Gumusay"}],"threads":[{"frames":[{"imageIndex":0,"symbol":"an example"}]}]}'
} > "$CRASH"
picture problem-en en 6 "--open=$WORK/song/Song.wav" --problem
rm "$CRASH"
# The window about the app has its texts from the bundle.
for file in Releases/0.93.0.md THIRD_PARTY.md Licenses.txt LICENSE.txt; do
	[ -s "$WORK/Gumusay.app/Contents/Resources/$file" ] || { echo "FAIL: no $file in the app"; FAILED=1; }
done
for page in overview news privacy credits licenses; do picture "about-$page-en" en 6 "--open=$WORK/song/Song.wav" "--about=$page"; done
picture about-tr tr 6 "--open=$WORK/song/Song.wav" --about=overview
picture about-news-tr tr 6 "--open=$WORK/song/Song.wav" --about=news
picture help-en en 6 "--open=$WORK/song/Song.wav" "--help-about=pitch"
picture help-tr tr 6 "--open=$WORK/song/Song.wav" "--help-about=sözler"
! grep "^TWICE" "$WORK/shortcuts.txt" || { echo "FAIL: keys that call two commands"; FAILED=1; }

# Faders that move while the song plays write automation.
picture write-tr tr 7 "--open=$WORK/Saved.gumusay" --play --write

# A track that is turned into audio sounds as before, with its effects, its
# volume and its pan.
cp -R "$WORK/Saved.gumusay" "$WORK/Echo.gumusay"
python3 - "$WORK/Echo.gumusay/project.json" <<'END'
import json, sys, uuid
document = json.load(open(sys.argv[1]))
track = document["project"]["tracks"][0]
track.update(volume=-5, pan=0.4)
track["effects"] = [{"id": str(uuid.uuid4()).upper(), "plugin": f"Gumusay:{name}", "name": name, "state": state, "on": True}
                    for name, state in (("delay", "mix=0.4"), ("compressor", "threshold=-24;ratio=4;gain=3"))]
json.dump(document, open(sys.argv[1], "w"))
END
for name in Before After; do
	option=(); [ $name = Before ] || option=(--bounce)
	picture "bounce-$name-tr" tr "$WORK/exported/$name.wav" "--open=$WORK/Echo.gumusay" ${option[@]+"${option[@]}"} "--export=$WORK/exported/$name.wav"
done
compgen -G "$DATA/Corrected/Drums *.wav" || { echo "FAIL: the track was not turned into audio"; FAILED=1; }
python3 "$(dirname "$0")/check-same.py" "$WORK/exported/Before.wav" "$WORK/exported/After.wav" 60

# The loop of a project alone, and the other formats.
cp -R "$WORK/Saved.gumusay" "$WORK/Looped.gumusay"
python3 - "$WORK/Looped.gumusay/project.json" <<'END'
import json, sys
document = json.load(open(sys.argv[1]))
document["project"]["loop"] = {"start": 2, "end": 6, "on": True}
json.dump(document, open(sys.argv[1], "w"))
END
DETAILS="--details=Night Drive|Demo|First Light|2026|Synth pop"
picture export-ask-en en 6 "--open=$WORK/Looped.gumusay" "$DETAILS" "--cover=$(dirname "$0")/../logo.png" --export
picture exported-details-tr tr "$WORK/exported/Details.m4a" "--open=$WORK/Looped.gumusay" "$DETAILS" "--cover=$(dirname "$0")/../logo.png" "--export=$WORK/exported/Details.m4a"
for word in "Night Drive" "First Light" covr; do grep -aqF "$word" "$WORK/exported/Details.m4a" || { echo "FAIL: the file does not say $word"; FAILED=1; }; done
afinfo "$WORK/exported/Details.m4a" | grep -E "Data format|duration"
# Three rounds of the loop: at 50, 75 and 100 percent.
picture trained-tr tr 40 "--open=$WORK/Looped.gumusay" --train
for name in All.wav Loop.wav Loop.cd.wav Loop.flac; do
	option=(); [ $name = All.wav ] || option=(--loop-only)
	[ $name != Loop.cd.wav ] || option+=(--format=cd)
	picture "exported-$name-tr" tr "$WORK/exported/$name" "--open=$WORK/Looped.gumusay" ${option[@]+"${option[@]}"} "--export=$WORK/exported/$name"
	afinfo "$WORK/exported/$name" | grep -E "Data format|duration"
done
afinfo "$WORK/exported/Loop.cd.wav" | grep -E "Data format.*44100 Hz.*(16-bit|Int16)" || { echo "FAIL: this is not for a CD"; FAILED=1; }
python3 "$(dirname "$0")/check-same.py" "$WORK/exported/All.wav" "$WORK/exported/Loop.wav" 100 --part=2,6
afconvert -f WAVE -d LEI24 "$WORK/exported/Loop.flac" "$WORK/exported/Unpacked.wav"
python3 "$(dirname "$0")/check-same.py" "$WORK/exported/Loop.wav" "$WORK/exported/Unpacked.wav" 100

# Slower to practise: exports have the speed of the song, unless they are to
# have the other one.
picture practice-en en "$WORK/exported/Normal.wav" "--open=$WORK/Looped.gumusay" --practice=0.75 "--export=$WORK/exported/Normal.wav"
python3 "$(dirname "$0")/check-same.py" "$WORK/exported/All.wav" "$WORK/exported/Normal.wav" 100
picture practice-slow-tr tr "$WORK/exported/Slow.wav" "--open=$WORK/song/Pad.wav" --practice=0.75 --slowed "--export=$WORK/exported/Slow.wav"
python3 "$(dirname "$0")/check-stretch.py" "$WORK/exported/Slow.wav" 0.75 0

# The pad makes room for the drums, also in the files of the single tracks.
python3 - "$WORK/Looped.gumusay/project.json" <<'END'
import json, sys, uuid
document = json.load(open(sys.argv[1]))
drums, _, pad = document["project"]["tracks"]
pad["effects"] = [{"id": str(uuid.uuid4()).upper(), "plugin": "Gumusay:ducker", "name": "Ducker", "state": "threshold=-40;range=-30", "on": True, "key": drums["id"]}]
json.dump(document, open(sys.argv[1], "w"))
END
picture ducked-tr tr "$WORK/exported/Ducked.wav" "--open=$WORK/Looped.gumusay" "--export=$WORK/exported/Ducked.wav"
picture ducked-tracks-tr tr "$WORK/exported/DuckedTracks/03*.wav" "--open=$WORK/Looped.gumusay" "--export-tracks=$WORK/exported/DuckedTracks"
python3 "$(dirname "$0")/check-tracks.py" "$WORK/exported/Ducked.wav" "$WORK/exported/DuckedTracks"
if python3 "$(dirname "$0")/check-same.py" "$WORK/exported/All.wav" "$WORK/exported/Ducked.wav" 30 2>/dev/null; then echo "FAIL: nothing got quieter"; FAILED=1; fi
for name in Song.wav Song.m4a; do
	picture "exported-${name#*.}-en" en "$WORK/exported/$name" "--open=$WORK/song/Song.wav" "--export=$WORK/exported/$name" --target=loud
	afinfo "$WORK/exported/$name" | grep -E "Data format|duration|bit rate"
done
SONG=("--open=$WORK/song/Drums.wav" "--open=$WORK/song/Bass.wav" "--open=$WORK/song/Pad.wav")
forget
"$APP" "${SONG[@]}" "--export=$WORK/exported/Mix.wav" &
for _ in $(seq 60); do [ -e "$WORK/exported/Mix.wav" ] && break; sleep 1; done
sleep 2
kill $! && wait $! || true
picture tempo-heard-tr tr 8 "--open=$WORK/song/Song.wav"
picture tempo-ask-en en 8 "--open=$WORK/song/Song.wav" --listen
picture chords-en en 9 "--open=$WORK/song/Song.wav" --chords
picture follow-ask-en en 9 "--open=$WORK/song/Live.wav" --listen
picture followed-en en 9 "--open=$WORK/song/Live.wav" --follow
picture stretch-ask-en en 6 "--open=$WORK/song/Song.wav" --stretch
picture stretched-tr tr "$WORK/exported/Stretched.wav" "--open=$WORK/song/Pad.wav" --stretch=1.25,2 "--export=$WORK/exported/Stretched.wav"
python3 "$(dirname "$0")/check-stretch.py" "$WORK/exported/Stretched.wav" 1.25 2
# Saved with the original sound only, and in a format of its own.
picture stretched-en en "$WORK/Stretched.gumusay/project.json" "--open=$WORK/song/Song.wav" --stretch=0.8,-3 "--save=$WORK/Stretched.gumusay"
grep -q '"format" : 3' "$WORK/Stretched.gumusay/project.json" || { echo "FAIL: the format of a project with a stretched clip"; FAILED=1; }
[ "$(ls "$WORK/Stretched.gumusay/Audio" | wc -l)" -eq 1 ] || { echo "FAIL: more than the original was saved"; FAILED=1; }
picture tune-ask-en en 9 "--open=$WORK/song/Voice.wav" --tune
picture tuned-tr tr "$WORK/exported/Tuned.wav" "--open=$WORK/song/Voice.wav" --tune=now "--export=$WORK/exported/Tuned.wav"
python3 "$(dirname "$0")/check-tune.py" "$WORK/exported/Tuned.wav"
picture noise-ask-en en 8 "--open=$WORK/song/Noisy.wav" --noise
picture noise-tr tr "$WORK/exported/Quiet.wav" "--open=$WORK/song/Noisy.wav" --noise=now "--export=$WORK/exported/Quiet.wav"
python3 "$(dirname "$0")/check-noise.py" "$WORK/song/Noisy.wav" "$WORK/exported/Quiet.wav"
picture tone-ask-en en 9 "--open=$WORK/song/Song.wav" "--tone=$WORK/song/Voice.wav"
picture tone-tr tr "$WORK/exported/Tone.wav" "--open=$WORK/song/Song.wav" "--tone-now=$WORK/song/Voice.wav" "--export=$WORK/exported/Tone.wav"
python3 "$(dirname "$0")/check-tone.py" "$WORK/song/Song.wav" "$WORK/exported/Tone.wav" "$WORK/song/Voice.wav"
picture silence-ask-en en 8 "--open=$WORK/song/Noisy.wav" --silence
picture silence-tr tr "$WORK/exported/Cut.wav" "--open=$WORK/song/Noisy.wav" --silence=now "--export=$WORK/exported/Cut.wav"
python3 "$(dirname "$0")/check-noise.py" "$WORK/song/Noisy.wav" "$WORK/exported/Cut.wav"
picture melody-en en 12 "--open=$WORK/song/Voice.wav" --melody
picture even-ask-en en 8 "--open=$WORK/song/Uneven.wav" --even
picture even-tr tr "$WORK/exported/Even.wav" "--open=$WORK/song/Uneven.wav" --even=now "--export=$WORK/exported/Even.wav"
python3 "$(dirname "$0")/check-even.py" "$WORK/song/Uneven.wav" "$WORK/exported/Even.wav"
picture beatbox-ask-en en 9 "--open=$WORK/song/Beatbox.wav" --beatbox
picture beatbox-en en 9 "--open=$WORK/song/Beatbox.wav" --beatbox=now "--save=$WORK/Beatbox.gumusay"
python3 "$(dirname "$0")/check-beatbox.py" "$WORK/Beatbox.gumusay/project.json"
for name in Forwards Backwards; do
	option=(); [ $name = Forwards ] || option=(--reverse)
	picture "$name-tr" tr "$WORK/exported/$name.wav" "--open=$WORK/song/Pad.wav" ${option[@]+"${option[@]}"} "--export=$WORK/exported/$name.wav"
done
python3 "$(dirname "$0")/check-same.py" "$WORK/exported/Forwards.wav" "$WORK/exported/Backwards.wav" 15 --reversed
picture harmony-ask-tr tr 9 "--open=$WORK/song/Voice.wav" --harmony
picture rhythm-tr tr 9 --rhythm=aksak
picture harmony-en en "$WORK/exported/Voices/03*.wav" "--open=$WORK/song/Voice.wav" --harmony=now "--export-tracks=$WORK/exported/Voices"
ls "$WORK/exported/Voices"
python3 "$(dirname "$0")/check-tune.py" "$WORK/exported/Voices/"02*.wav 2
python3 "$(dirname "$0")/check-tune.py" "$WORK/exported/Voices/"03*.wav -2
picture timing-ask-en en 9 "--open=$WORK/song/Loose.wav" --timing
picture timed-tr tr "$WORK/exported/Timed.wav" "--open=$WORK/song/Loose.wav" --timing=now "--export=$WORK/exported/Timed.wav"
python3 "$(dirname "$0")/check-timing.py" "$WORK/exported/Timed.wav"
picture split-tr tr 6 "--open=$WORK/song/Song.wav" --split
picture split-en en 6 "--open=$WORK/song/Song.wav" --split
"$WORK/Gumusay.app/Contents/Helpers/GumusayAI.app/Contents/MacOS/gumusay-ai" separate --model htdemucs_6s \
	--models "$DATA/Models" --download --output "$WORK/out" "$WORK/song/Song.wav" | tail -n 1
picture stems-en en "$DATA/Stems/Song */vocals.wav" "--open=$WORK/song/Song.wav" --split=htdemucs_6s
picture part-ask-en en 6 "--open=$WORK/song/Pad.wav" --part
picture song-ask-en en 6 --song
picture assistant-ask-tr tr 6 "--open=$WORK/song/Pad.wav" --ask
picture part-again-en en 6 "--open=$WORK/song/Bass.wav" "--open=$WORK/song/Pad.wav" --again
picture notes-ask-en en 6 "--open=$WORK/song/Pad.wav" --notes
"$WORK/Gumusay.app/Contents/Helpers/GumusayAI.app/Contents/MacOS/gumusay-ai" notes \
	--models "$DATA/Models" --download --output "$WORK/pad.pitch" "$WORK/song/Pad.wav" | tail -n 1
picture heard-en en "$HOME/Library/Caches/Gumusay/Notes/*.pitch" "--open=$WORK/song/Pad.wav" --notes
picture exported-tracks-en en "$WORK/exported/Tracks/03*.wav" "${SONG[@]}" "--export-tracks=$WORK/exported/Tracks"
python3 "$(dirname "$0")/check-tracks.py" "$WORK/exported/Mix.wav" "$WORK/exported/Tracks"
rm -rf "$WORK"

[ -z "$FAILED" ]
