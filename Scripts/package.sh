#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
bash Scripts/check-version.sh
bash Scripts/build.sh
app=.build/Phinder.app
codesign --verify --strict --deep "$app"
version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$app/Contents/Info.plist")
archive=".build/Phinder-$version.zip"
ditto -c -k --keepParent "$app" "$archive"
unzip -tq "$archive"
shasum -a 256 "$archive"
