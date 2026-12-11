#!/usr/bin/env bash
# Builds Winnow.app (Release, arm64, hardened runtime, ad-hoc signed) into build/.
# For distribution, sign with a Developer ID identity and notarize (Documentation/Toolchain.md).
set -euo pipefail
source "$(dirname "$0")/env.sh"
cd "$ROOT"
CONFIG="${1:-Release}"
xcodebuild -project Winnow.xcodeproj -scheme Winnow -configuration "$CONFIG" \
  -derivedDataPath build/DerivedData build | grep -E "error:|warning:|BUILD" || true
APP="build/DerivedData/Build/Products/$CONFIG/Winnow.app"
test -d "$APP" || { echo "Build failed"; exit 1; }
rm -rf "build/Winnow.app"
cp -R "$APP" "build/Winnow.app"
codesign --verify --deep --strict "build/Winnow.app" && echo "Built build/Winnow.app"
