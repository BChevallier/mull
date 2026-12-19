#!/usr/bin/env bash
# The bundle ID builds on this Mac use: MULL_BUNDLE_ID from Config/Team.xcconfig when set (a
# developer's own ID for signed test builds), else the release ID from Config/Signing.xcconfig.
#   scripts/bundle-id.sh            prints it
#   scripts/bundle-id.sh --signing  prints it, or fails when it is the release ID and this Mac's
#                                   team isn't marked as the release team: the first team to
#                                   sign an ID claims it, and only the release team may.
set -euo pipefail
cd "$(dirname "$0")/.."
# A missing file (a fresh clone has no Team.xcconfig) means the setting is unset.
setting() { [ -f "$2" ] || return 0; sed -nE "s/^[[:space:]]*$1[[:space:]]*=[[:space:]]*//p" "$2" | tail -1; }
RELEASE="$(setting MULL_BUNDLE_ID Config/Signing.xcconfig)"
OWN="$(setting MULL_BUNDLE_ID Config/Team.xcconfig)"
ID="${OWN:-$RELEASE}"
if [ "${1:-}" = "--signing" ] && [ "$ID" = "$RELEASE" ] \
  && [ "$(setting MULL_SIGNS_RELEASE Config/Team.xcconfig)" != "YES" ]; then
  echo "Refusing to sign $RELEASE with this Mac's team: the first team to sign it claims it." >&2
  echo "A developer's test builds: scripts/set-team.sh <TEAMID> --bundle-id <your.own.id>" >&2
  echo "The release team (the Account Holder's): scripts/set-team.sh <TEAMID> --release" >&2
  exit 1
fi
echo "$ID"
