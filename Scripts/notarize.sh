#!/usr/bin/env bash
# Submits a zip or disk image for notarization and waits for Apple's answer.
#   NOTARY_PROFILE=<profile> Scripts/notarize.sh <file>
#   NOTARY_PROFILE    a notarytool keychain profile (xcrun notarytool store-credentials NAME ...)
#   NOTARY_KEYCHAIN   optional; the keychain holding that profile, when it is not the default one
set -euo pipefail
source "$(dirname "$0")/env.sh"
FILE="${1:?Usage: Scripts/notarize.sh <file>}"
credentials=(--keychain-profile "${NOTARY_PROFILE:?Set NOTARY_PROFILE}")
if [ -n "${NOTARY_KEYCHAIN:-}" ]; then credentials+=(--keychain "$NOTARY_KEYCHAIN"); fi

SUBMISSION=$(xcrun notarytool submit "$FILE" "${credentials[@]}" --wait --output-format json)
STATUS=$(plutil -extract status raw -o - - <<<"$SUBMISSION")
if [ "$STATUS" != "Accepted" ]; then
  xcrun notarytool log "$(plutil -extract id raw -o - - <<<"$SUBMISSION")" "${credentials[@]}" >&2 || true
  echo "Notarization status: $STATUS" >&2
  exit 1
fi
