#!/bin/bash
# Builds Faxina.app. Pass --install to copy it to /Applications and open it.
set -euo pipefail
cd "$(dirname "$0")/.."

swift build -c release

APP=build/Faxina.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/Faxina "$APP/Contents/MacOS/Faxina"
cp Resources/Info.plist "$APP/Contents/Info.plist"
codesign --force --sign - "$APP"
echo "Gerado: $APP"

if [[ "${1:-}" == "--install" ]]; then
    pkill -x Faxina || true
    rm -rf /Applications/Faxina.app
    cp -R "$APP" /Applications/
    open /Applications/Faxina.app
    echo "Instalado em /Applications/Faxina.app"
fi
