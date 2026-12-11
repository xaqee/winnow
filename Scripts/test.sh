#!/usr/bin/env bash
# Runs the engine test suite. Destructive tests run only inside generated fixture folders.
set -euo pipefail
source "$(dirname "$0")/env.sh"
cd "$ROOT/Packages/ClearSpaceKit"
swift test "$@"
