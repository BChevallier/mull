#!/usr/bin/env bash
# Builds the app for the iPhone simulator, installs it and opens it in Simulator, so what's on
# screen is the latest code. The simulator keeps its own journal (not the Mac one); restore a
# backup from the Export menu to fill it.
set -euo pipefail
cd "$(dirname "$0")/.."
trap scripts/forget-builds.sh EXIT  # builds register as more copies of mull
SIM=$(scripts/sim.sh)
XCB=(xcodebuild -project Mull.xcodeproj -scheme Mull -quiet
  -destination "platform=iOS Simulator,id=$SIM" CODE_SIGNING_ALLOWED=NO CODE_SIGN_IDENTITY=-)
xcodegen generate --quiet
"${XCB[@]}" build
APP="$("${XCB[@]}" -showBuildSettings 2>/dev/null \
  | awk -F' = ' '/ BUILT_PRODUCTS_DIR /{print $2; exit}')/Mull.app"
xcrun simctl install "$SIM" "$APP"
# Xcode 27 shows simulators in DeviceHub (Simulator.app is gone); older Xcodes have Simulator.app.
SIMULATOR="$(xcode-select -p)/Applications/Simulator.app"
DEVICEHUB="$(xcode-select -p)/../Applications/DeviceHub.app"
if [ -d "$SIMULATOR" ]; then
  open -a "$SIMULATOR" --args -CurrentDeviceUDID "$SIM"
elif [ -d "$DEVICEHUB" ]; then
  open -a "$DEVICEHUB"
fi
xcrun simctl launch --terminate-running-process "$SIM" "$(scripts/bundle-id.sh)" >/dev/null
echo "Opened mull on the iPhone simulator with the latest build."
