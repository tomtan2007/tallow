#!/bin/sh
# Builds build/Tallow.app.
set -eu
cd "$(dirname "$0")"
res=Sources/Tallow/Resources
app=build/Tallow.app

[ -f "$res/nail.wav" ] || python3 Tools/make_sounds.py "$res"
if [ ! -f "$res/Tallow.icns" ]; then
    swift Tools/make_icon.swift build/Tallow.iconset
    iconutil -c icns build/Tallow.iconset -o "$res/Tallow.icns"
fi

swift build -c release
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp .build/release/Tallow "$app/Contents/MacOS/"
cp "$res/Info.plist" "$app/Contents/"
cp "$res"/*.wav "$res/Tallow.icns" "$app/Contents/Resources/"
codesign --force --sign - "$app"
echo "Built $PWD/$app"
