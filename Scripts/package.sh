#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
bash Scripts/check-version.sh
export PYTHONPATH="$PWD/.build/installer/lib${PYTHONPATH:+:$PYTHONPATH}"
if ! python3 -c "import ds_store, mac_alias" 2>/dev/null; then
    python3 -m pip install --target .build/installer/lib --only-binary=:all: ds-store==1.3.1 mac-alias==2.2.2
fi
bash Scripts/build.sh
app=.build/Phinder.app
version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$app/Contents/Info.plist")
stage=$(mktemp -d .build/package.XXXXXXXX)
mountpoint=""
cleanup() {
    if [[ -n "$mountpoint" ]] && mount | grep -F " on $mountpoint (" >/dev/null; then
        hdiutil detach "$mountpoint" || return 1
    fi
    if mount | grep -F " on $PWD/$stage/" >/dev/null; then
        echo "Mounted image still in $stage, preserving staging directory." >&2
        return 1
    fi
    rm -rf "$stage"
}
trap cleanup EXIT
swift -module-cache-path .build/modules Scripts/Installer.swift "$stage"
tiffutil -cathidpicheck "$stage/background.tiff" "$stage/background@2x.tiff" -out "$stage/background-multi.tiff"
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
    bash Scripts/installer-image.sh "$dir" "Phinder $version $label"
    hdiutil verify -quiet "$dir/app.dmg"
    target="/Volumes/Phinder $version $label"
    [[ ! -e "$target" ]] || exit 1
    hdiutil attach -quiet -readonly -nobrowse -mountpoint "$target" "$dir/app.dmg"
    mountpoint="$target"
    [[ "$(readlink "$mountpoint/Applications")" == /Applications ]]
    python3 Scripts/installer-layout.py "$mountpoint" verify
    cmp "$stage/background-multi.tiff" "$mountpoint/.background/background-multi.tiff"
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
