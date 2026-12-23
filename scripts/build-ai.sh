#!/usr/bin/env bash
# Copyright (c) 2026 Alptekin Sünnetci
# SPDX-License-Identifier: AGPL-3.0-only
#
# Builds the AI service into build/ai: GumusayAI.app, which goes into
# Gumusay.app, and the licenses of the software in it. Needs Xcode 26.4 or
# later (Swift 6.3); the first time it downloads MLX and demucs-mlx-swift.

set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

WORK="$PWD/build/ai-build"
# xcodebuild and not swift build: it compiles the Metal shaders of MLX.
(cd ai && xcodebuild -scheme GumusayAI -configuration Release \
	-destination 'platform=macOS,arch=arm64' -derivedDataPath "$WORK" \
	-skipPackagePluginValidation -onlyUsePackageVersionsFromResolvedFile MTL_IGNORE_WARNINGS=YES -quiet build)

APP=build/ai/GumusayAI.app
PRODUCTS="$WORK/Build/Products/Release"
rm -rf build/ai
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$PRODUCTS/gumusay-ai" "$APP/Contents/MacOS/"
strip -x "$APP/Contents/MacOS/gumusay-ai"
cp -R "$PRODUCTS/mlx-swift_Cmlx.bundle" "$APP/Contents/Resources/" # the shaders
cp resources/AI-Info.plist "$APP/Contents/Info.plist"
plutil -lint "$APP/Contents/Info.plist"
python3 scripts/collect-licenses.py ai "$WORK/SourcePackages/checkouts" build/ai/Licenses.txt
xattr -cr "$APP"
codesign --force --sign - --timestamp=none "$APP"
codesign --verify --deep --strict "$APP"
du -sh "$APP"
