#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build
export CLANG_MODULE_CACHE_PATH="$PWD/.build/modules"
swiftc -Osize -whole-module-optimization -swift-version 5 Sources/{Language,Files,Workspace,Layout}.swift Tests/BrowserBenchmark.swift -o .build/benchmark
.build/benchmark
