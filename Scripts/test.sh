#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
bash Scripts/check-version.sh
mkdir -p .build
export CLANG_MODULE_CACHE_PATH="$PWD/.build/modules"
minimum=$(/usr/libexec/PlistBuddy -c 'Print :LSMinimumSystemVersion' Info.plist)
if [ "$#" -eq 0 ]; then set -- "$(uname -m)"; fi
for cpu in "$@"; do
    case "$cpu" in arm64|x86_64) ;; *) echo "Unsupported CPU: $cpu" >&2; exit 2;; esac
    echo "Testing $cpu on $(uname -m)"
    dir=".build/tests-$cpu"
    mkdir -p "$dir"
    flags=(-target "$cpu-apple-macosx$minimum" -swift-version 5)
    swiftc "${flags[@]}" Sources/Language.swift Sources/Preferences.swift Tests/PreferencesChecks.swift -o "$dir/preferences"
    "$dir/preferences"
    swiftc "${flags[@]}" Sources/Language.swift Sources/Architecture.swift Tests/ArchitectureChecks.swift -o "$dir/architecture"
    if [[ "$cpu" == x86_64 && "$(uname -m)" == arm64 ]]; then
        "$dir/architecture" --translated
    else
        "$dir/architecture"
    fi
    swiftc "${flags[@]}" Sources/Language.swift Sources/{Architecture,About}.swift Tests/AboutChecks.swift -o "$dir/about"
    "$dir/about"
    swiftc "${flags[@]}" Sources/Language.swift Sources/Files.swift Tests/Checks.swift -o "$dir/check"
    "$dir/check" --trash
    swiftc "${flags[@]}" Sources/Language.swift Sources/{Files,Encoder,PlaybackView,Workshop,Export,Preferences,Selection,Workspace,Layout,Thumbnail,VideoHover,PhotoView,MediaStatus}.swift Tests/Video.swift -o "$dir/video"
    "$dir/video"
    swiftc "${flags[@]}" Sources/Language.swift Sources/{Files,PhotoView,MediaStatus}.swift Tests/PhotoChecks.swift -o "$dir/photo"
    "$dir/photo"
    swiftc "${flags[@]}" Sources/Language.swift Sources/{Files,Workspace,Layout}.swift Tests/LayoutChecks.swift -o "$dir/layout"
    "$dir/layout"
    swiftc "${flags[@]}" Sources/{Language,Files,Workspace,Layout,Volumes}.swift Tests/VolumeChecks.swift -o "$dir/volume"
    "$dir/volume"
    swiftc "${flags[@]}" Sources/{Language,Files,Workspace,Layout}.swift Tests/ResizeChecks.swift -o "$dir/resize"
    "$dir/resize"
    swiftc "${flags[@]}" Sources/{Language,Files,Workspace,Layout,Preferences,Session}.swift Tests/SessionChecks.swift -o "$dir/session"
    "$dir/session"
    swiftc "${flags[@]}" Sources/{Language,Files,Workspace,Layout}.swift Tests/InteractionChecks.swift -o "$dir/interactions"
    "$dir/interactions"
    swiftc "${flags[@]}" Sources/{Language,Files,Workspace,Layout,RenameField}.swift Tests/RenameChecks.swift -o "$dir/rename"
    "$dir/rename"
    swiftc "${flags[@]}" Sources/{Language,BrowserControls}.swift Tests/SearchChecks.swift -o "$dir/search"
    "$dir/search"
    swiftc "${flags[@]}" Sources/Language.swift Sources/{Files,Thumbnail}.swift Tests/ThumbnailChecks.swift -o "$dir/thumbnail"
    "$dir/thumbnail"
done
