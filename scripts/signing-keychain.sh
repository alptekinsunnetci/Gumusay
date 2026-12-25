#!/usr/bin/env bash
# Copyright (c) 2026 Alptekin Sünnetci
# SPDX-License-Identifier: AGPL-3.0-only
#
# Puts the certificate of the build into a keychain of its own, for the time
# of the build, and prints the name of the certificate.
#
#   CERTIFICATE=<.p12 in Base64> CERTIFICATE_PASSWORD=… bash scripts/signing-keychain.sh <folder>

set -euo pipefail
umask 077
KEYCHAIN="$1/signing.keychain-db"
PASSWORD="$(uuidgen)"
printf '%s' "$CERTIFICATE" | base64 --decode >"$1/certificate.p12"
trap 'rm -f "$1/certificate.p12"' EXIT
security create-keychain -p "$PASSWORD" "$KEYCHAIN"
security set-keychain-settings -lut 7200 "$KEYCHAIN"
security unlock-keychain -p "$PASSWORD" "$KEYCHAIN"
security import "$1/certificate.p12" -k "$KEYCHAIN" -P "$CERTIFICATE_PASSWORD" -T /usr/bin/codesign >&2
security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$PASSWORD" "$KEYCHAIN" >/dev/null
# codesign looks only in the keychains of this list.
security list-keychains -d user -s "$KEYCHAIN" $(security list-keychains -d user | tr -d '"')
name="$(security find-identity -p codesigning "$KEYCHAIN" | sed -n 's/^ *1) [0-9A-F]* "\(.*\)".*$/\1/p' | head -1)"
[ -n "$name" ] || { echo "there is no certificate for signing in it" >&2; exit 1; }
echo "$name"
