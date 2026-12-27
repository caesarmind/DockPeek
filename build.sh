#!/bin/zsh
# Builds DockPeek.app next to this script.
set -e
cd "${0:A:h}"
A=DockPeek.app/Contents
mkdir -p $A/MacOS
swiftc -O -swift-version 5 -target arm64-apple-macos14.0 Sources/*.swift -o $A/MacOS/DockPeek
cat > $A/Info.plist <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>local.dockpeek.app</string>
<key>CFBundleName</key><string>DockPeek</string>
<key>CFBundleExecutable</key><string>DockPeek</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.1</string>
<key>CFBundleVersion</key><string>2</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>LSUIElement</key><true/>
</dict></plist>
P
codesign --force --sign - DockPeek.app
