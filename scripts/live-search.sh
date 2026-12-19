#!/usr/bin/env bash
# Real searches through the app's sources (Tests/JournalCoreTests/LiveSearchTests.swift):
# prints the hits the search box would show per query ("LIVE ..."), and fails when an
# expected hit isn't among them, or when no search ran at all. Needs the network; not part
# of check.sh. Run after changing a lookup source or how results are ranked. Ends with the
# benchmark ("BENCH"): how often the meant item is first / shown, and every miss.
set -uo pipefail
cd "$(dirname "$0")/.."
trap scripts/forget-builds.sh EXIT  # builds register as more copies of mull
xcodegen generate --quiet || exit 1
LOG=$(mktemp)
TEST_RUNNER_MULL_LIVE=1 xcodebuild -project Mull.xcodeproj -scheme Mull \
  -destination 'platform=macOS,arch=arm64' CODE_SIGNING_ALLOWED=NO CODE_SIGN_IDENTITY=- \
  test -only-testing:JournalCoreTests/LiveSearchTests \
  -only-testing:JournalCoreTests/SearchBenchmark > "$LOG" 2>&1
STATUS=$?
grep -E "^LIVE |^BENCH |Expectation failed|error:|TEST (SUCCEEDED|FAILED)" "$LOG" | sed "s|$PWD/||"
if ! grep -q "^LIVE " "$LOG"; then
  echo "no live search ran (is MULL_LIVE reaching the test runner?)"
  STATUS=1
fi
rm -f "$LOG"
exit $STATUS
