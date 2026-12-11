#!/usr/bin/env bash
# Builds a Developer ID signed, notarized and stapled Mac Cleaner.app plus a zip for download.
# Nothing here runs without your own credentials:
#   CLEARSPACE_BUNDLE_ID   optional; defaults to the project's identifier (com.example placeholders are refused)
#   DEVELOPMENT_TEAM       your Apple team ID
#   SIGN_IDENTITY          e.g. "Developer ID Application: Your Name (TEAMID)"
#   NOTARY_PROFILE         a notarytool keychain profile (xcrun notarytool store-credentials NAME ...)
set -euo pipefail
source "$(dirname "$0")/env.sh"
cd "$ROOT"
CLEARSPACE_BUNDLE_ID="${CLEARSPACE_BUNDLE_ID:-com.clean.my.mac.storage.cleaner}"

missing=()
for name in CLEARSPACE_BUNDLE_ID DEVELOPMENT_TEAM SIGN_IDENTITY NOTARY_PROFILE; do
  [ -n "${!name:-}" ] || missing+=("$name")
done
if [ ${#missing[@]} -gt 0 ]; then
  echo "Missing: ${missing[*]}. See the comment at the top of Scripts/release.sh." >&2
  exit 1
fi
case "$CLEARSPACE_BUNDLE_ID" in
  com.example.*) echo "CLEARSPACE_BUNDLE_ID is still the placeholder. Choose the real identifier first." >&2; exit 1 ;;
esac
security find-identity -v -p codesigning | grep -qF "$SIGN_IDENTITY" || { echo "Signing identity not in the keychain: $SIGN_IDENTITY" >&2; exit 1; }

OUT="build/release"
rm -rf "$OUT"
mkdir -p "$OUT"
Scripts/test.sh

xcodebuild -project ClearSpace.xcodeproj -scheme ClearSpace -configuration Release -derivedDataPath build/DerivedData \
  -archivePath "$OUT/ClearSpace.xcarchive" archive \
  CLEARSPACE_BUNDLE_ID="$CLEARSPACE_BUNDLE_ID" DEVELOPMENT_TEAM="$DEVELOPMENT_TEAM" \
  CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY="$SIGN_IDENTITY" OTHER_CODE_SIGN_FLAGS="--timestamp" | grep -E "error:|ARCHIVE" || true
test -d "$OUT/ClearSpace.xcarchive" || { echo "Archive failed" >&2; exit 1; }

cat > "$OUT/ExportOptions.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>method</key><string>developer-id</string>
  <key>teamID</key><string>$DEVELOPMENT_TEAM</string>
  <key>signingStyle</key><string>manual</string>
  <key>signingCertificate</key><string>$SIGN_IDENTITY</string>
</dict></plist>
PLIST
xcodebuild -exportArchive -archivePath "$OUT/ClearSpace.xcarchive" -exportOptionsPlist "$OUT/ExportOptions.plist" -exportPath "$OUT" | grep -E "error:|EXPORT" || true
APP="$OUT/Mac Cleaner.app"
test -d "$APP" || { echo "Export failed" >&2; exit 1; }
codesign --verify --deep --strict --verbose=2 "$APP"
# Notarization requires the hardened runtime and refuses debugging entitlements; check before uploading.
codesign -dv "$APP" 2>&1 | grep -qE "flags=0x[0-9a-f]+\([^)]*runtime" || { echo "Hardened runtime is not on" >&2; exit 1; }
if codesign -d --entitlements - --xml "$APP" 2>/dev/null | grep -q "get-task-allow"; then
  echo "The exported app still carries get-task-allow" >&2
  exit 1
fi

ditto -c -k --keepParent "$APP" "$OUT/MacCleaner-notarize.zip"
SUBMISSION=$(xcrun notarytool submit "$OUT/MacCleaner-notarize.zip" --keychain-profile "$NOTARY_PROFILE" --wait --output-format json)
STATUS=$(plutil -extract status raw -o - - <<<"$SUBMISSION")
if [ "$STATUS" != "Accepted" ]; then
  xcrun notarytool log "$(plutil -extract id raw -o - - <<<"$SUBMISSION")" --keychain-profile "$NOTARY_PROFILE" >&2 || true
  echo "Notarization status: $STATUS" >&2
  exit 1
fi
xcrun stapler staple "$APP"
spctl --assess --type execute --verbose=2 "$APP"
rm "$OUT/MacCleaner-notarize.zip"
VERSION=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" "$APP/Contents/Info.plist")
ditto -c -k --keepParent "$APP" "$OUT/MacCleaner-$VERSION.zip"
shasum -a 256 "$OUT/MacCleaner-$VERSION.zip"
echo "Notarized and stapled: $APP and $OUT/MacCleaner-$VERSION.zip"
