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
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>wtf.cryo.afterglow</string>
<key>CFBundleName</key><string>Afterglow</string>
<key>CFBundleExecutable</key><string>Afterglow</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.1.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>15.0</string>
<key>LSUIElement</key><true/>
<key>NSAppleEventsUsageDescription</key><string>Afterglow asks Spotify for the current album cover, to match its colours.</string>
<key>NSAudioCaptureUsageDescription</key><string>Afterglow listens to Spotify so the light can follow the beat. Nothing is recorded.</string>
</dict></plist>
PLIST
identity=$(security find-identity -v -p codesigning | awk '/Apple Development/ {print $2; exit}')
codesign --force --sign "${identity:--}" "$app"
echo "Built $PWD/$app"
