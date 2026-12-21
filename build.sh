#!/bin/bash
# Builds BatteryManager.app (menu bar app + bundled scripts) into ./build, ad-hoc signed.
# Usage: ./build.sh [--install]   (--install copies it to /Applications)
set -euo pipefail
cd "$(dirname "$0")"
swift build -c release --arch arm64 --build-system native 2>&1 | grep -v "deprecated"
APP=build/BatteryManager.app
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/arm64-apple-macosx/release/BatteryManager "$APP/Contents/MacOS/BatteryManager"
cp scripts/*.sh "$APP/Contents/Resources/"
chmod 755 "$APP"/Contents/Resources/*.sh
[ -f build/AppIcon.iconset/icon_512x512@2x.png ] || swift tools/make-icon.swift build/AppIcon.iconset
iconutil -c icns build/AppIcon.iconset -o "$APP/Contents/Resources/AppIcon.icns"
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>BatteryManager</string>
  <key>CFBundleDisplayName</key><string>BatteryManager</string>
  <key>CFBundleIdentifier</key><string>com.batterymanager.app</string>
  <key>CFBundleExecutable</key><string>BatteryManager</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.1</string>
  <key>CFBundleVersion</key><string>2</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
  <key>NSAppleEventsUsageDescription</key><string>BatteryManager asks for your administrator password to install its lid helper.</string>
</dict></plist>
PLIST
codesign --force --deep --sign - "$APP"
echo "Built $APP"
if [ "${1:-}" = "--install" ]; then
  rm -rf /Applications/BatteryManager.app
  rm -rf /Applications/BatteryKeeper.app   # the app's former name
  cp -R "$APP" /Applications/
  rm -rf "${APP:?}"   # one copy only, so Finder/Spotlight open the installed app
  echo "Installed /Applications/BatteryManager.app"
fi
