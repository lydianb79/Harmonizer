#!/bin/bash
# Builds build/Harmonizer.app (release) for this Mac.   Usage: ./build.sh [run]
# Set ARCH=arm64 or ARCH=x86_64 to cross-build into build/<arch>/Harmonizer.app.
# Ad-hoc signed by default; set SIGN_ID to a Developer ID Application identity to sign for distribution.
set -euo pipefail
cd "$(dirname "$0")"

ARCH="${ARCH:-}"
if [ -n "$ARCH" ]; then
    FLAGS=(-c release --arch "$ARCH")
    APP="build/$ARCH/Harmonizer.app"
else
    FLAGS=(-c release)
    APP=build/Harmonizer.app
fi

swift build "${FLAGS[@]}" --product Harmonizer
BIN="$(swift build "${FLAGS[@]}" --show-bin-path)/Harmonizer"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Harmonizer"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"  # regenerate with Tools/make_icon.swift
if [ -n "${SIGN_ID:-}" ]; then
    # Notarization needs the hardened runtime and a secure timestamp; the runtime needs the audio-input entitlement.
    codesign --force --options runtime --timestamp --entitlements Resources/Harmonizer.entitlements --sign "$SIGN_ID" "$APP"
    codesign --verify --strict "$APP"
else
    codesign --force --sign - "$APP" >/dev/null
fi

echo "Built $APP"
if [ "${1:-}" = "run" ]; then open "$APP"; fi
