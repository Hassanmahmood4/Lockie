#!/bin/bash
# Builds a release of Lockie for Apple silicon and packages it as build/release/Lockie.dmg.
#
# Without DEVELOPER_ID the app is signed ad hoc, so macOS asks people to approve
# it the first time. It never uses a development certificate, which would show
# its owner's email address to everyone who downloads the app.
#
# For a notarised release, set both:
#   DEVELOPER_ID    e.g. "Developer ID Application: Name (TEAMID)"
#   NOTARY_PROFILE  a notarytool keychain profile
#
# Usage: Tools/make-dmg.sh [--app-only]
set -euo pipefail
cd "$(dirname "$0")/.."

OUT="$PWD/build/release"
APP="$OUT/Lockie.app"
DMG="$OUT/Lockie.dmg"
rm -rf "$OUT"
mkdir -p "$OUT"

xcodegen generate --quiet
xcodebuild -project Lockie.xcodeproj -scheme Lockie -configuration Release \
    -derivedDataPath build -destination 'generic/platform=macOS' \
    CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM= \
    CODE_SIGN_INJECT_BASE_ENTITLEMENTS=NO -quiet build
ditto build/Build/Products/Release/Lockie.app "$APP"

if [ -n "${DEVELOPER_ID:-}" ]; then
    codesign --force --options runtime --timestamp \
        --entitlements Lockie/Lockie.entitlements --sign "$DEVELOPER_ID" "$APP"
fi
codesign --verify --strict "$APP"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP/Contents/Info.plist")"
echo "Built Lockie $VERSION"
[ "${1:-}" = "--app-only" ] && exit 0

STAGE="$OUT/dmg"
mkdir "$STAGE"
ditto "$APP" "$STAGE/Lockie.app"
ln -s /Applications "$STAGE/Applications"
mkdir "$STAGE/.background"
swift Tools/make-dmg-background.swift "$OUT/background.png" "$OUT/background@2x.png"
tiffutil -cathidpicheck "$OUT/background.png" "$OUT/background@2x.png" \
    -out "$STAGE/.background/background.tiff" >/dev/null 2>&1

# Finder lays out the window in a writable copy and saves it in the volume, so
# macOS may ask once to let the terminal control Finder. The positions match
# make-dmg-background.swift.
RW="$OUT/Lockie-rw.dmg"
hdiutil create -quiet -volname Lockie -srcfolder "$STAGE" -fs HFS+ -format UDRW -size 30m -ov "$RW"
MOUNT="$(hdiutil attach -readwrite -noverify -noautoopen "$RW" 2>/dev/null | awk -F '\t' '/\/Volumes\// { print $NF }')"
trap 'hdiutil detach -quiet "$MOUNT" || true' EXIT
# "Lockie 1" when another Lockie disk image is open.
osascript - "$(basename "$MOUNT")" <<'APPLESCRIPT' >/dev/null
on run arguments
    with timeout of 30 seconds
        tell application "Finder" to tell disk (item 1 of arguments)
            open
            set current view of container window to icon view
            set toolbar visible of container window to false
            set statusbar visible of container window to false
            set bounds of container window to {200, 120, 860, 548}
            set viewOptions to icon view options of container window
            set arrangement of viewOptions to not arranged
            set icon size of viewOptions to 112
            set text size of viewOptions to 13
            set background picture of viewOptions to file ".background:background.tiff"
            set position of item "Lockie.app" of container window to {180, 200}
            set position of item "Applications" of container window to {480, 200}
            update without registering applications
            delay 1
            close
        end tell
    end timeout
end run
APPLESCRIPT
sync
hdiutil detach -quiet "$MOUNT"
trap - EXIT
hdiutil convert -quiet "$RW" -format UDZO -imagekey zlib-level=9 -o "$DMG"
rm -rf "$STAGE" "$RW" "$OUT"/background*.png

if [ -n "${DEVELOPER_ID:-}" ]; then
    codesign --force --timestamp --sign "$DEVELOPER_ID" "$DMG"
    if [ -n "${NOTARY_PROFILE:-}" ]; then
        xcrun notarytool submit "$DMG" --keychain-profile "$NOTARY_PROFILE" --wait
        xcrun stapler staple "$DMG"
    fi
fi
echo "Packaged $DMG"
