#!/usr/bin/env bash
# Tests install.sh's fast path and prefix defence in a scratch prefix (no network, no
# sudo), and that the shipped lockfile resolves the pinned releases. The real install
# (npm ci, install-deps, Chromium download) is tested by hand in a fresh sandbox;
# see README.md.
set -euo pipefail
cd "$(dirname "$0")/.."

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
fail() { echo "FAIL: $*" >&2; exit 1; }

PINNED="@playwright/mcp 0.0.87 playwright 1.66.1"

# The lockfile resolves exact, release versions (no alpha playwright).
python3 -I -c '
import json, sys
pkgs = json.load(open("package-lock.json"))["packages"]
want = {"node_modules/@playwright/mcp": "0.0.87",
        "node_modules/playwright": "1.66.1",
        "node_modules/playwright-core": "1.66.1"}
for path, version in want.items():
    got = (pkgs.get(path) or {}).get("version")
    assert got == version, f"{path}: {got!r}, want {version!r}"
    assert "alpha" not in version
print("lockfile pins ok")
' || fail "lockfile pins"

# Fast path: marker holds the pins and the server binary runs -> exit 0 at once,
# without npm or sudo.
P="$tmp/fast"
mkdir -p "$P/node_modules/.bin"
printf '%s\n' '#!/bin/sh' 'echo "Version 0.0.87"' > "$P/node_modules/.bin/playwright-mcp"
chmod +x "$P/node_modules/.bin/playwright-mcp"
printf '%s\n' "$PINNED" > "$P/.lid-playwright-version"
out=$(LID_PLAYWRIGHT_PREFIX="$P" LID_PLAYWRIGHT_OUTPUT_DIR="$tmp/out" bash scripts/install.sh) \
  || fail "fast path exited non-zero"
case "$out" in *"fast path"*) ;; *) fail "fast path not taken: $out" ;; esac

# Defence: a foreign package.json in the prefix -> refuse, change nothing.
P="$tmp/foreign"
mkdir -p "$P"
printf '{"name": "someone-else"}\n' > "$P/package.json"
before=$(cat "$P/package.json")
if LID_PLAYWRIGHT_PREFIX="$P" LID_PLAYWRIGHT_OUTPUT_DIR="$tmp/out" bash scripts/install.sh > "$tmp/err" 2>&1; then
  fail "ran over a foreign prefix"
fi
grep -qF "is not this extension's" "$tmp/err" || { cat "$tmp/err" >&2; fail "message"; }
[ "$(cat "$P/package.json")" = "$before" ] || fail "foreign package.json changed"
[ ! -e "$P/.lid-playwright-version" ] || fail "marker written on failure"

echo "install.sh tests passed"
scripts/test-setup-guide.sh
