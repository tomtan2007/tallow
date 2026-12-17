#!/bin/sh
# Installs or updates Tallow:
#   curl -fsSL https://raw.githubusercontent.com/tomtan2007/tallow/main/install.sh | sh
# Set TALLOW_DIR to install somewhere other than Applications.
set -eu

fail() { echo "Tallow wasn't installed: $1" >&2; exit 1; }

is_tallow() { [ "$(/usr/bin/defaults read "$1/Contents/Info" CFBundleIdentifier 2>/dev/null)" = local.tallow.timer ]; }

# In a function, so that a download cut short runs nothing.
main() {
    [ "$(uname -s)" = Darwin ] || fail "it only runs on a Mac."
    [ "$(sw_vers -productVersion | cut -d. -f1)" -ge 14 ] || fail "it needs macOS 14 or later."

    dir=${TALLOW_DIR:-/Applications}
    [ -n "${TALLOW_DIR:-}" ] || [ -w "$dir" ] || dir="$HOME/Applications"
    mkdir -p "$dir"
    app="$dir/Tallow.app"
    if [ -e "$app" ] && ! is_tallow "$app"; then fail "$app is a different app."; fi

    # Beside the destination, so the last step is a quick rename.
    tmp=$(mktemp -d "$dir/.tallow.XXXXXX")
    trap 'rm -rf "$tmp"' EXIT
    trap 'exit 1' HUP INT TERM

    echo "Downloading Tallow..."
    curl -fsSL --proto '=https' -o "$tmp/Tallow.zip" https://github.com/tomtan2007/tallow/releases/latest/download/Tallow.zip ||
        fail "the download didn't finish. Check your connection and try again."
    ditto -x -k "$tmp/Tallow.zip" "$tmp" || fail "the download is damaged. Try again."
    { is_tallow "$tmp/Tallow.app" && codesign --verify --strict "$tmp/Tallow.app" 2>/dev/null; } || fail "the download is damaged. Try again."

    # A running timer picks up where it should be when Tallow reopens.
    if pkill -f "^$app/Contents/MacOS/Tallow"; then sleep 1; fi
    [ ! -e "$app" ] || mv "$app" "$tmp/old.app"
    if ! mv "$tmp/Tallow.app" "$app"; then
        [ ! -e "$tmp/old.app" ] || mv "$tmp/old.app" "$app"
        fail "couldn't write to $dir."
    fi

    echo "Installed $app"
    echo "Look for the small pill in your menu bar."
    open "$app"
}

main
