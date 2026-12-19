#!/usr/bin/env bash
# Builds the Mac app, installs it as /Applications/Mull.app and reopens it, so what's on screen
# is the latest code and there is only ever one mull on the Mac. Run it after every UI change,
# before saying it's done. Opens the real journal (not the test store).
# Signed with the team from Config/Team.xcconfig: the journal lives in that team's App Group.
set -euo pipefail
cd "$(dirname "$0")/.."
[ -f Config/Team.xcconfig ] || { echo "No signing team set. Run scripts/set-team.sh <TEAMID> first."; exit 1; }
ID="$(scripts/bundle-id.sh --signing)"
# Its own build folder: check.sh's test builds go into the shared one and leave an unsigned test
# bundle inside Mull.app, which breaks the installed app's signature (Safari then won't load the
# extension). The name keeps Spotlight out (.noindex) and forget-builds.sh finds it (Mull-*).
XCB=(xcodebuild -project Mull.xcodeproj -scheme Mull -quiet
  -destination 'platform=macOS,arch=arm64' -allowProvisioningUpdates CODE_SIGN_STYLE=Automatic
  -derivedDataPath build/DerivedData.noindex/Mull-app)
xcodegen generate --quiet
"${XCB[@]}" build
osascript -e 'tell application id "'"$ID"'" to quit' 2>/dev/null || true
# Only the Mac app: the iPhone simulator runs a process with the same name.
while pgrep -f "Mull.app/Contents/MacOS/Mull" >/dev/null; do sleep 0.2; done
BUILT="$("${XCB[@]}" -showBuildSettings 2>/dev/null \
  | awk -F' = ' '/ BUILT_PRODUCTS_DIR /{print $2; exit}')/Mull.app"
APP=/Applications/Mull.app
# Only a build whose whole signature holds, test bundles or not: an app that doesn't verify
# still opens, but Safari silently skips its extension.
if ls "$BUILT"/Contents/PlugIns/*.xctest >/dev/null 2>&1; then
  echo "error: $BUILT contains a test bundle; not installing it."
  exit 1
fi
codesign --verify --deep --strict "$BUILT" \
  || { echo "error: $BUILT doesn't pass codesign --verify --deep --strict; not installing it."; exit 1; }
rm -rf "$APP"
ditto "$BUILT" "$APP"
# The build folder's copy stays for the tests; only the installed one is known to the system.
scripts/forget-builds.sh
open "$APP"
echo "Installed and reopened $APP with the latest build."
