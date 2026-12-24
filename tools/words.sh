AI=build/ai/GumusayAI.app/Contents/MacOS/gumusay-ai; M="$RUNNER_TEMP/models"; D="$RUNNER_TEMP/data"; mkdir -p "$D" out
git clone -q --depth 1 https://github.com/f90/jamendolyrics.git "$D/jamendolyrics"
python3 - "$D/jamendolyrics/JamendoLyrics.csv" > songs <<'P'
import csv,sys
n={}
for r in csv.DictReader(open(sys.argv[1],encoding="utf8")):
    l=r["Language"];n[l]=n.get(l,0)+1
    if n[l]<=(8 if l=="English" else 3): print(l[:2].lower(),r["Filepath"],sep="|")
P
for kind in mix voice; do mkdir -p out/$kind/{en,ge,fr,sp}; done
while IFS='|' read -r lang file; do b="${file%.mp3}"; s=$(find "$D" -name "$file" | head -1)
  a=$SECONDS; "$AI" words --models "$M" --download --output "out/mix/$lang/$b.json" "$s" </dev/null | grep -v '"listening"\|"downloading"' ; c=$SECONDS
  "$AI" separate --model htdemucs --models "$M" --download --output "$RUNNER_TEMP/st/$b" "$s" </dev/null | tail -1 | cut -c1-120; e=$SECONDS
  "$AI" words --models "$M" --output "out/voice/$lang/$b.json" "$RUNNER_TEMP/st/$b/vocals.wav" </dev/null | tail -1
  echo "measure: $b: words $((c-a)) s, voice $((e-c)) s, words $((SECONDS-e)) s, language $(python3 -c 'import json,sys;print(*[json.load(open(f))["language"] for f in sys.argv[1:]])' "out/mix/$lang/$b.json" "out/voice/$lang/$b.json")"
done < songs
for kind in mix voice; do for l in en ge fr sp; do echo "measure: == $kind $l"; python3 tools/score.py out/$kind/$l "$D" | sed 's/^/measure: /'; done; done
