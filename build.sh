#!/bin/bash
# Builds Mishti.app and installs it in ~/Applications
set -euo pipefail
cd "$(dirname "$0")"
APP=build/Mishti.app
rm -rf "$APP"; mkdir -p "$APP/Contents/MacOS"
swiftc -swift-version 5 -O ${EXTRA:-} Sources/*.swift -o "$APP/Contents/MacOS/Mishti"
cat > "$APP/Contents/Info.plist" <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>local.mishti.companion</string>
<key>CFBundleName</key><string>Mishti</string>
<key>CFBundleExecutable</key><string>Mishti</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>LSUIElement</key><true/>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
P
codesign --force --sign - "$APP"
if [ "${1:-}" = "--install" ]; then
  mkdir -p ~/Applications; rm -rf ~/Applications/Mishti.app; cp -R "$APP" ~/Applications/
  echo "Installed in ~/Applications/Mishti.app"
fi
