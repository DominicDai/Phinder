#!/bin/bash
# Takes keyboard focus. Run separately on a logged-in Mac.
set -euo pipefail
cd "$(dirname "$0")/.."
app=.build/SearchToolbarCheck.app
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp -R Resources/*.lproj "$app/Contents/Resources/"
cp Info.plist "$app/Contents/"
swiftc -target "$(uname -m)-apple-macosx15.0" -swift-version 5 -parse-as-library -DSEARCH_TOOLBAR_CHECK \
    Sources/*.swift Tests/ToolbarSearchChecks.swift -o "$app/Contents/MacOS/Phinder"
for language in zh-Hans en; do
    echo "Testing $language"
    /usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier app.phinder.check.$language.$(uuidgen)" "$app/Contents/Info.plist"
    codesign --force --sign - "$app"
    "$app/Contents/MacOS/Phinder" -interfaceLanguage "$language" -browser.reopen NO
done
