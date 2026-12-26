#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
bash Scripts/check-version.sh
mkdir -p .build
export CLANG_MODULE_CACHE_PATH="$PWD/.build/modules"
swiftc Sources/Files.swift Tests/Checks.swift -o .build/check
.build/check --trash
swiftc Sources/Files.swift Sources/Encoder.swift Tests/Video.swift -o .build/video
.build/video
swiftc Sources/{Files,Workspace,Layout}.swift Tests/LayoutChecks.swift -o .build/layout
.build/layout
