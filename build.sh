#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
swift build -c release
APP="airbat.app"
rm -rf "$APP" BatteryBar.app
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp Icon/airbat.icns "$APP/Contents/Resources/"
cp .build/release/BatteryBar "$APP/Contents/MacOS/airbat"
cat > "$APP/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>airbat</string>
  <key>CFBundleDisplayName</key><string>airbat</string>
  <key>CFBundleIdentifier</key><string>local.airbat</string>
  <key>CFBundleExecutable</key><string>airbat</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundleIconFile</key><string>airbat</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
</dict></plist>
EOF
codesign --force --sign - "$APP"
echo "Built $(pwd)/$APP"
