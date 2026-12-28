#!/bin/zsh
# Builds dist/Afterglow.app. A stable signing identity keeps the audio permission across rebuilds.
set -euo pipefail
cd "${0:A:h}/.."
swift build -c release
app=dist/Afterglow.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp Resources/AppIcon.icns "$app/Contents/Resources/"
cp .build/release/Afterglow "$app/Contents/MacOS/Afterglow"
cp Resources/Info.plist "$app/Contents/"
identity=$(security find-identity -v -p codesigning | awk '/Apple Development/ {print $2; exit}')
codesign --force --sign "${identity:--}" "$app"
echo "Built $PWD/$app"
