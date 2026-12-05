#!/bin/bash
# Builds Faxina.app and the faxina CLI.
#   ./scripts/build-app.sh              # gera build/Faxina.app e o binário do CLI
#   ./scripts/build-app.sh --install    # instala o app em /Applications e o CLI no PATH
#   ./scripts/build-app.sh --install-cli
set -euo pipefail
cd "$(dirname "$0")/.."

swift build -c release --product Faxina
swift build -c release --product faxina-cli

APP=build/Faxina.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/Faxina "$APP/Contents/MacOS/Faxina"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
codesign --force --sign - "$APP"
echo "Gerado: $APP"
echo "CLI:    .build/release/faxina-cli"

install_cli() {
    local src=".build/release/faxina-cli"
    local dest
    if [[ -d /opt/homebrew/bin && -w /opt/homebrew/bin ]]; then
        dest="/opt/homebrew/bin/faxina"
    else
        mkdir -p "$HOME/.local/bin"
        dest="$HOME/.local/bin/faxina"
    fi
    cp "$src" "$dest"
    chmod +x "$dest"
    echo "CLI instalado em $dest"
}

case "${1:-}" in
    --install)
        pkill -x Faxina || true
        rm -rf /Applications/Faxina.app
        cp -R "$APP" /Applications/
        open /Applications/Faxina.app
        echo "Instalado em /Applications/Faxina.app"
        install_cli
        ;;
    --install-cli)
        install_cli
        ;;
esac
