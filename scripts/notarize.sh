#!/usr/bin/env bash
# Copyright (c) 2026 Alptekin Sünnetci
# SPDX-License-Identifier: AGPL-3.0-only
#
# Lets Apple check a signed app or disk image, and attaches the ticket, so
# that it opens without the internet too.
#
#   bash scripts/notarize.sh <app or disk image>
#
# Does nothing without NOTARY_KEY, the file with the key of App Store Connect;
# NOTARY_KEY_ID and NOTARY_ISSUER_ID belong to it. The answer of Apple is in
# build/notarization.json. See docs/SIGNING.md.

set -euo pipefail
if [ -z "${NOTARY_KEY:-}" ]; then
	echo "==> not notarized: there is no NOTARY_KEY"
	exit 0
fi
key=(--key "$NOTARY_KEY" --key-id "$NOTARY_KEY_ID" --issuer "$NOTARY_ISSUER_ID")
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
FILE="$1"
if [ -d "$1" ]; then
	FILE="$WORK/$(basename "$1").zip"
	ditto -c -k --keepParent "$1" "$FILE"
fi
echo "==> Apple checks $(basename "$FILE")"
xcrun notarytool submit "$FILE" "${key[@]}" --wait --timeout 40m --output-format json >"$WORK/answer.json" || true
cat "$WORK/answer.json"
value() { python3 -c 'import json, sys; print(json.load(open(sys.argv[1])).get(sys.argv[2], ""))' "$WORK/answer.json" "$1"; }
[ -z "$(value id)" ] || xcrun notarytool log "$(value id)" "${key[@]}" "$WORK/log.json" || true
if [ "$(value status)" != Accepted ]; then
	[ ! -f "$WORK/log.json" ] || cat "$WORK/log.json"
	echo "Apple did not notarize $(basename "$FILE")" >&2
	exit 1
fi
[ ! -f "$WORK/log.json" ] || cp "$WORK/log.json" build/notarization.json
xcrun stapler staple "$1"
xcrun stapler validate "$1"
