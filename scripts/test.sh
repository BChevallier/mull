#!/usr/bin/env bash
# Runs only the given test suites or tests, much faster than check.sh:
#   scripts/test.sh JournalCoreTests/EpisodeTests [JournalCoreTests/StatsTests ...]
#   scripts/test.sh JournalCoreTests            (a whole target)
# Prints compiler errors and failed expectations, then TEST SUCCEEDED / TEST FAILED.
# A name that matches no test fails ("no tests ran"), so a typo can't pass.
set -uo pipefail
cd "$(dirname "$0")/.."
[ $# -gt 0 ] || { echo "usage: scripts/test.sh <Target>[/<Suite>[/<test>]] ..."; exit 2; }
xcodegen generate --quiet || exit 1
trap scripts/forget-builds.sh EXIT  # builds register as more copies of mull
ONLY=()
for name in "$@"; do ONLY+=("-only-testing:$name"); done
LOG=$(mktemp)
xcodebuild -project Mull.xcodeproj -scheme Mull -destination 'platform=macOS,arch=arm64' \
  CODE_SIGNING_ALLOWED=NO CODE_SIGN_IDENTITY=- test "${ONLY[@]}" > "$LOG" 2>&1
STATUS=$?
grep -E "error:|recorded an issue|TEST (SUCCEEDED|FAILED)" "$LOG" | sed "s|$PWD/||" | awk '!s[$0]++'
if ! grep -qE "Test run with [1-9]|Executed [1-9][0-9]* test" "$LOG"; then
  echo "no tests ran: check the names ($*)"
  STATUS=1
fi
rm -f "$LOG"
exit $STATUS
