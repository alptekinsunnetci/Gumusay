# Sourced: a Mac with a Retina screen, the app from the release and the tools.
W="$HOME/film-work"; mkdir -p "$W" "$OUT"; F="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
APP="$W/Gumusay.app"
clang -fobjc-arc -framework Cocoa -undefined dynamic_lookup -o "$W/display" "$F/display.m" & swiftc -O -swift-version 5 -parse-as-library -o /dev/null /dev/null 2>/dev/null & swiftc -O -swift-version 5 -o "$W/film" "$F/film.swift" & 
curl -sSL -o "$W/g.dmg" https://github.com/alptekinsunnetci/Gumusay/releases/download/v1.0.0/Gumusay-1.0.0.dmg
wait
ls "$W/film" "$W/display" || exit 1
hdiutil attach -nobrowse -readonly -mountpoint "$W/m" "$W/g.dmg" >/dev/null; ditto "$W/m/Gumusay.app" "$APP"; hdiutil detach "$W/m" >/dev/null
for data in "$HOME/Library" /Library; do for c in "net.sunnetci.Gumusay:0" "/bin/bash:1" "$W/film:1"; do for s in Microphone ScreenCapture Accessibility PostEvent; do
	sudo sqlite3 "$data/Application Support/com.apple.TCC/TCC.db" "insert or replace into access (service, client, client_type, auth_value, auth_reason, auth_version, indirect_object_identifier) values ('kTCCService$s', '${c%:*}', ${c##*:}, 2, 3, 1, 'UNUSED')" 2>&1 | grep -v readonly
done; done; done
defaults write com.apple.dock autohide -bool true; defaults write NSGlobalDomain AppleInterfaceStyle Dark; defaults write com.apple.menuextra.clock IsAnalog -bool true
killall Dock
"$W/display" ${SCREEN:-1440 810} > "$W/display.log" 2>&1 & sleep 5; cat "$W/display.log"
caffeinate -dimsu &
osascript -e 'tell application "System Events" to tell appearance preferences to set dark mode to true' || true
# app <option>...: opens the app in Turkish and waits for its window
app() { pkill -x Gumusay; sleep 1; rm -rf "$HOME/Library/Application Support/Gumusay/Recovery"; open -a "$APP" --args -AppleLanguages "(tr)" -AppleLocale tr_TR "$@"; sleep 7; }
# scene <name>: plays <name>.txt
scene() { "$W/film" "$F/scenes/$1.txt" "$OUT/$1.mov" "$OUT/$1.log"; local s=$?; screencapture -x "$OUT/$1-end.png"; return $s; }
