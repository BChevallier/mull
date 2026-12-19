#!/usr/bin/env bash
# Builds a Release mull for any Mac (Apple silicon and Intel) and zips it to the Desktop, to send
# to someone. Signed with the free Personal Team, so it is not notarized: the first time, the
# recipient opens it, then clicks "Open Anyway" in System Settings > Privacy & Security.
# Each person gets their own empty journal. The Safari extension needs notarization to load.
set -euo pipefail
cd "$(dirname "$0")/.."
[ -f Config/Team.xcconfig ] || { echo "No signing team set. Run scripts/set-team.sh <TEAMID> first."; exit 1; }
scripts/bundle-id.sh --signing >/dev/null
OUT=$(mktemp -d)
xcodegen generate --quiet
xcodebuild -project Mull.xcodeproj -scheme Mull -configuration Release -quiet \
  -destination 'generic/platform=macOS' -allowProvisioningUpdates CODE_SIGN_STYLE=Automatic \
  ONLY_ACTIVE_ARCH=NO SYMROOT="$OUT" build
APP="$OUT/Release/Mull.app"
codesign --verify --deep --strict "$APP"
VERSION=$(defaults read "$APP/Contents/Info.plist" CFBundleShortVersionString)
ZIP="$HOME/Desktop/mull-$VERSION.zip"
rm -f "$ZIP"
ditto -c -k --keepParent "$APP" "$ZIP"
# Forget the temporary build, or it lingers as a second mull in Launchpad and Spotlight.
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister \
  -u "$APP" 2>/dev/null || true
rm -rf "$OUT"
echo "Ready to send: $ZIP"
