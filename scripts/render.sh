#!/usr/bin/env bash
# Renders screens offscreen for checking by eye: scripts/render.sh [--iphone] [--lang fr] [test ...]
# (tests in Tests/MullTests/RenderTests.swift; no test name renders them all).
# --iphone renders on the iPhone simulator (the iphone* tests); without it, on the Mac.
# --lang renders in that language (as if the app's language were set to it in Settings).
# Prints one "RENDER <path>" line per PNG.
set -uo pipefail
cd "$(dirname "$0")/.."
DEST=(-destination 'platform=macOS,arch=arm64')
if [ "${1:-}" = "--iphone" ]; then
  shift
  DEST=(-destination "platform=iOS Simulator,id=$(scripts/sim.sh)")
fi
LANG_ARGS=()
if [ "${1:-}" = "--lang" ]; then
  # The region is the language code in capitals: right for fr and de (FR, DE).
  LANG_ARGS=(-testLanguage "$2" -testRegion "$(echo "$2" | tr a-z A-Z)")
  shift 2
fi
xcodegen generate --quiet
trap scripts/forget-builds.sh EXIT  # builds register as more copies of mull
ONLY=()
for test in "$@"; do ONLY+=("-only-testing:MullTests/RenderTests/$test()"); done
[ ${#ONLY[@]} -eq 0 ] && ONLY=("-only-testing:MullTests/RenderTests")
TEST_RUNNER_MULL_RENDER=1 xcodebuild -project Mull.xcodeproj -scheme Mull \
  "${DEST[@]}" ${LANG_ARGS[@]+"${LANG_ARGS[@]}"} CODE_SIGNING_ALLOWED=NO CODE_SIGN_IDENTITY=- \
  test "${ONLY[@]}" 2>&1 | grep -E "^RENDER |POPOVER ERROR|error:|recorded an issue|TEST FAILED" \
  | grep -v -E "remoteObjectProxy|Process Instance Registry" | sed "s|$PWD/||"
