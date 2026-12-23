#!/usr/bin/env bash
# Copyright (c) 2026 Alptekin Sünnetci
# SPDX-License-Identifier: AGPL-3.0-only
#
#   bash scripts/make-dmg.sh <app> <disk image>

set -euo pipefail
STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
ditto "$1" "$STAGE/Gumusay.app"
ln -s /Applications "$STAGE/Applications"
# hdiutil sometimes finds the volume busy; try again then.
for attempt in 1 2 3 4 5; do
	if hdiutil create -volname "Gümüşay" -srcfolder "$STAGE" -ov -format UDZO "$2" >/dev/null; then
		echo "==> $2 ($(du -h "$2" | cut -f1 | tr -d ' '))"
		exit 0
	fi
	sleep "$attempt"
done
exit 1
