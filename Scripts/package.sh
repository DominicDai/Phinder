#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
bash Scripts/check-version.sh
bash Scripts/build.sh
app=.build/Phinder.app
version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$app/Contents/Info.plist")
stage=$(mktemp -d .build/package.XXXXXXXX)
trap 'rm -rf "$stage"' EXIT
archive=".build/Phinder-$version-Universal.zip"
ditto -c -k --keepParent "$app" "$stage/app.zip"
unzip -tq "$stage/app.zip"
ditto -x -k "$stage/app.zip" "$stage/unpacked"
bash Scripts/verify-app.sh "$stage/unpacked/Phinder.app"
cmp "$app/Contents/MacOS/Phinder" "$stage/unpacked/Phinder.app/Contents/MacOS/Phinder"
mv "$stage/app.zip" "$archive"
shasum -a 256 "$archive"
