#!/usr/bin/env bash
# Builds Mac Cleaner.app (Release, arm64, hardened runtime, ad-hoc signed) into build/.
# For distribution, sign with a Developer ID identity and notarize (Documentation/Toolchain.md).
set -euo pipefail
source "$(dirname "$0")/env.sh"
cd "$ROOT"
CONFIG="${1:-Release}"
xcodebuild -project ClearSpace.xcodeproj -scheme ClearSpace -configuration "$CONFIG" \
  -derivedDataPath build/DerivedData build | grep -E "error:|warning:|BUILD" || true
APP="build/DerivedData/Build/Products/$CONFIG/Mac Cleaner.app"
test -d "$APP" || { echo "Build failed"; exit 1; }
rm -rf "build/Mac Cleaner.app"
cp -R "$APP" "build/Mac Cleaner.app"
codesign --verify --deep --strict "build/Mac Cleaner.app" && echo "Built build/Mac Cleaner.app"
