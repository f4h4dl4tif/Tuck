#!/bin/zsh
# Builds Tuck (Apple Silicon) and packages it into a drag-to-install DMG.
set -e
cd "$(dirname "$0")"
./build.sh
APP=build/Tuck.app
VERSION=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" "$APP/Contents/Info.plist")
DMG="build/Tuck-${VERSION}-AppleSilicon.dmg"
STAGE=build/dmg-stage

ARCHS=$(lipo -archs "$APP/Contents/MacOS/Tuck")
[[ "$ARCHS" == "arm64" ]] || { echo "Expected arm64-only binary, got: $ARCHS"; exit 1; }

rm -rf "$STAGE" "$DMG"
mkdir -p "$STAGE"
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
hdiutil create -volname "Tuck" -srcfolder "$STAGE" -fs HFS+ -format UDZO -imagekey zlib-level=9 -ov "$DMG" >/dev/null
codesign --force --sign - "$DMG"
rm -rf "$STAGE"
echo "Created $DMG"
