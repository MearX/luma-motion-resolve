#!/bin/bash
set -euo pipefail
if [[ $# -lt 1 || $# -gt 2 || ! -f "$1" ]]; then
    echo 'Usage: bash tests/footage.sh input.mov [frame_count]' >&2
    exit 1
fi
source_file=tests/Footage.mm
size=1920:1080
if [[ "${COMPARE_4K:-0}" == 1 ]]; then
    source_file=tests/Compare4K.mm
    size=3840:2160
fi
input="$(cd "$(dirname "$1")" && pwd)/$(basename "$1")"
limit=()
if [[ $# -ge 2 ]]; then limit=(-frames:v "$2"); fi
cd "$(dirname "$0")/.."
mkdir -p build
dir=$(mktemp -d "$PWD/build/footage.XXXXXXXX")
echo 'be148363bb3d0367f27a80d2d29abe67fdf571a060b0e2824b7e99085470935a  Dependencies-1.4.1.zip' | shasum -a 256 -c -
unzip -qo Dependencies-1.4.1.zip -d "$dir"
cp Shared.h Studio.metal Fringe.metal "$dir/models/"
clang++ -std=c++17 -I. -I"$dir/runtime/include" -O3 -fobjc-arc "$source_file" Mesh.cpp \
    -L"$dir/runtime/lib" -Wl,-rpath,@executable_path/runtime/lib -lonnxruntime \
    -framework Metal -framework Foundation -o "$dir/scan"
decode(){
    ffmpeg -v error -threads 3 -i "$input" -an -filter_threads 2 \
        -vf "scale=$size:flags=bilinear:force_original_aspect_ratio=decrease,pad=$size:(ow-iw)/2:(oh-ih)/2,vflip" \
        ${limit[@]+"${limit[@]}"} -fps_mode passthrough -pix_fmt rgba -f rawvideo -
}
decode | "$dir/scan" "$dir/models" > "$dir/frames.csv"
if [[ "${COMPARE_4K:-0}" == 1 ]]; then
    awk -F, 'NR>1{miss+=($2==0);held+=($3>0)}
    NR>13{t+=$4; slow+=($4>1000/30); if($4>peak)peak=$4}
    END{printf "Frames %d, missing %d, propagated %d\n",NR-1,miss,held
        if(NR>13)printf "After warmup, mean %.2f ms, peak %.2f ms, over 33.33ms %d\n",t/(NR-13),peak,slow}' "$dir/frames.csv"
else
    awk -F, 'NR>1{miss+=($2==0); held+=($3>0); if(prev>0 && $6>0){d=$6-prev;if(d<0)d=-d;if(d>peak){peak=d;at=$1}}prev=$6}
    END{printf "Frames %d, missing %d, propagated %d, largest chin step %.2f px at frame %d\n", NR-1,miss,held,peak,at}' "$dir/frames.csv"
fi
echo "$dir/frames.csv"
