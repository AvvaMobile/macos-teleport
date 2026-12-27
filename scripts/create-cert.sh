#!/bin/sh
# Create a "Developer ID Application" certificate through the App Store Connect
# API and install it, with its private key, into the login keychain.
#
# This is what lets scripts/make-dmg.sh produce a DMG that Gatekeeper accepts
# on other people's machines.
#
# Requires an App Store Connect *Team* API key with Admin access:
#   https://appstoreconnect.apple.com/access/integrations/api
#
# Configuration comes from the environment or a local .env.signing file:
#   ASC_KEY_ID     e.g. YT5K6RVKGB
#   ASC_ISSUER_ID  the team-wide issuer UUID
#   ASC_KEY_PATH   defaults to ~/.appstoreconnect/private_keys/AuthKey_<id>.p8
#
# Usage:
#   scripts/create-cert.sh              # generate a key + CSR, try the API
#   scripts/create-cert.sh --list       # only list existing certificates
#   scripts/create-cert.sh --import FILE.cer  # install a manually issued cert
#   scripts/create-cert.sh --p12-out FILE     # also export a .p12 for CI
#
# Note: Apple only lets the *Account Holder* issue a Developer ID Application
# certificate, and an API key can hold at most the Admin role, so the API call
# will be refused. The script still generates the key and CSR, which the
# Account Holder can upload at
#   https://developer.apple.com/account/resources/certificates/add
# The resulting .cer is then installed with --import, keeping the private key
# on this machine and out of anyone else's hands.

set -eu

cd "$(dirname "$0")/.."

[ -f .env.signing ] && . ./.env.signing

LIST_ONLY=0
P12_OUT=""
IMPORT_CER=""
while [ $# -gt 0 ]; do
    case "$1" in
        --list) LIST_ONLY=1; shift ;;
        --import) IMPORT_CER="${2:?--import needs a .cer path}"; shift 2 ;;
        --p12-out) P12_OUT="${2:?--p12-out needs a path}"; shift 2 ;;
        -h|--help) sed -n '2,24p' "$0"; exit 0 ;;
        *) echo "Unknown option: $1" >&2; exit 1 ;;
    esac
done

: "${ASC_KEY_ID:?set ASC_KEY_ID (see the header of this script)}"
: "${ASC_ISSUER_ID:?set ASC_ISSUER_ID (see the header of this script)}"
ASC_KEY_PATH="${ASC_KEY_PATH:-$HOME/.appstoreconnect/private_keys/AuthKey_$ASC_KEY_ID.p8}"

if [ ! -f "$ASC_KEY_PATH" ]; then
    echo "error: API key not found at $ASC_KEY_PATH" >&2
    exit 1
fi

API="https://api.appstoreconnect.apple.com/v1"
token() { python3 scripts/lib/asc_jwt.py "$ASC_KEY_PATH" "$ASC_KEY_ID" "$ASC_ISSUER_ID"; }

echo "==> Existing certificates"
curl -sS -H "Authorization: Bearer $(token)" "$API/certificates?limit=200" \
    | python3 scripts/lib/asc_certs.py list

[ "$LIST_ONLY" -eq 1 ] && exit 0

# Deliberately not under build/, which release scripts wipe: this directory
# holds the private key that *is* the signing identity.
# SIGNING_DIR (environment or .env.signing) keeps it outside the repository.
WORK="${SIGNING_DIR:-.signing}"
mkdir -p "$WORK"
chmod 700 "$WORK"
KEY="$WORK/developer_id.key"
CSR="$WORK/developer_id.csr"
CER="$WORK/developer_id.cer"

install_identity() {
    echo "==> Importing into the login keychain"
    security import "$KEY" -k "$HOME/Library/Keychains/login.keychain-db" \
        -T /usr/bin/codesign -T /usr/bin/security >/dev/null 2>&1 || true
    security import "$CER" -k "$HOME/Library/Keychains/login.keychain-db" \
        -T /usr/bin/codesign -T /usr/bin/security >/dev/null 2>&1 || true

    if [ -n "$P12_OUT" ]; then
        echo "==> Exporting $P12_OUT for CI"
        openssl pkcs12 -export -legacy -inkey "$KEY" -in "$CER" -out "$P12_OUT" \
            -name "Developer ID Application"
        chmod 600 "$P12_OUT"
    fi

    echo ""
    echo "==> Result"
    security find-identity -v -p codesigning | grep "Developer ID Application" \
        || { echo "    Certificate imported but no usable identity found." >&2
             echo "    The private key in $KEY may not match this certificate." >&2
             exit 1; }
    echo ""
    echo "Next: scripts/make-dmg.sh --notarize AC_PASSWORD"
}

if [ -n "$IMPORT_CER" ]; then
    [ -f "$KEY" ] || { echo "error: $KEY not found; it must pair with the certificate." >&2; exit 1; }
    cp "$IMPORT_CER" "$CER"
    install_identity
    exit 0
fi

if [ -f "$KEY" ]; then
    echo "==> Reusing the existing key and CSR in $WORK"
    echo "    Upload this CSR at https://developer.apple.com/account/resources/certificates/add"
    echo "      $CSR"
    echo "    Then install the downloaded certificate with:"
    echo "      scripts/create-cert.sh --import ~/Downloads/developerID_application.cer"
    exit 0
fi

echo "==> Generating a 2048-bit RSA key and CSR"
# Apple requires RSA 2048 for signing certificates.
openssl req -new -newkey rsa:2048 -nodes -keyout "$KEY" -out "$CSR" \
    -subj "/CN=Developer ID Application/O=Avva Mobile/C=TR" 2>/dev/null
chmod 600 "$KEY"

echo "==> Requesting the certificate from Apple"
CSR_CONTENT=$(sed -e '/-----/d' "$CSR" | tr -d '\n')
RESPONSE=$(curl -sS -X POST "$API/certificates" \
    -H "Authorization: Bearer $(token)" \
    -H "Content-Type: application/json" \
    -d "{\"data\":{\"type\":\"certificates\",\"attributes\":{\"certificateType\":\"DEVELOPER_ID_APPLICATION\",\"csrContent\":\"$CSR_CONTENT\"}}}")

echo "$RESPONSE" | python3 scripts/lib/asc_certs.py save "$CER"

install_identity
