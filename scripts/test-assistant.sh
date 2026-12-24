#!/usr/bin/env bash
# Copyright (c) 2026 Alptekin Sünnetci
# SPDX-License-Identifier: AGPL-3.0-only
#
# Lets the language model of the assistant take an exam: it gets the requests
# in AssistantExamTests as the app would send them, and most of its answers
# have to be right. Then the app is asked something in its window, and does it.
# Downloads the model (2.3 GB). It types into the app, so it only runs on a
# GitHub runner.
#
#   bash scripts/test-assistant.sh <GumusayAI.app> <disk image of the app> <folder for pictures>

set -euo pipefail
[ -n "${CI:-}" ] || { echo "This test types into the app. It only runs with CI=1."; exit 1; }
AI="$PWD/$1/Contents/MacOS/gumusay-ai"
IMAGE="$2"
OUT="$PWD/$3"
cd "$(dirname "${BASH_SOURCE[0]}")/.."
DATA="$HOME/Library/Application Support/Gumusay"
WORK="$(mktemp -d)"
mkdir -p "$OUT" "$WORK/mount"
fail() { echo "FAIL: $1"; exit 1; }
# The display would go to sleep during the exam.
caffeinate -dimsu -w $$ &
photo() { for _ in 1 2 3 4 5; do screencapture -x "$OUT/$1.png" && return; caffeinate -u -t 2; done; }

echo "==> what a model may write"
swiftc -o "$WORK/test-forms" ai/Sources/ACEStep/Forms.swift scripts/test-forms/main.swift
"$WORK/test-forms"

echo "==> the questions"
ASSISTANT_QUESTIONS="$WORK/questions.json" swift test --package-path app --filter AssistantExamTests/testQuestions 2>&1 | tail -n 2
if "$AI" answer --models "$WORK/none" --output "$WORK/answers.json" "$WORK/questions.json" >"$WORK/log"; then fail "it went on without a model"; fi
grep '"failed"' "$WORK/log"

echo "==> the answers"
time "$AI" answer --models "$DATA/Models" --download --output "$WORK/answers.json" "$WORK/questions.json" >"$WORK/log" || { tail -n 1 "$WORK/log"; fail "no answers"; }
cp "$WORK/answers.json" "$OUT/"
ASSISTANT_ANSWERS="$WORK/answers.json" swift test --package-path app --skip-build --filter AssistantExamTests/testAnswers 2>&1 | tee "$WORK/exam" | grep -vE '^\[|^Build|started|passed' || true
grep -c RESULT "$WORK/exam" >/dev/null || fail "no results"
! grep -q 'error:' "$WORK/exam" || fail "too many wrong answers"

echo "==> in the app"
hdiutil attach -nobrowse -readonly -mountpoint "$WORK/mount" "$IMAGE" >/dev/null
ditto "$WORK/mount/Gumusay.app" "$WORK/Gumusay.app"
hdiutil detach "$WORK/mount" >/dev/null
python3 scripts/make-demo.py "$WORK/song" --project
swiftc -o "$WORK/ui" scripts/ui-events.swift
PROJECT="$WORK/song/Demo.gumusay/project.json"

# ask <picture> <language> <request> <what is saved then, in Python>
ask() {
	open -a "$WORK/Gumusay.app" "$WORK/song/Demo.gumusay" --args -AppleLanguages "($2)" "--ask=$3"
	# The service comes, and has gone when the answer is there.
	for _ in $(seq 60); do pgrep -x gumusay-ai >/dev/null && break; sleep 0.5; done
	for _ in $(seq 240); do pgrep -x gumusay-ai >/dev/null || break; sleep 1; done
	sleep 2
	photo "$1"
	"$WORK/ui" key 36
	sleep 2
	photo "$1-done"
	"$WORK/ui" key 1 command
	sleep 2
	python3 - "$PROJECT" "$4" <<'END' || fail "$3"
import json, sys
tracks = {t["name"]: t for t in json.load(open(sys.argv[1]))["project"]["tracks"]}
said = {name: (t["volume"], round(t["pan"], 2), t["mute"], [e["plugin"] for e in t["effects"]]) for name, t in tracks.items()}
print("     ", said)
assert eval(sys.argv[2])
END
	pkill -x Gumusay
	sleep 1
	rm -rf "$DATA/Recovery"
}
ask assistant-tr tr "Bass kanalını 3 dB kıs, Drums kanalına kompresör ekle" "tracks['Bass']['volume'] == -6 and [e['plugin'] for e in tracks['Drums']['effects']] == ['Gumusay:compressor']"
ask assistant-en en "mute everything except the pad and put the pad in a big hall" "tracks['Bass']['mute'] and tracks['Drums']['mute'] and not tracks['Pad']['mute'] and tracks['Pad']['effects'][0]['plugin'] == 'Gumusay:reverb'"
echo "PASS"
