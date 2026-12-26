#!/bin/bash
set -euo pipefail
app=${1:?Provide a Phinder.app path}
bin="$app/Contents/MacOS/Phinder"
xcrun lipo "$bin" -verify_arch arm64 x86_64 || { echo "Missing arm64 or x86_64: $bin" >&2; exit 1; }
codesign --verify --all-architectures --strict --deep "$app"
echo "PASS Universal 2 ($(xcrun lipo -archs "$bin")) and signature"
