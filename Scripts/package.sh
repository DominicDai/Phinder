#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
bash Scripts/check-version.sh
bash Scripts/build.sh
app=.build/Phinder.app
version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$app/Contents/Info.plist")
stage=$(mktemp -d .build/package.XXXXXXXX)
mountpoint=""
cleanup() {
    if [[ -n "$mountpoint" ]] && mount | grep -F " on $mountpoint (" >/dev/null; then
        hdiutil detach "$mountpoint" || return 1
    fi
    rm -rf "$stage"
}
trap cleanup EXIT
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

    # Build the image from the verified ZIP contents so both downloads match.
    ln -s /Applications "$dir/unpacked/Applications"
    hdiutil create -quiet -fs HFS+ -format UDZO -volname "Phinder $version $label" \
        -srcfolder "$dir/unpacked" "$dir/app.dmg"
    hdiutil verify -quiet "$dir/app.dmg"
    mountpoint="$PWD/$dir/mounted"
    mkdir "$mountpoint"
    hdiutil attach -quiet -readonly -nobrowse -mountpoint "$mountpoint" "$dir/app.dmg"
    [[ "$(readlink "$mountpoint/Applications")" == /Applications ]]
    ditto "$mountpoint/Phinder.app" "$dir/installed/Phinder.app"
    hdiutil detach -quiet "$mountpoint"
    mountpoint=""
    bash Scripts/verify-app.sh "$dir/installed/Phinder.app" "$cpu"
    diff -qr "$restored" "$dir/installed/Phinder.app"
    echo "PASS $cpu DMG install copy and Applications link"
    image="${archive%.zip}.dmg"
    mv "$dir/app.dmg" "$image"
    mv "$dir/app.zip" "$archive"
    shasum -a 256 "$image" "$archive"
done
