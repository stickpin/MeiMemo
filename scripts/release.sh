#!/bin/bash
# Builds the Release app for both Apple silicon and Intel and zips it, for a GitHub release and
# for the update server.
#
# Result:  build/release/<version>/MeiMemo-<version>.zip, notes.md (from CHANGELOG.md) and
#          latest.json, which tells installed copies about the update. Upload the zip to
#          https://meiapps.s3.eu-central-1.amazonaws.com/meimemo/ first, then latest.json.
# The version comes from project.yml, the notes from its section in CHANGELOG.md.
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="$(sed -nE 's/^ *CFBundleShortVersionString: "(.*)"$/\1/p' project.yml)"
MINIMUM="$(sed -nE 's/^ *LSMinimumSystemVersion: "(.*)"$/\1/p' project.yml)"
BUNDLE_ID="$(sed -nE 's/^ *PRODUCT_BUNDLE_IDENTIFIER: (.*)$/\1/p' project.yml)"
APP="build/DerivedData/Build/Products/Release/MeiMemo.app"
OUT="build/release/$VERSION"
mkdir -p "$OUT"
awk -v head="## $VERSION" '/^## / { found = ($0 == head); next } found' CHANGELOG.md > "$OUT/changes.md"
grep -q '[^[:space:]]' "$OUT/changes.md" || { echo "CHANGELOG.md has no section \"## $VERSION\"." >&2; exit 1; }

xcodegen generate --quiet
rm -rf "$APP"
xcodebuild -project MeiMemo.xcodeproj -scheme MeiMemo -configuration Release \
    -destination 'generic/platform=macOS' -derivedDataPath build/DerivedData \
    ARCHS="arm64 x86_64" ONLY_ACTIVE_ARCH=NO \
    DEPLOYMENT_POSTPROCESSING=YES STRIP_INSTALLED_PRODUCT=YES \
    build > build/release.log 2>&1 || { grep -E "error:" build/release.log >&2; exit 1; }
codesign --verify --deep --strict "$APP"

rm -f "$OUT/MeiMemo-$VERSION.zip"
ditto -c -k --keepParent --norsrc "$APP" "$OUT/MeiMemo-$VERSION.zip"
{
    echo "[![Downloads for this release](https://img.shields.io/github/downloads/stickpin/MeiMemo/v$VERSION/total.svg)](https://github.com/stickpin/MeiMemo/releases/v$VERSION)"
    echo
    echo "## What's new"
    cat "$OUT/changes.md"
    echo
    echo "## Install"
    echo "Download \`MeiMemo-$VERSION.zip\`, unzip it, and move \`MeiMemo.app\` to Applications. The app isn't signed with a Developer ID; see the README for opening it the first time."
} > "$OUT/notes.md"

ZIP="$OUT/MeiMemo-$VERSION.zip"
INFO="$OUT/latest.json"
rm -f "$INFO"
plutil -create xml1 "$INFO"
plutil -insert app -string "$BUNDLE_ID" "$INFO"
plutil -insert version -string "$VERSION" "$INFO"
plutil -insert file -string "$(basename "$ZIP")" "$INFO"
plutil -insert size -integer "$(stat -f %z "$ZIP")" "$INFO"
plutil -insert sha256 -string "$(shasum -a 256 "$ZIP" | cut -d ' ' -f 1)" "$INFO"
plutil -insert minimumSystem -string "$MINIMUM" "$INFO"
# Without the blank line after the heading.
plutil -insert notes -string "$(sed '/[^[:space:]]/,$!d' "$OUT/changes.md")" "$INFO"
plutil -convert json -r "$INFO"
echo "MeiMemo $VERSION: $ZIP (release notes in $OUT/notes.md)"
echo "For the update server: $OUT (upload the zip first, then latest.json)"
