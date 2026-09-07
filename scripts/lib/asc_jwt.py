"""Mint an App Store Connect API token (ES256 JWT).

Implemented against openssl and the standard library only, so the release
tooling needs no pip install on a fresh machine or CI runner.

Usage: python3 asc_jwt.py <key.p8> <key-id> <issuer-id>
"""

import base64
import json
import subprocess
import sys
import time


def b64u(data: bytes) -> bytes:
    return base64.urlsafe_b64encode(data).rstrip(b"=")


def der_to_raw(der: bytes) -> bytes:
    """Convert an OpenSSL DER ECDSA signature to the raw r||s form JWS wants.

    ECDSA-Sig-Value ::= SEQUENCE { r INTEGER, s INTEGER }
    """
    if der[0] != 0x30:
        raise ValueError("expected an ASN.1 SEQUENCE")
    i = 2 if der[1] < 0x80 else 2 + (der[1] & 0x7F)
    out = b""
    for _ in range(2):
        if der[i] != 0x02:
            raise ValueError("expected an ASN.1 INTEGER")
        length = der[i + 1]
        i += 2
        value = der[i:i + length]
        i += length
        # Strip the sign padding byte, then pad to the P-256 field size.
        out += value.lstrip(b"\x00").rjust(32, b"\x00")
    return out


def mint(key_path: str, key_id: str, issuer: str, lifetime: int = 900) -> str:
    header = {"alg": "ES256", "kid": key_id, "typ": "JWT"}
    now = int(time.time())
    # Apple rejects tokens valid for more than 20 minutes.
    payload = {"iss": issuer, "iat": now, "exp": now + lifetime,
               "aud": "appstoreconnect-v1"}
    signing_input = (
        b64u(json.dumps(header, separators=(",", ":")).encode())
        + b"."
        + b64u(json.dumps(payload, separators=(",", ":")).encode())
    )
    der = subprocess.run(
        ["openssl", "dgst", "-sha256", "-sign", key_path],
        input=signing_input, capture_output=True, check=True,
    ).stdout
    return (signing_input + b"." + b64u(der_to_raw(der))).decode()


if __name__ == "__main__":
    if len(sys.argv) != 4:
        print(__doc__.strip(), file=sys.stderr)
        sys.exit(2)
    print(mint(sys.argv[1], sys.argv[2], sys.argv[3]))
