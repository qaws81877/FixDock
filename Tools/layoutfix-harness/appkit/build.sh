#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 FixDock contributors
set -eu
cd "$(dirname "$0")"
APP="build/LayoutFixProbe.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
swiftc -O -o "$APP/Contents/MacOS/LayoutFixProbe" Probe.swift -framework AppKit -framework Network
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0">
<dict>
  <key>CFBundleExecutable</key>
  <string>LayoutFixProbe</string>
  <key>CFBundleIdentifier</key>
  <string>io.github.qaws81877.fixdock.layoutfixprobe</string>
  <key>CFBundleName</key>
  <string>LayoutFix Probe (AppKit)</string>
  <key>CFBundleDisplayName</key>
  <string>LayoutFix Probe (AppKit)</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleShortVersionString</key>
  <string>1.0</string>
  <key>CFBundleVersion</key>
  <string>1</string>
  <key>CFBundleInfoDictionaryVersion</key>
  <string>6.0</string>
  <key>LSMinimumSystemVersion</key>
  <string>14.0</string>
  <key>NSHighResolutionCapable</key>
  <true/>
  <key>NSPrincipalClass</key>
  <string>NSApplication</string>
  <key>NSHumanReadableCopyright</key>
  <string>Copyright (C) 2026 FixDock contributors</string>
</dict>
</plist>
PLIST
codesign --force --sign - --timestamp=none "$APP"
