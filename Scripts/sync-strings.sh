#!/usr/bin/env bash
# Collects every localizable string from the app and the engine modules into
# App/Resources/Localizable.xcstrings, so translators work in one String Catalog.
# Engine strings use String(localized:) and resolve against the app's catalog at runtime.
set -euo pipefail
source "$(dirname "$0")/env.sh"
cd "$ROOT"
Scripts/build.sh Debug >/dev/null
DATA=$(find build/DerivedData/Build/Intermediates.noindex/ClearSpace.build -name "*.stringsdata" -path "*arm64*")
# Package targets don't emit per-file strings during an Xcode build, so parse their sources directly.
ENGINE_DATA="build/strings/engine"
rm -rf "$ENGINE_DATA"
mkdir -p "$ENGINE_DATA"
find Packages/ClearSpaceKit/Sources -name "*.swift" -not -path "*/clearspace-similarity-eval/*" -print0 \
  | xargs -0 xcrun xcstringstool extract --modern-localizable-strings --output-directory "$ENGINE_DATA"
args=()
for file in $DATA $(find "$ENGINE_DATA" -name "*.stringsdata"); do args+=(--stringsdata "$file"); done
xcrun xcstringstool sync App/Resources/Localizable.xcstrings "${args[@]}"
echo "Strings in catalog: $(xcrun xcstringstool print App/Resources/Localizable.xcstrings | grep -c '^')"
