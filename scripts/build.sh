#!/usr/bin/env bash
# Copyright (c) 2026 Alptekin Sünnetci
# SPDX-License-Identifier: AGPL-3.0-only
#
# Builds build/Gumusay.app and build/Gumusay-<version>.dmg.
# Needs an Apple silicon Mac with Xcode 26, CMake and Ninja.
#
#   bash scripts/build.sh [--debug] [--skip-dmg] [--app-only]
#
# The app is signed as scripts/sign.sh says, and notarized if there is a key
# for that (scripts/notarize.sh).
#
# --app-only uses the engine and the AI service that are already in
# build/engine and build/ai.

set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

CONFIG=release
DMG=1
PARTS=1
for option in "$@"; do
	case "$option" in
	--debug) CONFIG=debug ;;
	--skip-dmg) DMG=0 ;;
	--app-only) PARTS=0 ;;
	*)
		echo "unknown option: $option" >&2
		exit 1
		;;
	esac
done
[ "$(uname -sm)" = "Darwin arm64" ] || { echo "Gümüşay builds on Apple silicon Macs only" >&2; exit 1; }

VERSION="$(tr -d '[:space:]' <VERSION)"
BUILD="$(git rev-list --count HEAD 2>/dev/null || echo 1)"
APP=build/Gumusay.app
echo "==> Gümüşay $VERSION ($BUILD), $CONFIG"

python3 scripts/check-strings.py
python3 scripts/check-presets.py
if [ "$PARTS" = 1 ]; then
	bash scripts/build-engine.sh
	bash scripts/build-ai.sh
fi
bash scripts/fetch-engraver.sh
# SwiftPM does not notice a new engine: link again.
rm -f app/.build/*/"$CONFIG"/Gumusay
swift build -c "$CONFIG" --package-path app --product Gumusay
BIN="$(swift build -c "$CONFIG" --package-path app --show-bin-path)"

# See app/Package.swift. Without this, plug-ins made with JUCE crash.
SHOWN="$(xcrun dyld_info -exports "$BIN/Gumusay" | grep -c "0x" || true)"
[ "$SHOWN" -eq 0 ] || { echo "The app exports $SHOWN symbols"; exit 1; }

echo "==> $APP"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$APP/Contents/Helpers"
cp "$BIN/Gumusay" "$APP/Contents/MacOS/"
cp -R build/ai/GumusayAI.app "$APP/Contents/Helpers/"
sed -e "s/__VERSION__/$VERSION/" -e "s/__BUILD__/$BUILD/" resources/Info.plist >"$APP/Contents/Info.plist"
cp -R resources/AppIcon.icns resources/Logo.png resources/en.lproj resources/tr.lproj "$APP/Contents/Resources/"
mkdir "$APP/Contents/Resources/Score"
cp resources/Score.html build/score/verovio.js "$APP/Contents/Resources/Score/"
cp LICENSE "$APP/Contents/Resources/LICENSE.txt"
cp THIRD_PARTY.md README.md README.tr.md "$APP/Contents/Resources/" # the help is README
python3 scripts/collect-licenses.py copied LICENSES build/Licenses-copied.txt
cat build/engine/Licenses.txt build/ai/Licenses.txt build/Licenses-copied.txt >"$APP/Contents/Resources/Licenses.txt"
mkdir "$APP/Contents/Resources/Releases"
cp docs/releases/*.md "$APP/Contents/Resources/Releases/" # what's new, in the window about the app
plutil -lint "$APP/Contents/Info.plist" "$APP"/Contents/Resources/*.lproj/*.strings
xattr -cr "$APP"
bash scripts/sign.sh "$APP/Contents/Helpers/GumusayAI.app"
bash scripts/sign.sh "$APP" resources/Gumusay.entitlements
codesign --verify --deep --strict "$APP"

if [ "$DMG" = 1 ]; then
	rm -f build/notarization.json
	# First the app: an update from within the app takes it out of the image.
	bash scripts/notarize.sh "$APP"
	bash scripts/make-dmg.sh "$APP" "build/Gumusay-$VERSION.dmg"
	if [ "${SIGN_IDENTITY:--}" != - ]; then bash scripts/sign.sh "build/Gumusay-$VERSION.dmg"; fi
	bash scripts/notarize.sh "build/Gumusay-$VERSION.dmg"
fi
