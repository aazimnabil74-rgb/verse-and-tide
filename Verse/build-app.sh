#!/bin/bash
# Builds Verse.app (a proper macOS app bundle) from this Swift package.
set -euo pipefail
cd "$(dirname "$0")"

swift build -c release
APP="Verse.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/Verse "$APP/Contents/MacOS/Verse"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>Verse</string>
    <key>CFBundleDisplayName</key><string>Verse</string>
    <key>CFBundleIdentifier</key><string>local.verse.lyrics</string>
    <key>CFBundleExecutable</key><string>Verse</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>LSApplicationCategoryType</key><string>public.app-category.music</string>
    <key>CFBundleShortVersionString</key><string>1.1</string>
    <key>CFBundleVersion</key><string>2</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>NSHighResolutionCapable</key><true/>
    <key>NSAppleEventsUsageDescription</key>
    <string>Verse reads the current song from Spotify to show its lyrics and artwork.</string>
    <key>NSAudioCaptureUsageDescription</key>
    <string>Verse listens to Spotify's sound so your keyboard light can follow the beat. Nothing is recorded or saved.</string>
</dict>
</plist>
PLIST

codesign --force --deep --sign - "$APP"
echo "Built $(pwd)/$APP"

# ./build-app.sh --install  -> replaces /Applications/Verse.app and opens it
if [[ "${1:-}" == "--install" ]]; then
    osascript -e 'quit app "Verse"' 2>/dev/null || true
    sleep 1
    rm -rf /Applications/Verse.app
    cp -R "$APP" /Applications/
    touch /Applications/Verse.app   # refresh the Dock/Finder icon
    open /Applications/Verse.app
    echo "Installed to /Applications and launched."
fi
