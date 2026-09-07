"""Helpers for the App Store Connect certificates endpoint.

Kept out of the shell scripts because quoting Python inside `sh -c` is a
reliable source of bugs.

Subcommands:
    list          read a certificates response on stdin, print a summary
    save <path>   read a certificate creation response on stdin, write the DER
"""

import base64
import json
import sys


def fail(errors):
    for e in errors:
        print("Apple rejected the request: %s" % e.get("title", ""), file=sys.stderr)
        detail = e.get("detail")
        if detail:
            print("  %s" % detail, file=sys.stderr)
    sys.exit(1)


def load():
    try:
        doc = json.load(sys.stdin)
    except json.JSONDecodeError:
        print("Unreadable response from Apple.", file=sys.stderr)
        sys.exit(1)
    if "errors" in doc:
        fail(doc["errors"])
    return doc


def cmd_list():
    rows = load().get("data", [])
    if not rows:
        print("    (none)")
        return
    for r in rows:
        a = r["attributes"]
        kind = a.get("certificateType", "")
        name = a.get("displayName") or a.get("name") or ""
        expires = (a.get("expirationDate") or "")[:10]
        print("    %-28s %-42s expires %s" % (kind, name, expires))


def cmd_save(path):
    a = load()["data"]["attributes"]
    with open(path, "wb") as f:
        f.write(base64.b64decode(a["certificateContent"]))
    print("    %s" % a.get("name", ""))
    print("    serial %s   expires %s"
          % (a.get("serialNumber", ""), (a.get("expirationDate") or "")[:10]))


if __name__ == "__main__":
    if len(sys.argv) < 2:
        print(__doc__.strip(), file=sys.stderr)
        sys.exit(2)
    if sys.argv[1] == "list":
        cmd_list()
    elif sys.argv[1] == "save":
        cmd_save(sys.argv[2])
    else:
        print("unknown subcommand: %s" % sys.argv[1], file=sys.stderr)
        sys.exit(2)
