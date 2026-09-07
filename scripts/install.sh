#!/bin/sh
# Build Teleport in Release, sign it with a local identity and install it into
# /Applications, then relaunch it.
#
# Signing with a stable identity matters: macOS keys the Accessibility
# permission to the app's code signature, so an ad-hoc or unsigned build would
# lose the permission on every rebuild.
#
# Usage:  scripts/install.sh [signing-identity]
# The identity defaults to the first "Apple Development" certificate found.

set -eu

cd "$(dirname "$0")/.."

IDENTITY="${1:-}"
# Prefer Developer ID: macOS keys the Accessibility permission to the code
# signature, so switching identities between builds makes the user re-grant it.
if [ -z "$IDENTITY" ]; then
    IDENTITY=$(security find-identity -v -p codesigning \
        | awk '/Developer ID Application/ { print $2; exit }')
fi
if [ -z "$IDENTITY" ]; then
    IDENTITY=$(security find-identity -v -p codesigning \
        | awk '/Apple Development/ { print $2; exit }')
fi

if [ -z "$IDENTITY" ]; then
    echo "No code signing identity found. Pass one explicitly:" >&2
    echo "  scripts/install.sh <identity-hash-or-name>" >&2
    exit 1
fi

echo "Building Release..."
xcodebuild -project Teleport.xcodeproj -scheme Teleport -configuration Release \
    -destination 'platform=macOS' -derivedDataPath build/dd \
    CODE_SIGNING_ALLOWED=NO build >/dev/null

APP="build/dd/Build/Products/Release/Teleport.app"

echo "Signing with ${IDENTITY}..."
codesign --force --deep --options runtime --sign "$IDENTITY" "$APP"
codesign --verify --strict "$APP"

echo "Installing to /Applications..."
osascript -e 'tell application "Teleport" to quit' >/dev/null 2>&1 || true
pkill -x Teleport >/dev/null 2>&1 || true
rm -rf /Applications/Teleport.app
cp -R "$APP" /Applications/Teleport.app

echo "Launching..."
open /Applications/Teleport.app

echo "Done. Teleport is in the menu bar."
