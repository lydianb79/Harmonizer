#!/bin/bash
# Packages the notarized apps from release.sh into one signed, notarized and stapled DMG each:
#   build/Harmonizer-<version>-macOS-arm64.dmg   (Apple silicon)
#   build/Harmonizer-<version>-macOS-x86_64.dmg  (Intel)
# Run ./release.sh first. Uses the same SIGN_ID and NOTARY_PROFILE settings.
set -euo pipefail
cd "$(dirname "$0")"

NOTARY_PROFILE="${NOTARY_PROFILE:-notary}"
SIGN_ID="${SIGN_ID:-$(security find-identity -v -p codesigning | awk '/Developer ID Application/ {print $2; exit}')}"
[ -n "$SIGN_ID" ] || { echo "error: no Developer ID Application certificate found" >&2; exit 1; }

VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Resources/Info.plist)"
STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT

for arch in arm64 x86_64; do
    APP="build/$arch/Harmonizer.app"
    DMG="build/Harmonizer-$VERSION-macOS-$arch.dmg"
    GOT="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP/Contents/Info.plist")"
    [ "$GOT" = "$VERSION" ] || { echo "error: $APP is version $GOT, expected $VERSION; run ./release.sh" >&2; exit 1; }
    xcrun stapler validate -q "$APP" || { echo "error: $APP is not notarized; run ./release.sh" >&2; exit 1; }

    rm -rf "$STAGE/$arch" "$DMG"
    mkdir "$STAGE/$arch"
    ditto "$APP" "$STAGE/$arch/Harmonizer.app"
    ln -s /Applications "$STAGE/$arch/Applications"
    hdiutil create -volname "Harmonizer $VERSION" -srcfolder "$STAGE/$arch" -fs HFS+ -format UDZO -ov "$DMG"
    codesign --force --timestamp --sign "$SIGN_ID" "$DMG"

    echo "Notarizing $DMG"
    OUT="$(xcrun notarytool submit "$DMG" --keychain-profile "$NOTARY_PROFILE" --wait 2>&1)" || true
    echo "$OUT"
    if ! grep -q 'status: Accepted' <<<"$OUT"; then
        ID="$(awk '/ id: / {print $2; exit}' <<<"$OUT")"
        [ -n "$ID" ] && xcrun notarytool log "$ID" --keychain-profile "$NOTARY_PROFILE" >&2 || true
        echo "error: notarization failed" >&2
        exit 1
    fi
    xcrun stapler staple "$DMG"
    spctl --assess --type open --context context:primary-signature --verbose "$DMG"
    echo "$DMG"
done
