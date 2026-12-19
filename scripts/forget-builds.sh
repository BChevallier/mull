#!/usr/bin/env bash
# Xcode registers every build of mull with the system (Launchpad, Spotlight's apps, Open With),
# so copies pile up. Forgets each build-folder copy, from any checkout, and keeps
# /Applications/Mull.app (what relaunch.sh installs) as the only mull.
# Spotlight finds build copies on its own; it skips them only when Xcode builds into a folder
# ending in .noindex: defaults write com.apple.dt.Xcode IDECustomDerivedDataLocation \
#   ~/Library/Developer/Xcode/DerivedData.noindex
LSREGISTER=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
"$LSREGISTER" -dump 2>/dev/null \
  | sed -n 's|^path: *\(.*/DerivedData[^/]*/Mull-[^/]*/Build/Products/[^/]*/Mull\.app\)\( (0x.*\)*$|\1|p' \
  | sort -u | while IFS= read -r built; do "$LSREGISTER" -u "$built" 2>/dev/null; done
[ -d /Applications/Mull.app ] && "$LSREGISTER" -f /Applications/Mull.app 2>/dev/null
exit 0
