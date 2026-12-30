#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
swift build -c release
app="dist/QuotaBar.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" .build/AppIcon.iconset
swift Scripts/Icon.swift
iconutil -c icns .build/AppIcon.iconset -o "$app/Contents/Resources/AppIcon.icns"
cp Resources/Info.plist "$app/Contents/"
cp Resources/provider.mjs "$app/Contents/Resources/"
cp "$(swift build -c release --show-bin-path)/QuotaBar" "$app/Contents/MacOS/"
plutil -lint "$app/Contents/Info.plist"
codesign --force --sign - --options runtime "$app"
codesign --verify --strict "$app"
