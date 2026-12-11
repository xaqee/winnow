#!/usr/bin/env bash
# Runs a Debug build against a generated demo home, so nothing real is scanned or trashed.
#   Scripts/demo.sh            interactive demo
#   Scripts/demo.sh snapshots  scripted walkthrough that writes window snapshots to build/snapshots
#   Scripts/demo.sh snapshots 880x600   the same walkthrough at a given window content size
set -euo pipefail
source "$(dirname "$0")/env.sh"
cd "$ROOT"
DEMO="${CLEARSPACE_DEMO_HOME:-${TMPDIR:-/tmp}/ClearSpaceDemo}"
swift Scripts/make-demo-home.swift "$DEMO"
xcodebuild -project ClearSpace.xcodeproj -scheme ClearSpace -configuration Debug \
  -derivedDataPath build/DerivedData build | grep -E "error:|BUILD" || true
BIN="build/DerivedData/Build/Products/Debug/Mac Cleaner.app/Contents/MacOS/Mac Cleaner"
if [ "${1:-}" = "snapshots" ]; then
  rm -rf build/snapshots
  "$BIN" -ClearSpaceDemoHome "$DEMO" -ClearSpaceSnapshotDir "$ROOT/build/snapshots" ${2:+-ClearSpaceSnapshotSize "$2"} \
    ${CLEARSPACE_DRAW_VIEWS:+-ClearSpaceSnapshotDrawViews YES}
  echo "Snapshots in build/snapshots"
else
  "$BIN" -ClearSpaceDemoHome "$DEMO"
fi
