#!/bin/bash
set -euo pipefail
app=${1:?Provide a Phinder.app path}
bin="$app/Contents/MacOS/Phinder"
actual=$(xcrun lipo -archs "$bin")
expected=${2:-universal}
case "$expected:$actual" in
    "universal:arm64 x86_64"|"universal:x86_64 arm64"|arm64:arm64|x86_64:x86_64) ;;
    *) echo "Expected $expected, found $actual" >&2; exit 1 ;;
esac
codesign --verify --all-architectures --strict --deep "$app"
echo "PASS $actual and signature"
