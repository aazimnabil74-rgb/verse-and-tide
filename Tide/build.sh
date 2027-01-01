#!/bin/bash
# Builds Tide.app for Apple and Intel Macs, plus download/Tide.dmg.   --install also puts it in /Applications
set -euo pipefail
cd "$(dirname "$0")"
WORK="$(mktemp -d)"; trap 'rm -rf "$WORK"' EXIT
for a in arm64 x86_64; do
    swiftc -O -parse-as-library -module-name Tide -target "$a-apple-macos14.0" Sources/*.swift -o "$WORK/$a" & pids+=($!)
done
for p in "${pids[@]}"; do wait "$p"; done

rm -rf Tide.app; mkdir -p Tide.app/Contents/MacOS Tide.app/Contents/Resources download
lipo -create "$WORK/arm64" "$WORK/x86_64" -output Tide.app/Contents/MacOS/Tide
strip -S -x Tide.app/Contents/MacOS/Tide
cp Resources/AppIcon.icns Tide.app/Contents/Resources/
cat > Tide.app/Contents/Info.plist <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
    <key>CFBundleName</key><string>Tide</string>
    <key>CFBundleIdentifier</key><string>local.tide.keyboard</string>
    <key>CFBundleExecutable</key><string>Tide</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundleShortVersionString</key><string>1.0</string>
    <key>CFBundleVersion</key><string>1</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>LSUIElement</key><true/>
</dict></plist>
PLIST
codesign --force --sign - Tide.app

mkdir "$WORK/dmg"; cp -R Tide.app "$WORK/dmg/"; ln -s /Applications "$WORK/dmg/Applications"
hdiutil create -quiet -volname Tide -srcfolder "$WORK/dmg" -ov -format UDZO download/Tide.dmg
echo "Built Tide.app and download/Tide.dmg"
if [[ "${1:-}" == "--install" ]]; then
    osascript -e 'if application "Tide" is running then quit app "Tide"' 2>/dev/null || true
    sleep 1; rm -rf /Applications/Tide.app; cp -R Tide.app /Applications/; open /Applications/Tide.app
    echo "Installed."
fi
