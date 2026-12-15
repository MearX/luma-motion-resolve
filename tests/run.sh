#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
dir=$(mktemp -d build/tests.XXXXXXXX)
clang++ -std=c++17 -I. tests/Tracking.cpp -o "$dir/tracking"
"$dir/tracking"
clang++ -std=c++17 -fobjc-arc -I. tests/Presets.mm Styles.mm -framework Foundation -o "$dir/presets"
"$dir/presets" "$dir"
if [[ "${1:-}" == "--metal" ]]; then
    clang++ -std=c++17 -fobjc-arc tests/Texture.mm -framework Metal -framework Foundation -o "$dir/texture"
    "$dir/texture"
fi
