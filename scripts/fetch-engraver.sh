#!/usr/bin/env bash
# Copyright (c) 2026 Alptekin Sünnetci
# SPDX-License-Identifier: AGPL-3.0-only
#
# Puts Verovio, which draws sheet music, into build/score/verovio.js. It is the
# program of the package that the project publishes; other bytes are refused.

set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

VERSION=6.5.0
SHA256=47c1d295933a4997390146efc1d6a846f5fab916e88af70b8c2d2b559df23ee9
OUT=build/score
[ "$(cat $OUT/version 2>/dev/null)" = "$SHA256" ] && exit 0

echo "==> Verovio $VERSION"
rm -rf $OUT
mkdir -p $OUT
curl -sSfL --retry 5 --retry-all-errors -o $OUT/verovio.tgz "https://registry.npmjs.org/verovio/-/verovio-$VERSION.tgz"
echo "$SHA256  $OUT/verovio.tgz" | shasum -a 256 -c -
tar -xzf $OUT/verovio.tgz -C $OUT package/dist/verovio-toolkit-wasm.js
mv $OUT/package/dist/verovio-toolkit-wasm.js $OUT/verovio.js
rm -r $OUT/package $OUT/verovio.tgz
echo $SHA256 >$OUT/version
