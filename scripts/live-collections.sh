#!/usr/bin/env bash
# The collection benchmark (Tests/JournalCoreTests/CollectionBenchmark.swift): builds every
# collection in Fixtures/collection-benchmark.json from the live sources and scores it against
# what a reasonable person expects. Prints one "COLL" line per collection, naming what's missing
# or extra, then the score. Needs the network; not part of check.sh. Run after changing a
# collection rule. `scripts/live-collections.sh zweig` runs only the cases whose query has it.
set -uo pipefail
cd "$(dirname "$0")/.."
trap scripts/forget-builds.sh EXIT  # builds register as more copies of mull
xcodegen generate --quiet || exit 1
LOG=$(mktemp)
TEST_RUNNER_MULL_LIVE=1 TEST_RUNNER_MULL_ONLY="${1:-}" xcodebuild -project Mull.xcodeproj \
  -scheme Mull -destination 'platform=macOS,arch=arm64' CODE_SIGNING_ALLOWED=NO \
  CODE_SIGN_IDENTITY=- test -only-testing:JournalCoreTests/CollectionBenchmark > "$LOG" 2>&1
STATUS=$?
grep -E "^COLL |error:|TEST (SUCCEEDED|FAILED)" "$LOG" | sed "s|$PWD/||"
grep -q "^COLL " "$LOG" || { echo "no collection ran (is MULL_LIVE reaching the test runner?)"; STATUS=1; }
rm -f "$LOG"
exit $STATUS
