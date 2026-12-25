#!/usr/bin/env bash
# shoot.sh <folder> <scene>...
set -uo pipefail
OUT="$PWD/$1"; shift; . "$(dirname "$0")/setup.sh"
DATA="$HOME/Library/Application Support/Gumusay"; AI="$APP/Contents/Helpers/GumusayAI.app/Contents/MacOS/gumusay-ai"
SONG=(--band-now=pop --build-now=pop); bad=0
example() { "$APP/Contents/MacOS/Gumusay" -AppleLanguages "(tr)" --example "--export=$W/Kaydım.wav" & local p=$!; for _ in $(seq 60); do [ -s "$W/Kaydım.wav" ] && break; sleep 1; done; sleep 3; kill $p; wait $p; ls -la "$W"; rm -rf "$DATA/Recovery"; }
for s in "$@"; do
	case $s in
	band) app ;;
	makam) app --band-now=aksak ;;
	beat|build) app --band-now=pop ;;
	edit|mixer|export) app "${SONG[@]}" ;;
	assistant) echo '{"questions":[{"prompt":"Say OK.","forms":["{\"none\":\"\"}"]}]}' > "$W/q.json"; "$AI" answer --models "$DATA/Models" --download --output "$W/a.json" "$W/q.json" | tail -n 1; app "${SONG[@]}" ;;
	stems) example; ffmpeg -v error -y -i "$W/Kaydım.wav" -t 8 "$W/short.wav" 2>/dev/null || cp "$W/Kaydım.wav" "$W/short.wav"
		"$AI" separate --model htdemucs_6s --models "$DATA/Models" --download --output "$W/out" "$W/short.wav" | tail -n 1; defaults write net.sunnetci.Gumusay stemModel htdemucs_6s; app "--open=$W/Kaydım.wav" ;;
	esac
	scene $s || { bad=1; echo "FAIL: scene $s"; }
done
exit $bad
