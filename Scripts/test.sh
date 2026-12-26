#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
mkdir -p .build
export CLANG_MODULE_CACHE_PATH="$PWD/.build/modules"
swiftc Sources/Files.swift Tests/Checks.swift -o .build/check
.build/check --trash
swiftc Sources/Files.swift Sources/Encoder.swift Tests/Video.swift -o .build/video
.build/video
