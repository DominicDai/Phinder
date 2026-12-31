#!/bin/bash
set -euo pipefail
dir=$1
volume=$2
mount="/Volumes/$volume"
[[ ! -e "$mount" ]] || { echo "Eject $volume before packaging" >&2; exit 1; }
mkdir -p "$dir/unpacked/.background"
cp "$dir/../background-multi.tiff" "$dir/unpacked/.background/"
hdiutil create -quiet -fs HFS+ -format UDRW -volname "$volume" -srcfolder "$dir/unpacked" "$dir/write.dmg"
hdiutil attach -quiet -readwrite -nobrowse -mountpoint "$mount" "$dir/write.dmg"
trap 'hdiutil detach -quiet "$mount"' EXIT
python3 Scripts/installer-layout.py "$mount" write
hdiutil detach -quiet "$mount"
trap - EXIT
hdiutil convert -quiet "$dir/write.dmg" -format UDZO -o "$dir/app.dmg"
