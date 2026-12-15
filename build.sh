#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
export SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX.sdk
sdk="/Library/Application Support/Blackmagic Design/DaVinci Resolve/Developer/OpenFX"
if [[ ! -f "$sdk/Support/Library/ofxsCore.cpp" ]]; then
  echo "Cannot find the DaVinci Resolve OpenFX SDK in $sdk" >&2
  exit 1
fi
echo 'be148363bb3d0367f27a80d2d29abe67fdf571a060b0e2824b7e99085470935a  Dependencies-1.4.1.zip' | shasum -a 256 -c -
mkdir -p build dist
work=$(mktemp -d build/motion.XXXXXXXX)
unzip -qo Dependencies-1.4.1.zip -d "$work"
flags=(-std=c++17 -O3 -arch arm64 -mmacosx-version-min=14.0 -fvisibility=hidden -fvisibility-inlines-hidden -I. "-I$work/runtime/include" "-I$sdk/OpenFX-1.4/include" "-I$sdk/Support/include")
pids=()
for src in "$sdk"/Support/Library/ofxs{Core,ImageEffect,Interact,Log,MultiThread,Params,Property,PropertyValidation}.cpp Mesh.cpp Plugin.cpp; do
  clang++ "${flags[@]}" -c "$src" -o "$work/$(basename "${src%.cpp}").o" &
  pids+=("$!")
done
for src in Portrait.mm Styles.mm; do
  clang++ "${flags[@]}" -fobjc-arc -c "$src" -o "$work/${src%.mm}.o"
done
for pid in "${pids[@]}"; do wait "$pid"; done
bundle="$work/LumaMotion149.ofx.bundle"
root="$bundle/Contents"
mkdir -p "$root"/{MacOS,Resources,Frameworks}
cp Info.plist "$root/"
cp "$work"/models/*.onnx Studio.metal Fringe.metal Shared.h "$root/Resources/"
cp -R "$work/licenses" "$root/Resources/"
lib=libonnxruntime.1.22.0.dylib
cp "$work/runtime/lib/$lib" "$root/Frameworks/LumaORT.dylib"
install_name_tool -id '@loader_path/../Frameworks/LumaORT.dylib' "$root/Frameworks/LumaORT.dylib"
codesign -fs - "$root/Frameworks/LumaORT.dylib"
bin="$root/MacOS/LumaMotion149.ofx"
clang++ -bundle "$work"/{Mesh,Portrait,Plugin,Styles,ofxs*}.o -arch arm64 -mmacosx-version-min=14.0 "-L$work/runtime/lib" -lonnxruntime -framework Metal -framework Foundation -framework CoreGraphics -framework ImageIO -framework AVFoundation -framework CoreMedia -framework CoreVideo -Wl,-headerpad_max_install_names -o "$bin"
install_name_tool -change "@rpath/$lib" '@loader_path/../Frameworks/LumaORT.dylib' "$bin"
codesign -fs - "$bundle"
codesign --verify --deep --strict "$bundle"
clang++ "${flags[@]}" Probe.cpp -o "$work/probe"
"$work/probe" "$bin"
ditto -c -k --keepParent "$bundle" dist/LumaMotion-1.4.9-mac-arm64.zip
