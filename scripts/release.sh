#!/bin/zsh
# Builds dist/Afterglow.dmg for Apple silicon and Intel, without touching dist/Afterglow.app.
# The app is signed ad hoc and isn't notarized, which needs a paid Developer ID.
set -euo pipefail
cd "${0:A:h}/.."
flags=(-c release --arch arm64 --arch x86_64)
swift build $flags
bin=$(swift build $flags --show-bin-path)
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
app="$stage/image/Afterglow.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" dist
cp Resources/Info.plist "$app/Contents/"
cp Resources/AppIcon.icns "$app/Contents/Resources/"
cp "$bin/Afterglow" "$app/Contents/MacOS/"
strip -S -x "$app/Contents/MacOS/Afterglow"
lipo "$app/Contents/MacOS/Afterglow" -verify_arch arm64 x86_64
# No hardened runtime: it would block asking Spotify for the cover unless the app had an entitlement.
codesign --force --sign - "$app"
codesign --verify --strict --all-architectures "$app"
ln -s /Applications "$stage/image/Applications"
hdiutil create -quiet -fs HFS+ -format UDZO -volname Afterglow -srcfolder "$stage/image" "$stage/Afterglow.dmg"
hdiutil verify -quiet "$stage/Afterglow.dmg"
mv "$stage/Afterglow.dmg" dist/
cd dist
shasum -a 256 Afterglow.dmg | tee Afterglow.dmg.sha256
