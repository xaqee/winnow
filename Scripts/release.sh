#!/usr/bin/env bash
# Builds a Developer ID signed, notarized and stapled Winnow.app plus a zip and a disk image for download.
# Nothing here runs without your own credentials:
#   WINNOW_BUNDLE_ID       optional; defaults to the project's identifier (com.example placeholders are refused)
#   DEVELOPMENT_TEAM       your Apple team ID
#   SIGN_IDENTITY          e.g. "Developer ID Application: Your Name (TEAMID)"
#   NOTARY_PROFILE         a notarytool keychain profile (xcrun notarytool store-credentials NAME ...)
#   NOTARY_KEYCHAIN        optional; the keychain holding that profile, when it is not the default one
#   SKIP_TESTS             optional; set when the tests already ran elsewhere (the Release workflow runs them in parallel)
set -euo pipefail
source "$(dirname "$0")/env.sh"
cd "$ROOT"
WINNOW_BUNDLE_ID="${WINNOW_BUNDLE_ID:-com.xaqee.winnow}"

missing=()
for name in WINNOW_BUNDLE_ID DEVELOPMENT_TEAM SIGN_IDENTITY NOTARY_PROFILE; do
  [ -n "${!name:-}" ] || missing+=("$name")
done
if [ ${#missing[@]} -gt 0 ]; then
  echo "Missing: ${missing[*]}. See the comment at the top of Scripts/release.sh." >&2
  exit 1
fi
case "$WINNOW_BUNDLE_ID" in
  com.example.*) echo "WINNOW_BUNDLE_ID is still the placeholder. Choose the real identifier first." >&2; exit 1 ;;
esac
security find-identity -v -p codesigning | grep -qF "$SIGN_IDENTITY" || { echo "Signing identity not in the keychain: $SIGN_IDENTITY" >&2; exit 1; }

OUT="build/release"
rm -rf "$OUT"
mkdir -p "$OUT"
[ -n "${SKIP_TESTS:-}" ] || Scripts/test.sh

xcodebuild -project Winnow.xcodeproj -scheme Winnow -configuration Release -derivedDataPath build/DerivedData \
  -archivePath "$OUT/Winnow.xcarchive" archive \
  WINNOW_BUNDLE_ID="$WINNOW_BUNDLE_ID" DEVELOPMENT_TEAM="$DEVELOPMENT_TEAM" \
  CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY="$SIGN_IDENTITY" OTHER_CODE_SIGN_FLAGS="--timestamp" | grep -E "error:|ARCHIVE" || true
test -d "$OUT/Winnow.xcarchive" || { echo "Archive failed" >&2; exit 1; }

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
xcodebuild -exportArchive -archivePath "$OUT/Winnow.xcarchive" -exportOptionsPlist "$OUT/ExportOptions.plist" -exportPath "$OUT" | grep -E "error:|EXPORT" || true
APP="$OUT/Winnow.app"
test -d "$APP" || { echo "Export failed" >&2; exit 1; }
codesign --verify --deep --strict --verbose=2 "$APP"
# Notarization requires the hardened runtime and refuses debugging entitlements; check before uploading.
codesign -dv "$APP" 2>&1 | grep -qE "flags=0x[0-9a-f]+\([^)]*runtime" || { echo "Hardened runtime is not on" >&2; exit 1; }
if codesign -d --entitlements - --xml "$APP" 2>/dev/null | grep -q "get-task-allow"; then
  echo "The exported app still carries get-task-allow" >&2
  exit 1
fi

ditto -c -k --keepParent "$APP" "$OUT/Winnow-notarize.zip"
Scripts/notarize.sh "$OUT/Winnow-notarize.zip"
xcrun stapler staple "$APP"
spctl --assess --type execute --verbose=2 "$APP"
rm "$OUT/Winnow-notarize.zip"
VERSION=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" "$APP/Contents/Info.plist")
ditto -c -k --keepParent "$APP" "$OUT/Winnow-$VERSION.zip"
SIGN_IDENTITY="$SIGN_IDENTITY" NOTARY_PROFILE="$NOTARY_PROFILE" Scripts/make-dmg.sh "$APP" "$OUT/Winnow-$VERSION.dmg"
shasum -a 256 "$OUT/Winnow-$VERSION.zip" "$OUT/Winnow-$VERSION.dmg"
echo "Notarized and stapled: $APP, $OUT/Winnow-$VERSION.zip and $OUT/Winnow-$VERSION.dmg"
