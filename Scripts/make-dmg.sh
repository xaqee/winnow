#!/usr/bin/env bash
# Packages Winnow.app as a compressed disk image with an Applications shortcut to drag it onto.
#   Scripts/make-dmg.sh <Winnow.app> <output.dmg>
# With SIGN_IDENTITY set (a "Developer ID Application" identity) the disk image is signed; with NOTARY_PROFILE
# as well it is notarized and stapled (see Scripts/notarize.sh). Without them it is unsigned, for testing only.
set -euo pipefail
source "$(dirname "$0")/env.sh"
APP="${1:?Usage: Scripts/make-dmg.sh <Winnow.app> <output.dmg>}"
DMG="${2:?Usage: Scripts/make-dmg.sh <Winnow.app> <output.dmg>}"
test -d "$APP" || { echo "No app at $APP" >&2; exit 1; }

STAGE=$(mktemp -d)
trap 'rm -rf "$STAGE"' EXIT
ditto "$APP" "$STAGE/$(basename "$APP")"
ln -s /Applications "$STAGE/Applications"
mkdir -p "$(dirname "$DMG")"
# macOS 27 replaces `hdiutil create` with `diskutil image`; earlier systems only have hdiutil.
if diskutil image create from --help > /dev/null 2>&1; then
  create=(diskutil image create from --format ULMO --volumeName Winnow "$STAGE" "$DMG")
else
  create=(hdiutil create -volname Winnow -srcfolder "$STAGE" -fs HFS+ -format ULMO "$DMG")
fi
# Disk image tools sometimes report "Resource busy" on CI machines; trying again clears it.
for attempt in 1 2 3; do
  rm -f "$DMG"
  if "${create[@]}" > /dev/null; then break; fi
  [ "$attempt" -lt 3 ] || { echo "Could not create $DMG" >&2; exit 1; }
  sleep 5
done

if [ -n "${SIGN_IDENTITY:-}" ]; then
  codesign --sign "$SIGN_IDENTITY" --timestamp "$DMG"
  if [ -n "${NOTARY_PROFILE:-}" ]; then
    "$(dirname "$0")/notarize.sh" "$DMG"
    xcrun stapler staple "$DMG"
    spctl --assess --type open --context context:primary-signature --verbose=2 "$DMG"
  fi
fi
echo "Created $DMG"
