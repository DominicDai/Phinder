#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export CLANG_MODULE_CACHE_PATH="$PWD/.build/modules"
app=.build/Phinder.app
minimum=$(/usr/libexec/PlistBuddy -c 'Print :LSMinimumSystemVersion' Info.plist)
mkdir -p "$app/Contents"/{MacOS,Resources}
for cpu in arm64 x86_64; do
    echo "Compiling $cpu for macOS $minimum"
    swiftc -target "$cpu-apple-macosx$minimum" -swift-version 5 -parse-as-library -Osize -whole-module-optimization -Xlinker -dead_strip \
        Sources/*.swift -o ".build/Phinder-$cpu"
done
xcrun lipo -create .build/Phinder-arm64 .build/Phinder-x86_64 -output "$app/Contents/MacOS/Phinder"
cp Info.plist "$app/Contents/"
cp -R Resources/*.lproj "$app/Contents/Resources/"
swift Scripts/Icon.swift
codesign --force --sign - "$app"
bash Scripts/verify-app.sh "$app"
swift Tests/LanguageChecks.swift "$app/Contents/Resources"
