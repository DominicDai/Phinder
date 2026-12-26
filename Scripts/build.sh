#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
export CLANG_MODULE_CACHE_PATH="$PWD/.build/modules"
app=.build/Phinder.app/Contents
mkdir -p "$app"/{MacOS,Resources}
swiftc -target "$(uname -m)-apple-macosx15.0" -swift-version 5 -parse-as-library Sources/*.swift -o "$app/MacOS/Phinder"
cp Info.plist "$app/"
swift Scripts/Icon.swift
codesign --force --sign - .build/Phinder.app
