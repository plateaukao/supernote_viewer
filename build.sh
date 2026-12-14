#!/bin/sh
set -eu
cd "$(dirname "$0")"

app="build/Supernote Viewer.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
xcrun swiftc -swift-version 6 -enable-bare-slash-regex -O -target "$(uname -m)-apple-macosx14.0" \
    -module-cache-path "$PWD/build/ModuleCache" Note.swift Viewer.swift -o "$app/Contents/MacOS/SupernoteViewer"
cp Info.plist "$app/Contents/Info.plist"
cp AppIcon.icns "$app/Contents/Resources/AppIcon.icns"

if [ -n "${SIGNING_IDENTITY:-}" ]; then
    codesign --force --options runtime --timestamp --sign "$SIGNING_IDENTITY" "$app"
else
    codesign --force --sign - "$app"
fi
codesign --verify --strict "$app"
