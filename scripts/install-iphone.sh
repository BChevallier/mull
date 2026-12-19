#!/usr/bin/env bash
# Builds mull for a real iPhone, signs it with the team from Config/Team.xcconfig
# (scripts/set-team.sh) and installs it.
# Free-team builds stop opening after 7 days: run this again to renew. The phone needs
# Developer Mode on (Settings > Privacy & Security) and must be connected or on the same Wi-Fi.
# The phone keeps its own journal; move the Mac one over with Export > Backup, then on the
# phone "…" > Export > Restore backup.
set -euo pipefail
cd "$(dirname "$0")/.."
trap scripts/forget-builds.sh EXIT  # builds register as more copies of mull
[ -f Config/Team.xcconfig ] || { echo "No signing team set. Run scripts/set-team.sh <TEAMID> first."; exit 1; }
scripts/bundle-id.sh --signing >/dev/null
DEVICE=$(xcrun devicectl list devices 2>/dev/null \
  | awk '/physical/ && /available|connected/ && !/unavailable/ {print $3; exit}')
[ -n "$DEVICE" ] || { echo "No iPhone available. Connect it (or unlock it on the same Wi-Fi) and try again."; exit 1; }
xcodegen generate --quiet
XCB=(xcodebuild -project Mull.xcodeproj -scheme Mull -quiet
  -destination "id=$DEVICE" -allowProvisioningUpdates -allowProvisioningDeviceRegistration
  CODE_SIGN_STYLE=Automatic)
"${XCB[@]}" build
APP="$("${XCB[@]}" -showBuildSettings 2>/dev/null \
  | awk -F' = ' '/ BUILT_PRODUCTS_DIR /{print $2; exit}')/Mull.app"
xcrun devicectl device install app --device "$DEVICE" "$APP"
echo "Installed on the iPhone. First time: trust the developer in Settings > General > VPN & Device Management."
