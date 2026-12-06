#!/bin/bash
# Builds build/Swab.dmg, the disk image a release carries. It holds Swab.app,
# for Apple silicon and Intel, and a shortcut to the Applications folder.
#   ./scripts/build-dmg.sh
#
# Two settings, both optional:
#   SWAB_SIGN_IDENTITY=...   a Developer ID Application identity. Without it the app is signed ad hoc
#   SWAB_NOTARY_PROFILE=...  a notarytool keychain profile. With it the image is notarized and stapled
set -euo pipefail
cd "$(dirname "$0")/.."

SWAB_UNIVERSAL=1 ./scripts/build-app.sh

DMG=build/Swab.dmg
STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT

# ditto keeps the signature intact, which cp -R does not promise.
ditto build/Swab.app "$STAGE/Swab.app"
ln -s /Applications "$STAGE/Applications"

rm -f "$DMG"
hdiutil create -quiet -volname Swab -srcfolder "$STAGE" -fs HFS+ -format UDZO -imagekey zlib-level=9 "$DMG"

if [[ -n "${SWAB_SIGN_IDENTITY:-}" && "$SWAB_SIGN_IDENTITY" != - ]]; then
    codesign --force --timestamp --sign "$SWAB_SIGN_IDENTITY" "$DMG"
fi

if [[ -n "${SWAB_NOTARY_PROFILE:-}" ]]; then
    xcrun notarytool submit "$DMG" --keychain-profile "$SWAB_NOTARY_PROFILE" --wait
    xcrun stapler staple "$DMG"
fi

echo "Built $DMG"
echo "sha256 $(shasum -a 256 "$DMG" | cut -d' ' -f1)"
