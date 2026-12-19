#!/usr/bin/env bash
# Prints the UDID of the iPhone simulator the scripts use, booting it first if needed.
# MULL_SIM picks another device by name (default: iPhone 18 Pro).
set -euo pipefail
NAME="${MULL_SIM:-iPhone 18 Pro}"
UDID=$(xcrun simctl list devices available -j | python3 -c '
import json, sys
name = sys.argv[1]
for runtime, devices in json.load(sys.stdin)["devices"].items():
    if "iOS" in runtime:
        for d in devices:
            if d["name"] == name:
                print(d["udid"]); sys.exit()
' "$NAME")
if [ -z "$UDID" ]; then
  echo "error: no available simulator named '$NAME'. Install the iOS simulator in Xcode > Settings >" >&2
  echo "Components, or set MULL_SIM to one of:" >&2
  xcrun simctl list devices available | grep -o 'iPhone[^(]*' | sed 's/ *$//; s/^/  /' | sort -u >&2
  exit 1
fi
xcrun simctl bootstatus "$UDID" -b >/dev/null
echo "$UDID"
