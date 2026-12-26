#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Info.plist)
build=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' Info.plist)
grep -Fq "当前版本 $version " README.md &&
grep -Fq "当前版本 ${version}（构建 ${build}）" docs/PRODUCT.md &&
grep -Fq "### $version ·" docs/PRODUCT.md || {
    echo "请同步 Info.plist、README.md 和 docs/PRODUCT.md 的版本及迭代记录" >&2
    exit 1
}
echo "PASS Phinder $version ($build) documentation"
