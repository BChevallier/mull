#!/usr/bin/env bash
# Walks through the iPhone app on the simulator (Tests/MullUITests/UITour.swift) and
# saves a screenshot plus the accessibility tree per step. Prints "TOUR <png>" per step and
# "TOUR MISSING <thing>" when something it tried to tap wasn't there.
# The tour types and logs into the simulator's journal; it's put back afterwards.
# --search runs only the search step: real queries typed into the add field, one screenshot each.
set -uo pipefail
cd "$(dirname "$0")/.."
ONLY=()
if [ "${1:-}" = "--search" ]; then
  shift
  ONLY=(-only-testing:MullUITests/UITour/testSearchTour)
fi
OUT="${1:-${TMPDIR:-/tmp}/mull-tour}"
rm -rf "$OUT" && mkdir -p "$OUT"
SIM=$(scripts/sim.sh)
# The app's data folder on the simulator; empty when mull isn't installed there yet. Never fall
# back to a bare "/Library/Application Support": restore() deletes and rewrites $STORE.
CONTAINER="$(xcrun simctl get_app_container "$SIM" "$(scripts/bundle-id.sh)" data 2>/dev/null || true)"
STORE=""
[ -n "$CONTAINER" ] && STORE="$CONTAINER/Library/Application Support"
KEEP=$(mktemp -d)
[ -n "$STORE" ] && [ -d "$STORE" ] && cp -R "$STORE/." "$KEEP/"
restore() {
  xcrun simctl terminate "$SIM" "$(scripts/bundle-id.sh)" >/dev/null 2>&1
  [ -n "$STORE" ] && [ -d "$STORE" ] && rm -rf "$STORE" && mkdir -p "$STORE" && cp -R "$KEEP/." "$STORE/"
  rm -rf "$KEEP"
  scripts/forget-builds.sh  # builds register as more copies of mull
}
trap restore EXIT
xcodegen generate --quiet
TEST_RUNNER_TOUR_DIR="$OUT" xcodebuild -project Mull.xcodeproj -scheme UITour \
  -destination "platform=iOS Simulator,id=$SIM" CODE_SIGNING_ALLOWED=NO CODE_SIGN_IDENTITY=- \
  test ${ONLY[@]+"${ONLY[@]}"} 2>&1 | grep -E "TOUR |error:|failed|TEST (SUCC|FAIL)" | grep -v "^Test Case"
