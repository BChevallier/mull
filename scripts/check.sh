#!/usr/bin/env bash
# One command: is the code OK? Used by agents, the pre-push hook and the Stop hook.
# Quiet when it passes; on a failure it prints the first errors and the full log's path.
set -uo pipefail
cd "$(dirname "$0")/.."

# The pre-push hook lives in the repo; switch it on in a fresh clone.
[ "$(git config core.hooksPath)" = scripts/hooks ] || git config core.hooksPath scripts/hooks

for tool in xcodegen xcodebuild python3 swift; do
  command -v "$tool" >/dev/null \
    || { echo "check.sh: $tool not found$([ "$tool" = xcodegen ] && echo ': brew install xcodegen')"; exit 1; }
done

# A log per run: two checks at once (a publish's fresh clone, a hook) must not share one.
LOG="$(mktemp "${TMPDIR:-/tmp}/mull-check.XXXXXX")"
XCB=(xcodebuild -project Mull.xcodeproj -scheme Mull -quiet
  CODE_SIGNING_ALLOWED=NO CODE_SIGN_IDENTITY=-)
MAC=(-destination 'platform=macOS,arch=arm64')

# Builds register as more copies of mull: forget them on the way out, passed or failed.
trap scripts/forget-builds.sh EXIT

# Runs one step, its output into the log. On failure: the errors, then stop.
step() {
  local name="$1"; shift
  echo "== $name"
  echo "== $name" >> "$LOG"
  if ! "$@" >> "$LOG" 2>&1; then
    echo "FAILED: $name"
    # Compiler errors and failed tests; system log noise (linkd) is dropped.
    grep -E "error:|Expectation failed|recorded an issue|failed after|FAILED|warning: .*\[" "$LOG" \
      | grep -v -E "remoteObjectProxy|Process Instance Registry|exit code 0 but produced" \
      | sed "s|$PWD/||" | awk '!seen[$0]++' | head -20
    if grep -q "Failing tests:" "$LOG"; then
      sed -n '/Failing tests:/,/^[^[:space:]]/p' "$LOG" | grep -E "^(Failing|[[:space:]])"
      echo "Details: xcodebuild ... test -only-testing:<Target>/<Suite>/<test> (without -quiet)"
    fi
    echo "Full log: $LOG"
    exit 1
  fi
}

# iCloud (when the repo sat in ~/Desktop) made "Name 2.swift" copies that break the build.
duplicates() {
  local found
  found=$(find . -name "* 2.*" -not -path "./.git/*" -not -path "./build/*")
  [ -z "$found" ] || { echo "error: duplicate files (iCloud?): $found"; return 1; }
}

step "duplicates" duplicates
step "project" xcodegen generate --quiet
step "store fixture" python3 scripts/check-store-fixture.py
step "entitlements" python3 scripts/check-entitlements.py
step "privacy" python3 scripts/check-privacy.py
# The public privacy policy and imprint match their Markdown (docs/privacy.md, docs/imprint.md).
step "site" python3 scripts/build-site.py --check
step "listing" python3 scripts/check-listing.py
# App, Safari extension and manifest.json show the same version (scripts/check-version.py).
step "version" python3 scripts/check-version.py
# The two-repository tooling (push guard, publish): only the private repository has it.
[ -f scripts/tests/two-repos.sh ] && step "two repos" scripts/tests/two-repos.sh
step "format" swift format lint --strict --recursive Sources Tests
step "build macOS" "${XCB[@]}" "${MAC[@]}" build
step "strings" python3 scripts/check-strings.py
# Runs the app's startup work on a small journal with recorded web replies, then exits
# (Sources/App/LaunchCheck.swift): catches a missing framework or a crash at startup.
REPLIES="$PWD/Tests/JournalCoreTests/Fixtures"
APP="$("${XCB[@]}" "${MAC[@]}" -showBuildSettings 2>/dev/null \
  | awk -F' = ' '/ BUILT_PRODUCTS_DIR /{print $2; exit}')/Mull.app"
# The privacy manifests really sit in each bundle, and the category in the Info.plist.
step "privacy in build" python3 scripts/check-privacy.py --built "$APP"
step "launch macOS" env MULL_LAUNCH_CHECK=1 MULL_LAUNCH_REPLIES="$REPLIES" "$APP/Contents/MacOS/mull"
step "build iOS" "${XCB[@]}" -destination 'generic/platform=iOS Simulator' build
# The same launch check on the iPhone simulator: install, start, and wait for it to exit.
launch_iphone() {
  local sim app
  sim=$(scripts/sim.sh) || return 1
  local ios=("${XCB[@]}" -destination "platform=iOS Simulator,id=$sim")
  "${ios[@]}" build || return 1
  app="$("${ios[@]}" -showBuildSettings 2>/dev/null \
    | awk -F' = ' '/ BUILT_PRODUCTS_DIR /{print $2; exit}')/Mull.app"
  xcrun simctl install "$sim" "$app" || return 1
  SIMCTL_CHILD_MULL_LAUNCH_CHECK=1 SIMCTL_CHILD_MULL_LAUNCH_REPLIES="$REPLIES" xcrun simctl launch --console-pty \
    --terminate-running-process "$sim" "$(scripts/bundle-id.sh)"
}
step "launch iPhone" launch_iphone
step "tests" "${XCB[@]}" "${MAC[@]}" test
echo "ALL CHECKS PASSED"
