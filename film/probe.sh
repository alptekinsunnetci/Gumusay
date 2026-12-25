#!/usr/bin/env bash
set -uxo pipefail
OUT="$1"; mkdir -p "$OUT"; W="$(mktemp -d)"
sysctl -n hw.ncpu hw.memsize machdep.cpu.brand_string
system_profiler SPDisplaysDataType SPAudioDataType
brew install -q displayplacer switchaudio-osx ffmpeg 2>&1 | tail -3
brew install -q --cask blackhole-2ch 2>&1 | tail -3
sudo killall coreaudiod; sleep 3
SwitchAudioSource -a
SwitchAudioSource -t output -s "BlackHole 2ch"; SwitchAudioSource -t input -s "BlackHole 2ch"
displayplacer list
for data in "$HOME/Library" /Library; do
  for c in "net.sunnetci.Gumusay:0" "/bin/bash:1" "/usr/sbin/screencapture:1" "$(which ffmpeg):1" "$(realpath "$(which ffmpeg)"):1"; do for s in kTCCServiceMicrophone kTCCServiceScreenCapture; do
  sudo sqlite3 "$data/Application Support/com.apple.TCC/TCC.db" "insert or replace into access (service, client, client_type, auth_value, auth_reason, auth_version, indirect_object_identifier) values ('$s', '${c%:*}', ${c##*:}, 2, 3, 1, 'UNUSED')"
  done; done
done
curl -sSL -o "$W/g.dmg" https://github.com/alptekinsunnetci/Gumusay/releases/download/v1.0.0/Gumusay-1.0.0.dmg
hdiutil attach -nobrowse -readonly -mountpoint "$W/m" "$W/g.dmg" >/dev/null; ditto "$W/m/Gumusay.app" "$W/Gumusay.app"
id=$(displayplacer list | sed -n 's/^Persistent screen id: //p' | head -1)
for r in 1920x1080 1680x1050 1440x900 1280x800 1280x720; do displayplacer "id:$id res:$r" && echo "RES OK $r" && break; done
sleep 2
defaults write com.apple.dock autohide -bool true; killall Dock
"$W/Gumusay.app/Contents/MacOS/Gumusay" -AppleLanguages "(tr)" --example --play & 
sleep 9
screencapture -x "$OUT/still.png"
screencapture -v -V 10 -g -x "$OUT/sc.mov"; ls -la "$OUT"
ffmpeg -hide_banner -f avfoundation -list_devices true -i ""
s=$(ffmpeg -hide_banner -f avfoundation -list_devices true -i "" 2>&1 | sed -n 's/.*\[\([0-9]*\)\] Capture screen 0.*/\1/p')
timeout 60 ffmpeg -hide_banner -y -f avfoundation -framerate 30 -capture_cursor 1 -pixel_format uyvy422 -thread_queue_size 1024 -i "$s:BlackHole 2ch" -t 10 -c:v libx264 -preset ultrafast -crf 14 -c:a pcm_s16le "$OUT/ff.mkv"
top -l 2 -n 8 | tail -12
for f in "$OUT"/sc.mov "$OUT"/ff.mkv; do ffprobe -hide_banner "$f"; ffmpeg -hide_banner -i "$f" -af volumedetect -vf mpdecimate -fps_mode vfr -f null - 2>&1 | grep -E "frame=|volume"; done
exit 0
