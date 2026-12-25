#!/usr/bin/env bash
set -uxo pipefail
OUT="$PWD/$1"; . "$(dirname "$0")/setup.sh"
system_profiler SPDisplaysDataType | grep -A3 Resol
app
scene probe
cat "$OUT/probe.log"
brew install -q ffmpeg 2>&1 | tail -1
ffmpeg -hide_banner -i "$OUT/probe.mov" -af volumedetect -vf mpdecimate -fps_mode vfr -f null - 2>&1 | grep -E "Stream|frame=|_volume"
exit 0
