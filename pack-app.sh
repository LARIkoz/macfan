#!/bin/sh
# Build MacFanBar.app (LSUIElement: menu bar only, no Dock icon).
# Bundle id stays local.macfan.menu. local.macfan.bar is blocked by
# Control Center (see lessons.md, 2026-10-05). Always launch this .app,
# never .build/release/MacFanBar.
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
  <key>CFBundleIdentifier</key><string>local.macfan.menu</string>
  <key>CFBundleName</key><string>MacFan</string>
  <key>CFBundleDisplayName</key><string>MacFan</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>0.1.0</string>
  <key>LSUIElement</key><true/>
  <key>CFBundleVersion</key><string>0.1.0</string>
  <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
EOF
# Linker-signed binaries leave Info.plist unbound, so Control Center cannot
# map the process to the bundle id and hides the menu-bar item.
codesign --force --sign - "$APP/Contents/MacOS/macfan"
codesign --force --sign - "$APP"
echo "built $APP"
