#!/bin/zsh
# Builds Tuck.app (Apple Silicon) into build/. Needs only the Xcode Command Line Tools.
set -e
cd "$(dirname "$0")"
APP=build/Tuck.app
rm -rf "$APP" build/Tuck.iconset
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

swiftc -O -swift-version 5 -target arm64-apple-macos14.0 Sources/*.swift -o "$APP/Contents/MacOS/Tuck"

swift Tools/make_icon.swift build/Tuck.iconset
iconutil -c icns build/Tuck.iconset -o "$APP/Contents/Resources/Tuck.icns"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>Tuck</string>
  <key>CFBundleDisplayName</key><string>Tuck</string>
  <key>CFBundleIdentifier</key><string>local.tuck.shelf</string>
  <key>CFBundleExecutable</key><string>Tuck</string>
  <key>CFBundleIconFile</key><string>Tuck</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.productivity</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSHumanReadableCopyright</key><string>Tuck</string>
  <key>NSDesktopFolderUsageDescription</key><string>Tuck shows files from your Desktop that you put on the shelf, and can add new screenshots.</string>
  <key>NSDocumentsFolderUsageDescription</key><string>Tuck shows files from Documents that you put on the shelf.</string>
  <key>NSDownloadsFolderUsageDescription</key><string>Tuck shows files from Downloads that you put on the shelf.</string>
  <key>CFBundleDocumentTypes</key>
  <array>
    <dict>
      <key>CFBundleTypeName</key><string>Any Item</string>
      <key>CFBundleTypeRole</key><string>Viewer</string>
      <key>LSHandlerRank</key><string>None</string>
      <key>LSItemContentTypes</key><array><string>public.item</string><string>public.folder</string></array>
    </dict>
  </array>
  <key>NSServices</key>
  <array>
    <dict>
      <key>NSMenuItem</key><dict><key>default</key><string>Add to Tuck</string></dict>
      <key>NSMessage</key><string>addToTuck</string>
      <key>NSPortName</key><string>Tuck</string>
      <key>NSSendFileTypes</key><array><string>public.item</string><string>public.folder</string></array>
      <key>NSSendTypes</key><array><string>public.utf8-plain-text</string><string>public.url</string><string>public.png</string><string>public.tiff</string></array>
      <key>NSRequiredContext</key><dict/>
    </dict>
  </array>
</dict></plist>
PLIST

codesign --force --deep --sign - "$APP"
echo "Built $APP"
