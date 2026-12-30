#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
app="${1:?Supply a signed and notarized QuotaBar.app}"
version=$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")
image="dist/QuotaBar-$version.dmg"
mkdir -p dist .build
codesign --verify --deep --strict "$app"
xcrun stapler validate "$app"
spctl --assess --type execute --verbose=2 "$app"
dmgbuild -s Scripts/dmg.py -D "app=$app" "QuotaBar" "$image"
hdiutil verify "$image"
(cd dist && shasum -a 256 "QuotaBar-$version.dmg" > "QuotaBar-$version.dmg.sha256")
