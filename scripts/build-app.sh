#!/bin/bash
# Builds Swab.app and the swab command.
#   ./scripts/build-app.sh               builds build/Swab.app, with the swab command inside it
#   ./scripts/build-app.sh --install     also copies the app to /Applications and the command to your PATH
#   ./scripts/build-app.sh --install-cli also copies only the command to your PATH
#
# Two settings, both for releases:
#   SWAB_UNIVERSAL=1        builds for Apple silicon and Intel, and joins the two
#   SWAB_SIGN_IDENTITY=...  signs with that identity. The default is an ad hoc signature
set -euo pipefail
cd "$(dirname "$0")/.."

SIGN_IDENTITY="${SWAB_SIGN_IDENTITY:--}"

if [[ "${SWAB_UNIVERSAL:-}" == 1 ]]; then
    # One build per architecture, joined with lipo. This works with the Command
    # Line Tools alone, which a single universal build does not.
    BIN=.build/universal
    mkdir -p "$BIN"
    for arch in arm64 x86_64; do
        swift build -c release --arch "$arch" --product swab
        swift build -c release --arch "$arch" --product SwabApp
    done
    for product in swab SwabApp; do
        lipo -create -output "$BIN/$product" \
            ".build/arm64-apple-macosx/release/$product" \
            ".build/x86_64-apple-macosx/release/$product"
    done
else
    BIN=.build/release
    swift build -c release --product swab
    swift build -c release --product SwabApp
fi

APP=build/Swab.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Helpers" "$APP/Contents/Resources"
cp "$BIN/SwabApp" "$APP/Contents/MacOS/Swab"
# The command rides inside the app, so the disk image and the Homebrew cask
# deliver both. It is not in MacOS/, where "swab" and "Swab" are one name.
cp "$BIN/swab" "$APP/Contents/Helpers/swab"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
# The languages. plutil stops the build on a .strings file with a syntax error.
for lproj in Resources/*.lproj; do
    mkdir -p "$APP/Contents/Resources/$(basename "$lproj")"
    for strings in "$lproj"/*.strings; do
        plutil -convert binary1 -o "$APP/Contents/Resources/$(basename "$lproj")/$(basename "$strings")" "$strings"
    done
done
if [[ "$SIGN_IDENTITY" == - ]]; then
    codesign --force --sign - "$APP/Contents/Helpers/swab"
    codesign --force --sign - "$APP"
else
    # A real identity gets the hardened runtime and a timestamp, which notarization asks for.
    codesign --force --options runtime --timestamp --sign "$SIGN_IDENTITY" "$APP/Contents/Helpers/swab"
    codesign --force --options runtime --timestamp --sign "$SIGN_IDENTITY" "$APP"
fi
echo "Built $APP"
echo "Built $BIN/swab"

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
    install -m 755 "$BIN/swab" "$dest"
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
