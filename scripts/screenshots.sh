#!/bin/zsh
# Regenerates docs/ from the real shader. Needs ffmpeg.
set -euo pipefail
cd "${0:A:h}/.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
swift build -c release
.build/release/Afterglow --render "$work"
mkdir -p docs
ffmpeg -v error -y -framerate 20 -i "$work/frames/%03d.png" \
  -vf "scale=800:-1:flags=lanczos,split[a][b];[a]palettegen=max_colors=160[p];[b][p]paletteuse=dither=bayer:bayer_scale=4" docs/glow.gif
inputs=()
for name in ember ice neon aurora rainbow moonlight; do inputs+=(-i "$work/$name.png"); done
ffmpeg -v error -y $inputs -filter_complex \
  "$(for i in 0 1 2 3 4 5; do printf '[%d]scale=640:-1:flags=lanczos,pad=iw+16:ih+16:8:8:0x0d1117[s%d];' $i $i; done)[s0][s1][s2][s3][s4][s5]xstack=inputs=6:layout=0_0|w0_0|w0+w1_0|0_h0|w0_h0|w0+w1_h0" \
  -update 1 -frames:v 1 docs/palettes.png
ls -lh docs
