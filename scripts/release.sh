#!/usr/bin/env bash
# Archives, signs and uploads mull for the App Store: the iPhone app and the Mac app (with its
# Safari extension), one universal purchase. Run by the release team (the Account Holder's)
# from a clean checkout of main. Steps and what to do when one fails: the release checklist.
#
#   scripts/release.sh --dry-run   checks, archives and exports both; validates them with App
#                                  Store Connect when an API key is set; uploads nothing
#   scripts/release.sh             the same, then uploads both builds
#   add --ios or --mac             only that platform
#
# The App Store Connect API key comes from the environment, never from the repository:
#   ASC_KEY_ID      the key's ID (App Store Connect > Users and Access > Integrations > Keys)
#   ASC_ISSUER_ID   the issuer ID shown above the keys
#   ASC_KEY_PATH    the downloaded AuthKey_<ID>.p8, kept outside the repository
# Every run gets a new build number (UTC date and time, e.g. 202612171430), so App Store
# Connect never refuses one as a duplicate; the version is MARKETING_VERSION in project.yml.
set -uo pipefail
cd "$(dirname "$0")/.."

DRY_RUN=no
PLATFORMS=(ios mac)
for argument in "$@"; do
  case "$argument" in
    --dry-run) DRY_RUN=yes ;;
    --ios) PLATFORMS=(ios) ;;
    --mac) PLATFORMS=(mac) ;;
    *) echo "Unknown option $argument. See the top of $0." && exit 2 ;;
  esac
done

fail() { echo "release: $1" >&2; exit 1; }
release_id() { sed -n 's/^MULL_BUNDLE_ID = //p' Config/Signing.xcconfig | tail -1; }

# 1. The release team signs the release bundle ID, nothing else.
[ -f Config/Team.xcconfig ] \
  || fail "no signing team. Run scripts/set-team.sh <TEAMID> --release (release checklist, step 1)."
ID="$(scripts/bundle-id.sh --signing)" || exit 1
[ "$ID" = "$(release_id)" ] \
  || fail "this Mac builds $ID, not the release ID $(release_id): Config/Team.xcconfig sets its own (scripts/set-team.sh <TEAMID> --release)."

# Exactly what's on main, nothing uncommitted (an upload can't be taken back).
[ -z "$(git status --porcelain)" ] || fail "uncommitted changes: commit or stash them first (git status)."
[ "$(git rev-parse --abbrev-ref HEAD)" = main ] || fail "not on main: git switch main && git pull."
# ...and exactly what's published: a local commit or a missed pull would be uploaded otherwise.
git fetch -q origin main || fail "can't reach origin to check that main is up to date."
[ "$(git rev-parse HEAD)" = "$(git rev-parse origin/main)" ] \
  || fail "main differs from origin/main: git fetch && git reset --hard origin/main (changes go into the private repository, never here)."

