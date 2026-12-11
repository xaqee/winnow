#!/usr/bin/env bash
# Runs a Debug build against a generated demo home, so nothing real is scanned or trashed.
#   Scripts/demo.sh            interactive demo
#   Scripts/demo.sh snapshots  scripted walkthrough that writes window snapshots to build/snapshots
#   Scripts/demo.sh snapshots 880x600   the same walkthrough at a given window content size
set -euo pipefail
source "$(dirname "$0")/env.sh"
cd "$ROOT"
DEMO="${WINNOW_DEMO_HOME:-${TMPDIR:-/tmp}/WinnowDemo}"
swift Scripts/make-demo-home.swift "$DEMO"
xcodebuild -project Winnow.xcodeproj -scheme Winnow -configuration Debug \
  -derivedDataPath build/DerivedData build | grep -E "error:|BUILD" || true
BIN="build/DerivedData/Build/Products/Debug/Winnow.app/Contents/MacOS/Winnow"
if [ "${1:-}" = "snapshots" ]; then
  rm -rf build/snapshots
  "$BIN" -WinnowDemoHome "$DEMO" -WinnowSnapshotDir "$ROOT/build/snapshots" ${2:+-WinnowSnapshotSize "$2"} \
    ${WINNOW_DRAW_VIEWS:+-WinnowSnapshotDrawViews YES}
  echo "Snapshots in build/snapshots"
else
  "$BIN" -WinnowDemoHome "$DEMO"
fi
