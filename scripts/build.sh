#!/usr/bin/env bash
# Copyright (c) 2026 Alptekin Sünnetci
# SPDX-License-Identifier: AGPL-3.0-only
#
# Builds build/Gumusay.app (ad-hoc signed) and build/Gumusay-<version>.dmg.
# Needs an Apple silicon Mac with Xcode 26 or its Command Line Tools.
#
#   bash scripts/build.sh [--debug] [--skip-dmg]

set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

CONFIG=release
DMG=1
for option in "$@"; do
	case "$option" in
	--debug) CONFIG=debug ;;
	--skip-dmg) DMG=0 ;;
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
swift build -c "$CONFIG" --package-path app --product Gumusay
BIN="$(swift build -c "$CONFIG" --package-path app --show-bin-path)"

echo "==> $APP"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN/Gumusay" "$APP/Contents/MacOS/"
sed -e "s/__VERSION__/$VERSION/" -e "s/__BUILD__/$BUILD/" resources/Info.plist >"$APP/Contents/Info.plist"
cp -R resources/AppIcon.icns resources/Logo.png resources/en.lproj resources/tr.lproj "$APP/Contents/Resources/"
cp LICENSE "$APP/Contents/Resources/LICENSE.txt"
cp THIRD_PARTY.md "$APP/Contents/Resources/"
plutil -lint "$APP/Contents/Info.plist" "$APP"/Contents/Resources/*.lproj/*.strings
xattr -cr "$APP"
codesign --force --sign - --timestamp=none "$APP"
codesign --verify --deep --strict "$APP"

if [ "$DMG" = 1 ]; then
	bash scripts/make-dmg.sh "$APP" "build/Gumusay-$VERSION.dmg"
fi
