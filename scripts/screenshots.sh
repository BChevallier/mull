#!/usr/bin/env bash
# Renders the App Store screenshots (RenderTests.appStoreScreenshots, from the sample journal: no
# personal data) for iPhone 6.9", iPad 13" and Mac, in English, French and German, into
# build/screenshots/<locale>/<device>/, and checks each is a size App Store Connect accepts.
#   scripts/screenshots.sh            all of them (about half an hour)
#   scripts/screenshots.sh en mac     one language and/or device
set -uo pipefail
cd "$(dirname "$0")/.."
LANGS=(en fr de)
DEVICES=(iphone ipad mac)
for argument in "$@"; do
  case "$argument" in
    en | fr | de) LANGS=("$argument") ;;
    iphone | ipad | mac) DEVICES=("$argument") ;;
    *) echo "Unknown: $argument (languages en fr de, devices iphone ipad mac)" && exit 2 ;;
  esac
done
# Accepted sizes: iPhone 6.9" 1320 x 2868, iPad 13" 2064 x 2752, Mac 2880 x 1800.
accepted() {
  case "$1" in
    iphone) [ "$2" = "1320x2868" ] ;;
    ipad) [ "$2" = "2064x2752" ] ;;
    mac) [ "$2" = "2880x1800" ] ;;
  esac
}
locale_of() {
  case "$1" in
    en) echo en-US ;;
    fr) echo fr-FR ;;
    de) echo de-DE ;;
  esac
}
simulator() {
  xcrun simctl list devices available | sed -n "s/^ *$1 (\([0-9A-F-]*\)).*/\1/p" | head -1
}
xcodegen generate --quiet
mkdir -p build/screenshots && rm -f build/screenshots/.wrong-size
trap scripts/forget-builds.sh EXIT
FAILED=0
for device in "${DEVICES[@]}"; do
  case "$device" in
    mac) DEST="platform=macOS,arch=arm64" ;;
    iphone) DEST="platform=iOS Simulator,id=$(simulator "iPhone 18 Pro Max")" ;;
    ipad) DEST="platform=iOS Simulator,id=$(simulator "iPad Pro 13-inch (M5)")" ;;
  esac
  for lang in "${LANGS[@]}"; do
    locale="$(locale_of "$lang")"
    OUT="build/screenshots/$locale/$device"
    rm -rf "$OUT" && mkdir -p "$OUT"
    echo "== $device $lang"
    TEST_RUNNER_MULL_RENDER=1 xcodebuild -project Mull.xcodeproj -scheme Mull -destination "$DEST" \
      -testLanguage "$lang" -testRegion "${locale#*-}" \
      CODE_SIGNING_ALLOWED=NO CODE_SIGN_IDENTITY=- test \
      "-only-testing:MullTests/RenderTests/appStoreScreenshots()" 2>&1 \
      | sed -n 's/^RENDER //p' | while read -r png; do
        size=$(sips -g pixelWidth -g pixelHeight "$png" | awk '/pixelWidth/{w=$2}/pixelHeight/{h=$2}END{print w"x"h}')
        name=$(basename "$png" | sed "s/^screenshot-$device-//")
        cp "$png" "$OUT/$name"
        if accepted "$device" "$size"; then
          echo "  $OUT/$name $size"
        else
          echo "  WRONG SIZE $OUT/$name $size"
          touch build/screenshots/.wrong-size
        fi
      done
    [ "$(ls "$OUT" | wc -l)" -eq 5 ] || { echo "  missing screenshots in $OUT"; FAILED=1; }
  done
done
[ -e build/screenshots/.wrong-size ] && FAILED=1
rm -f build/screenshots/.wrong-size
exit $FAILED