# 2. The API key, when there is one: all three or none.
AUTH=()
if [ -n "${ASC_KEY_ID:-}${ASC_ISSUER_ID:-}${ASC_KEY_PATH:-}" ]; then
  [ -n "${ASC_KEY_ID:-}" ] && [ -n "${ASC_ISSUER_ID:-}" ] && [ -n "${ASC_KEY_PATH:-}" ] \
    || fail "set all three of ASC_KEY_ID, ASC_ISSUER_ID and ASC_KEY_PATH, or none."
  [ -f "$ASC_KEY_PATH" ] || fail "ASC_KEY_PATH: no file at $ASC_KEY_PATH."
  case "$(cd "$(dirname "$ASC_KEY_PATH")" && pwd)/" in
    "$PWD"/*) fail "the API key is inside the repository: move it out (it must never be committed)." ;;
  esac
  AUTH=(-authenticationKeyPath "$ASC_KEY_PATH" -authenticationKeyID "$ASC_KEY_ID"
    -authenticationKeyIssuerID "$ASC_ISSUER_ID")
elif [ "$DRY_RUN" = no ]; then
  fail "uploading needs an App Store Connect API key: set ASC_KEY_ID, ASC_ISSUER_ID and ASC_KEY_PATH (release checklist, step 4)."
fi

# 3. The public pages: the imprint must be filled in before the app is submitted.
if ! python3 scripts/build-site.py --release >/dev/null; then
  python3 scripts/build-site.py --release
  echo "release: warning: the imprint isn't filled in yet: it must be published before submitting for review (release checklist, step 5)."
fi

# 4. Everything passes (needs an unlocked screen: two tests drive real windows).
scripts/check.sh || fail "scripts/check.sh failed: fix that first."

BUILD="$(date -u +%Y%m%d%H%M)"
VERSION="$(sed -n 's/^ *MARKETING_VERSION: "\(.*\)"/\1/p' project.yml | head -1)"
OUT="build/release/$BUILD"
mkdir -p "$OUT"
echo "release: mull $VERSION ($BUILD), $ID, ${PLATFORMS[*]}, $([ "$DRY_RUN" = yes ] && echo "dry run" || echo upload)"

# Upload straight from the export, or export only (a dry run).
options() {
  local destination=export
  [ "$DRY_RUN" = no ] && destination=upload
  cat > "$OUT/ExportOptions.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>method</key><string>app-store-connect</string>
  <key>destination</key><string>$destination</string>
  <key>signingStyle</key><string>automatic</string>
  <key>manageAppVersionAndBuildNumber</key><false/>
  <key>uploadSymbols</key><true/>
</dict>
</plist>
PLIST
}
options

for platform in "${PLATFORMS[@]}"; do
  case "$platform" in
    ios) DESTINATION="generic/platform=iOS" ;;
    mac) DESTINATION="generic/platform=macOS" ;;
  esac
  ARCHIVE="$OUT/mull-$platform.xcarchive"
  LOG="$OUT/$platform.log"
  echo "release: archiving $platform (log: $LOG)"
  xcodebuild -project Mull.xcodeproj -scheme Mull -configuration Release \
    -destination "$DESTINATION" -archivePath "$ARCHIVE" -allowProvisioningUpdates \
    ${AUTH[@]+"${AUTH[@]}"} CURRENT_PROJECT_VERSION="$BUILD" archive > "$LOG" 2>&1 \
    || { grep -E "error:" "$LOG" | head -10; fail "archiving $platform failed (full log: $LOG)."; }
  echo "release: exporting $platform"
  xcodebuild -exportArchive -archivePath "$ARCHIVE" -exportPath "$OUT/$platform" \
    -exportOptionsPlist "$OUT/ExportOptions.plist" -allowProvisioningUpdates \
    ${AUTH[@]+"${AUTH[@]}"} >> "$LOG" 2>&1 \
    || { grep -E "error:" "$LOG" | head -10; fail "exporting $platform failed (full log: $LOG)."; }
  if [ "$DRY_RUN" = yes ]; then
    PACKAGE="$(find "$OUT/$platform" -maxdepth 1 \( -name '*.ipa' -o -name '*.pkg' \) | head -1)"
    if [ ${#AUTH[@]} -gt 0 ] && [ -n "$PACKAGE" ]; then
      echo "release: validating $platform with App Store Connect"
      TYPE=$([ "$platform" = ios ] && echo ios || echo macos)
      # altool reads the key from this folder only: copied for the call, removed after.
      KEYS="$HOME/.appstoreconnect/private_keys"
      COPIED="$KEYS/AuthKey_$ASC_KEY_ID.p8"
      KEEP_COPY=no
      [ -e "$COPIED" ] && KEEP_COPY=yes
      mkdir -p "$KEYS" && cp "$ASC_KEY_PATH" "$COPIED"
      xcrun altool --validate-app -f "$PACKAGE" -t "$TYPE" \
        --apiKey "$ASC_KEY_ID" --apiIssuer "$ASC_ISSUER_ID" >> "$LOG" 2>&1
      VALID=$?
      [ "$KEEP_COPY" = no ] && rm -f "$COPIED"
      [ "$VALID" -eq 0 ] \
        || { tail -20 "$LOG"; fail "App Store Connect refused the $platform build (log: $LOG)."; }
    else
      echo "release: $platform exported to $OUT/$platform (not validated: no API key)"
    fi
  else
    echo "release: $platform uploaded; it appears in App Store Connect > TestFlight once processed"
  fi
done
echo "release: done ($OUT)"
