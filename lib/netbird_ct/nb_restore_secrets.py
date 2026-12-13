#!/usr/bin/env python3
################################################################################
# Zelogx™ Multi-Project Secure Lab Setup
#
# © 2026 Zelogx. Zelogx™ and the Zelogx logo are trademarks
# of the Zelogx Project. All other marks are property of their respective owners.
#
# Filename: nb_restore_secrets.py
# Purpose: Put the secrets of a saved config.yaml of the NetBird server into
#          the new config.yaml (written by getting-started.sh and nb_patch.py),
#          so that the restored databases can be read (REVIEW_NOTES F-56).
#          Run in the NetBird CT by ct_install.sh (step restore-data).
#
# Main functions/commands used:
#   - secret_value: The value of a key that must appear exactly once
#   - main: Replace the values in memory, write, read back and check
#
# Dependencies:
#   - python3 (standard library only)
#
# Usage:
#   python3 nb_restore_secrets.py --old <saved config.yaml> --new <config.yaml>
#
# Notes:
#   - Only the 3 secrets are taken from the saved file: authSecret (relay),
#     auth.sessionCookieEncryptionKey (sessions of the dashboard) and
#     store.encryptionKey (the encrypted fields of the databases). The rest of
#     the new file stays (the rewrites of this version of MSL Setup).
#   - The values are never printed.
################################################################################

import argparse
import os
import re
import sys

SECRETS = ("authSecret", "sessionCookieEncryptionKey", "encryptionKey")


class RestoreError(Exception):
    pass


def log(msg):
    print("[nb_restore_secrets] %s" % msg)


def pattern(key):
    return re.compile(r'^([ ]*%s:[ ]*)(\S.*)$' % re.escape(key), re.MULTILINE)


def secret_value(text, key, what):
    """The value of key (one line, exactly once in the file)."""
    found = pattern(key).findall(text)
    if len(found) != 1:
        raise RestoreError("%s: %s found %d times (expected once)" % (what, key, len(found)))
    return found[0][1]


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--old", required=True)
    p.add_argument("--new", required=True)
    a = p.parse_args()
    try:
        with open(a.old) as f:
            old = f.read()
        with open(a.new) as f:
            new = f.read()
        text = new
        for key in SECRETS:
            value = secret_value(old, key, "saved config.yaml")
            secret_value(new, key, "new config.yaml")
            text = pattern(key).sub(lambda m, v=value: m.group(1) + v, text, count=1)
        mode = os.stat(a.new).st_mode & 0o7777
        tmp = a.new + ".msl-new"
        with open(tmp, "w") as f:
            f.write(text)
        os.chmod(tmp, mode)
        os.replace(tmp, a.new)
        with open(a.new) as f:
            check = f.read()
        for key in SECRETS:
            if secret_value(check, key, "written config.yaml") != secret_value(old, key, "saved config.yaml"):
                raise RestoreError("%s differs after writing" % key)
        log("secrets of the saved config.yaml put into %s: %s" % (a.new, ", ".join(SECRETS)))
    except (OSError, RestoreError) as e:
        log("ERROR: %s" % e)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
