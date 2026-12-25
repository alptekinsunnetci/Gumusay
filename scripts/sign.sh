#!/usr/bin/env bash
# Copyright (c) 2026 Alptekin Sünnetci
# SPDX-License-Identifier: AGPL-3.0-only
#
# Signs an app or a disk image with the hardened runtime of macOS.
#
#   bash scripts/sign.sh <app or disk image> [<entitlements>]
#
# SIGN_IDENTITY names a certificate in the keychain, such as "Developer ID
# Application: …". Without it the signature is ad hoc: it shows damage, but
# not who made the app.

set -euo pipefail
IDENTITY="${SIGN_IDENTITY:--}"
options=(--force --sign "$IDENTITY")
if [ "$IDENTITY" = - ]; then options+=(--timestamp=none); else options+=(--timestamp); fi
if [ -d "$1" ]; then options+=(--options runtime); fi
if [ $# -gt 1 ]; then options+=(--entitlements "$2"); fi
codesign "${options[@]}" "$1"
codesign --verify --strict "$1"
if [ -d "$1" ]; then
	codesign --display --verbose "$1" 2>&1 | grep -q "flags=.*runtime" || { echo "$1 has no hardened runtime" >&2; exit 1; }
fi
