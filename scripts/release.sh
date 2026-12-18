#!/bin/bash
# Builds the Release app for both Apple silicon and Intel and zips it for a GitHub release.
#
# Result:  build/release/<version>/MeiMemo-<version>.zip and notes.md (from CHANGELOG.md)
# The version comes from project.yml, the notes from its section in CHANGELOG.md.
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="$(sed -nE 's/^ *CFBundleShortVersionString: "(.*)"$/\1/p' project.yml)"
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
echo "MeiMemo $VERSION: $OUT/MeiMemo-$VERSION.zip (release notes in $OUT/notes.md)"
