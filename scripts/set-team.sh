#!/usr/bin/env bash
# Sets the Apple Developer team every signed build uses, in Config/Team.xcconfig (gitignored,
# so the team never enters the public repo). Signing.xcconfig derives the rest from it: the
# signing team and the Mac App Group "<TEAM>.<bundle ID>".
#   scripts/set-team.sh ABCDE12345 --release
#       the release team (the Account Holder's): signs the release ID, eu.knightheaven.mull
#   scripts/set-team.sh ABCDE12345 --bundle-id com.example.mull
#       a developer's own team: test builds signed under their own ID, so the release ID is
#       never claimed by another team (scripts/bundle-id.sh refuses that)
#   scripts/set-team.sh
#       shows the current settings
# The Team ID is the 10 capital letters and digits on developer.apple.com/account > Membership.
# Changing the team or the ID changes the Mac App Group, so a Mac journal kept under the old one
# is no longer seen by the new build: Export > Backup in the old build, Restore in the new one.
set -euo pipefail
cd "$(dirname "$0")/.."
FILE=Config/Team.xcconfig
setting() { if [ -f "$FILE" ]; then sed -n "s/^$1 = //p" "$FILE" | tail -1; fi; }

if [ $# -eq 0 ]; then
  [ -n "$(setting MULL_TEAM_ID)" ] || { echo "No team set. Usage: see the top of $0"; exit 1; }
  echo "Team: $(setting MULL_TEAM_ID)"
  echo "Bundle ID: $(scripts/bundle-id.sh)"
  [ "$(setting MULL_SIGNS_RELEASE)" = YES ] && echo "This is the release team."
  exit 0
fi
TEAM="$1"
if ! [[ "$TEAM" =~ ^[A-Z0-9]{10}$ ]]; then
  echo "'$TEAM' is not a Team ID: it is 10 capital letters and digits, like ABCDE12345."
  exit 1
fi
case "${2:-}" in
  --release) LINE="MULL_SIGNS_RELEASE = YES" ;;
  --bundle-id)
    [[ "${3:-}" =~ ^[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+$ ]] || { echo "Give a bundle ID like com.example.mull."; exit 1; }
    LINE="MULL_BUNDLE_ID = $3" ;;
  *) echo "Say whose team it is: --release, or --bundle-id <your.own.id>. See the top of $0."; exit 1 ;;
esac
OLD_TEAM="$(setting MULL_TEAM_ID)"
OLD_ID="$(scripts/bundle-id.sh)"
printf '// Written by scripts/set-team.sh. Gitignored: never commit it.\nMULL_TEAM_ID = %s\n%s\n' \
  "$TEAM" "$LINE" > "$FILE"
ID="$(scripts/bundle-id.sh)"
echo "Team set to $TEAM, bundle ID $ID. Mac App Group: $TEAM.$ID"
if [ -n "$OLD_TEAM" ] && [ "$OLD_TEAM.$OLD_ID" != "$TEAM.$ID" ]; then
  echo "It was $OLD_TEAM.$OLD_ID: on this Mac, the journal kept there won't be seen by new builds."
  echo "To keep it: Export > Backup in the old build, then Restore backup in the new one."
fi
