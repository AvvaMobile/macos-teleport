#!/bin/sh
# Build a distributable Teleport.dmg.
#
# The DMG contains Teleport.app next to a symlink to /Applications, so users
# drag one onto the other in the usual way.
#
# Usage:
#   scripts/make-dmg.sh                       # build + sign with the best local identity
#   scripts/make-dmg.sh --identity "Developer ID Application: Acme (TEAMID)"
#   scripts/make-dmg.sh --notarize AC_PASSWORD   # also notarize and staple
#
# --notarize takes the name of a notarytool keychain profile created once with:
#   xcrun notarytool store-credentials AC_PASSWORD \
#       --apple-id you@example.com --team-id TEAMID --password <app-specific-password>
#
# Notarization requires a "Developer ID Application" certificate, which comes
# with a paid Apple Developer Program membership. Without it macOS Gatekeeper
# will refuse to open the app on other people's machines — see the README.

set -eu

cd "$(dirname "$0")/.."

IDENTITY=""
NOTARY_PROFILE=""

while [ $# -gt 0 ]; do
    case "$1" in
        --identity) IDENTITY="${2:?--identity needs a value}"; shift 2 ;;
        --notarize) NOTARY_PROFILE="${2:?--notarize needs a keychain profile name}"; shift 2 ;;
        -h|--help) sed -n '2,20p' "$0"; exit 0 ;;
        *) echo "Unknown option: $1" >&2; exit 1 ;;
    esac
done

# Prefer a Developer ID certificate; fall back to Apple Development so the
# script still produces a DMG for local testing.
if [ -z "$IDENTITY" ]; then
    IDENTITY=$(security find-identity -v -p codesigning \
        | awk '/Developer ID Application/ { print $2; exit }')
fi
if [ -z "$IDENTITY" ]; then
    IDENTITY=$(security find-identity -v -p codesigning \
        | awk '/Apple Development/ { print $2; exit }')
    [ -n "$IDENTITY" ] && echo "warning: no Developer ID certificate found, using an Apple Development one." >&2
    [ -n "$IDENTITY" ] && echo "         The resulting DMG will NOT open on other machines." >&2
fi
if [ -z "$IDENTITY" ]; then
    echo "error: no code signing identity found." >&2
    exit 1
fi

BUILD_DIR="build"
DERIVED="$BUILD_DIR/dd"
STAGE="$BUILD_DIR/dmg-stage"
APP="$DERIVED/Build/Products/Release/Teleport.app"

echo "==> Building Release"
rm -rf "$DERIVED" "$STAGE"
xcodebuild -project Teleport.xcodeproj -scheme Teleport -configuration Release \
    -destination 'platform=macOS' -derivedDataPath "$DERIVED" \
    CODE_SIGNING_ALLOWED=NO build >/dev/null

VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$APP/Contents/Info.plist")
DMG="$BUILD_DIR/Teleport-$VERSION.dmg"

echo "==> Signing Teleport.app with $IDENTITY"
# Hardened Runtime is required for notarization. A secure timestamp is required
# too, so --timestamp is not optional here.
codesign --force --options runtime --timestamp --sign "$IDENTITY" "$APP"
codesign --verify --strict --verbose=2 "$APP"

echo "==> Staging disk image contents"
mkdir -p "$STAGE"
cp -R "$APP" "$STAGE/Teleport.app"
ln -s /Applications "$STAGE/Applications"

echo "==> Creating $DMG"
rm -f "$DMG"
hdiutil create \
    -volname "Teleport" \
    -srcfolder "$STAGE" \
    -fs HFS+ \
    -format UDZO \
    -imagekey zlib-level=9 \
    -quiet \
    "$DMG"

echo "==> Signing the disk image"
codesign --force --timestamp --sign "$IDENTITY" "$DMG"

if [ -n "$NOTARY_PROFILE" ]; then
    echo "==> Submitting to Apple for notarization (this takes a few minutes)"
    xcrun notarytool submit "$DMG" --keychain-profile "$NOTARY_PROFILE" --wait

    echo "==> Stapling the notarization ticket"
    xcrun stapler staple "$DMG"
    xcrun stapler validate "$DMG"

    echo "==> Gatekeeper assessment"
    spctl --assess --type open --context context:primary-signature --verbose=2 "$DMG"
fi

rm -rf "$STAGE"

echo ""
echo "Done: $DMG"
ls -lh "$DMG" | awk '{ print "     " $5 }'
if [ -z "$NOTARY_PROFILE" ]; then
    echo ""
    echo "Not notarized. Fine for local testing; for public distribution run:"
    echo "  scripts/make-dmg.sh --notarize <keychain-profile>"
fi
