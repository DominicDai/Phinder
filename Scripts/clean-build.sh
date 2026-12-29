#!/bin/bash
# Preview by default. Run only while builds and packaging are idle.
set -euo pipefail
cd "$(dirname "$0")/.."
case "$*" in
    ""|--apply) ;;
    *) echo "Usage: bash Scripts/clean-build.sh [--apply]" >&2; exit 2 ;;
esac
for path in .build/modules .build/{release-047,release-048,stable-048}/.build/modules \
    .build/installer/{test,next,visual,Install.gif,previous-guide.gif}; do
    [[ -e "$path" ]] || continue
    if [[ "$(cd "$(dirname "$path")" && pwd -P)/$(basename "$path")" != "$(pwd -P)/$path" || -L "$path" ]]; then
        echo "Skipping redirected path: $path" >&2
        continue
    fi
    du -sh "$path"
    if [[ "${1:-}" == --apply ]]; then rm -rf -- "$path"; fi
done
