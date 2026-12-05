#!/bin/bash
# Builds Swab.app and the swab command.
#   ./scripts/build-app.sh               builds build/Swab.app and .build/release/swab
#   ./scripts/build-app.sh --install     also copies the app to /Applications and the command to your PATH
#   ./scripts/build-app.sh --install-cli also copies only the command to your PATH
set -euo pipefail
cd "$(dirname "$0")/.."

swift build -c release --product swab
swift build -c release --product SwabApp

APP=build/Swab.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/SwabApp "$APP/Contents/MacOS/Swab"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
# The languages. plutil stops the build on a .strings file with a syntax error.
for lproj in Resources/*.lproj; do
    mkdir -p "$APP/Contents/Resources/$(basename "$lproj")"
    for strings in "$lproj"/*.strings; do
        plutil -convert binary1 -o "$APP/Contents/Resources/$(basename "$lproj")/$(basename "$strings")" "$strings"
    done
done
codesign --force --sign - "$APP"
echo "Built $APP"
echo "Built .build/release/swab"

install_cli() {
    local dest
    if [[ -d /opt/homebrew/bin && -w /opt/homebrew/bin ]]; then
        dest=/opt/homebrew/bin/swab
    elif [[ -d /usr/local/bin && -w /usr/local/bin ]]; then
        dest=/usr/local/bin/swab
    else
        mkdir -p "$HOME/.local/bin"
        dest="$HOME/.local/bin/swab"
    fi
    install -m 755 .build/release/swab "$dest"
    echo "Installed $dest"
}

case "${1:-}" in
    --install)
        pkill -x Swab || true
        rm -rf /Applications/Swab.app
        cp -R "$APP" /Applications/
        open /Applications/Swab.app
        echo "Installed /Applications/Swab.app"
        install_cli
        ;;
    --install-cli)
        install_cli
        ;;
    "")
        ;;
    *)
        echo "Unknown option $1. Use --install or --install-cli." >&2
        exit 2
        ;;
esac
