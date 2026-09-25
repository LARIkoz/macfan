#!/bin/sh
# Build a double-clickable MacFanBar.app (LSUIElement: menu-bar only, no dock).
set -eu
cd "$(dirname "$0")"
swift build -c release
APP="MacFanBar.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/MacFanBar "$APP/Contents/MacOS/"
cp .build/release/macfan "$APP/Contents/MacOS/"
cat > "$APP/Contents/Info.plist" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleExecutable</key><string>MacFanBar</string>
  <key>CFBundleIdentifier</key><string>local.macfan.bar</string>
  <key>CFBundleName</key><string>MacFanBar</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>0.1.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
EOF
echo "built $APP"
