#!/usr/bin/env bash
# Copyright (c) 2026 Alptekin Sünnetci
# SPDX-License-Identifier: AGPL-3.0-only
#
# Builds the C++ engine into build/engine: libGumusayEngine.a, its test
# program and the licenses of the software in it. The first time it downloads
# Tracktion Engine and JUCE. Needs CMake and Ninja (brew install cmake ninja).

set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

cmake -S engine -B build/engine-build -G Ninja -DCMAKE_BUILD_TYPE=Release \
	-DCMAKE_OSX_DEPLOYMENT_TARGET=15.0 -DCMAKE_OSX_ARCHITECTURES=arm64
cmake --build build/engine-build --target GumusayEngine engine_test TestGain_VST3 TestCrash_VST3
mkdir -p build/engine
python3 scripts/collect-licenses.py engine build/engine-build/_deps build/engine/Licenses.txt
cp build/engine-build/libGumusayEngine.a build/engine-build/engine_test build/engine/
rm -rf build/engine/test-plugins
cp -R build/engine-build/test-plugins build/engine/
