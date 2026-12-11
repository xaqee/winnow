#!/usr/bin/env bash
# Regenerates ClearSpace.xcodeproj from project.yml (requires XcodeGen: brew install xcodegen).
set -euo pipefail
source "$(dirname "$0")/env.sh"
cd "$ROOT"
xcodegen generate
