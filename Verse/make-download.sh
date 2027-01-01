#!/bin/bash
# Builds a universal (Apple silicon + Intel) Verse and packages it as download/Verse.dmg
set -euo pipefail
cd "$(dirname "$0")"

for arch in arm64 x86_64; do
    # The prefix maps keep this Mac's folder names out of the app.
    swift build -c release --triple "$arch-apple-macosx14.0" --scratch-path ".build/universal-$arch" \
        -Xswiftc -file-prefix-map -Xswiftc "$PWD=." -Xswiftc -debug-prefix-map -Xswiftc "$PWD=."
done

bash build-app.sh                    # makes Verse.app with its Info.plist and icon
lipo -create -output Verse.app/Contents/MacOS/Verse \
    "$(swift build -c release --triple arm64-apple-macosx14.0 --scratch-path .build/universal-arm64 --show-bin-path)/Verse" \
    "$(swift build -c release --triple x86_64-apple-macosx14.0 --scratch-path .build/universal-x86_64 --show-bin-path)/Verse"
strip -S -x Verse.app/Contents/MacOS/Verse
codesign --force --deep --sign - Verse.app

STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
cp -R Verse.app "$STAGE/"
ln -s /Applications "$STAGE/Applications"
mkdir -p download
hdiutil create -volname Verse -srcfolder "$STAGE" -ov -format UDZO download/Verse.dmg
echo "Made $PWD/download/Verse.dmg"
