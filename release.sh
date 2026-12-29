#!/bin/bash
# Builds one signed, notarized and stapled zip per architecture for a release:
#   build/Harmonizer-<version>-macOS-arm64.zip   (Apple silicon)
#   build/Harmonizer-<version>-macOS-x86_64.zip  (Intel)
#
# Needs a "Developer ID Application" certificate (override with SIGN_ID) and a notarytool
# keychain profile (default "notary", override with NOTARY_PROFILE), created once with:
#   xcrun notarytool store-credentials notary --apple-id <apple id> --team-id <team id>
set -euo pipefail
cd "$(dirname "$0")"

NOTARY_PROFILE="${NOTARY_PROFILE:-notary}"
SIGN_ID="${SIGN_ID:-$(security find-identity -v -p codesigning | awk '/Developer ID Application/ {print $2; exit}')}"
[ -n "$SIGN_ID" ] || { echo "error: no Developer ID Application certificate found" >&2; exit 1; }
export SIGN_ID

VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Resources/Info.plist)"
for arch in arm64 x86_64; do
    ARCH="$arch" ./build.sh
    APP="build/$arch/Harmonizer.app"
    ZIP="build/Harmonizer-$VERSION-macOS-$arch.zip"
    GOT="$(lipo -archs "$APP/Contents/MacOS/Harmonizer")"
    [ "$GOT" = "$arch" ] || { echo "error: $APP contains '$GOT', expected '$arch'" >&2; exit 1; }

    echo "Notarizing $APP"
    UPLOAD="build/$arch/notarize.zip"
    rm -f "$UPLOAD" "$ZIP"
    ditto -c -k --keepParent "$APP" "$UPLOAD"
    OUT="$(xcrun notarytool submit "$UPLOAD" --keychain-profile "$NOTARY_PROFILE" --wait 2>&1)" || true
    echo "$OUT"
    rm -f "$UPLOAD"
    if ! grep -q 'status: Accepted' <<<"$OUT"; then
        ID="$(awk '/ id: / {print $2; exit}' <<<"$OUT")"
        [ -n "$ID" ] && xcrun notarytool log "$ID" --keychain-profile "$NOTARY_PROFILE" >&2 || true
        echo "error: notarization failed" >&2
        exit 1
    fi
    xcrun stapler staple "$APP"
    spctl --assess --type execute --verbose "$APP"

    ditto -c -k --keepParent "$APP" "$ZIP"   # zipped after stapling so the ticket ships with the app
    echo "$ZIP  ($GOT)"
done
