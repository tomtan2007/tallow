#!/bin/sh
# Builds build/Tallow.app. With --release, for Intel and Apple silicon, and zipped for download.
set -eu
cd "$(dirname "$0")"
res=Sources/Tallow/Resources
app=build/Tallow.app

[ -f "$res/nail.wav" ] || python3 Tools/make_sounds.py "$res"
if [ ! -f "$res/Tallow.icns" ]; then
    swift Tools/make_icon.swift build/Tallow.iconset
    iconutil -c icns build/Tallow.iconset -o "$res/Tallow.icns"
fi

archs=
[ "${1:-}" != --release ] || archs="--arch arm64 --arch x86_64"
# $archs is left unquoted to pass as separate words.
swift build -c release $archs
bin=$(swift build -c release $archs --show-bin-path)
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$bin/Tallow" "$app/Contents/MacOS/"
cp "$res/Info.plist" "$app/Contents/"
cp "$res"/*.wav "$res/Tallow.icns" "$app/Contents/Resources/"
codesign --force --sign - "$app"
echo "Built $PWD/$app"
if [ -n "$archs" ]; then
    rm -f build/Tallow.zip
    ditto -c -k --norsrc --noextattr --keepParent "$app" build/Tallow.zip
    echo "Zipped $PWD/build/Tallow.zip"
fi
