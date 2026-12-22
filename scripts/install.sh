#!/bin/bash
# Builds MeiMemo (Release) and installs it into /Applications, then starts it from there.
# Usage: scripts/install.sh
set -euo pipefail
cd "$(dirname "$0")/.."
xcodegen generate --quiet
xcodebuild -project MeiMemo.xcodeproj -scheme MeiMemo -configuration Release \
    -derivedDataPath build/DerivedData build -quiet 2>&1 | grep -vE "DVTPlugIn|CoreSimulator|locator class|appintentsmetadataprocessor" || true
APP="build/DerivedData/Build/Products/Release/MeiMemo.app"
DEST="/Applications/MeiMemo.app"
[ -d "$APP" ] || { echo "Build failed: no $APP"; exit 1; }
osascript -e 'quit app id "app.meimemo.MeiMemo"' 2>/dev/null || true
for _ in 1 2 3 4 5 6 7 8 9 10; do pgrep -x MeiMemo >/dev/null || break; sleep 0.5; done
rm -rf "$DEST"
ditto "$APP" "$DEST"
touch "$DEST"   # so Finder and the Dock pick up a changed icon
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$DEST" || true
open "$DEST"
echo "Installed and started $DEST ($(defaults read "$PWD/$APP/Contents/Info.plist" CFBundleShortVersionString))"
