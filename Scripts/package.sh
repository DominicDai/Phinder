#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
bash Scripts/check-version.sh
bash Scripts/build.sh
app=.build/Phinder.app
version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$app/Contents/Info.plist")
stage=$(mktemp -d .build/package.XXXXXXXX)
trap 'rm -rf "$stage"' EXIT
for cpu in arm64 x86_64; do
    case "$cpu" in
        arm64) label=AppleSilicon ;;
        x86_64) label=Intel ;;
    esac
    archive=".build/Phinder-$version-$label-$cpu.zip"
    dir="$stage/$cpu"
    thin="$dir/Phinder.app"
    mkdir "$dir"
    ditto --arch "$cpu" --norsrc --noextattr "$app" "$thin"
    codesign --force --sign - "$thin"
    ditto -c -k --keepParent --norsrc --noextattr "$thin" "$dir/app.zip"
    unzip -tq "$dir/app.zip"
    ditto -x -k "$dir/app.zip" "$dir/unpacked"
    restored="$dir/unpacked/Phinder.app"
    bash Scripts/verify-app.sh "$restored" "$cpu"
    cmp "$app/Contents/Info.plist" "$restored/Contents/Info.plist"
    cmp "$thin/Contents/MacOS/Phinder" "$restored/Contents/MacOS/Phinder"
    mv "$dir/app.zip" "$archive"
    shasum -a 256 "$archive"
done
