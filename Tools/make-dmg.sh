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
hdiutil create -quiet -volname Lockie -srcfolder "$STAGE" -fs HFS+ -format UDZO -ov "$DMG"
rm -rf "$STAGE"

if [ -n "${DEVELOPER_ID:-}" ]; then
    codesign --force --timestamp --sign "$DEVELOPER_ID" "$DMG"
    if [ -n "${NOTARY_PROFILE:-}" ]; then
        xcrun notarytool submit "$DMG" --keychain-profile "$NOTARY_PROFILE" --wait
        xcrun stapler staple "$DMG"
    fi
fi
echo "Packaged $DMG"
