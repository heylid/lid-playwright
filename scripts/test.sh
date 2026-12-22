#!/usr/bin/env bash
# Tests install.sh's fast path (including its browser check), the slow path with the
# shipped files already in the prefix and stubbed npm/sudo, and the prefix defence.
# No network and no real sudo/apt: npm and sudo are stubs on PATH. The real install
# (npm ci, install-deps, Chromium download) is tested by hand in a fresh sandbox;
# see README.md.
set -euo pipefail
cd "$(dirname "$0")/.."

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
fail() { echo "FAIL: $*" >&2; exit 1; }

PINNED="@playwright/mcp 0.0.87 playwright 1.66.1"

# The lockfile resolves exact, release versions (no prerelease anywhere).
python3 -I -c '
import json
pkgs = json.load(open("package-lock.json"))["packages"]
want = {"node_modules/@playwright/mcp": "0.0.87",
        "node_modules/playwright": "1.66.1",
        "node_modules/playwright-core": "1.66.1"}
for path, version in want.items():
    got = (pkgs.get(path) or {}).get("version")
    assert got == version, f"{path}: {got!r}, want {version!r}"
for path, meta in pkgs.items():
    v = meta.get("version")
    assert v and "-" not in v, f"{path}: prerelease version {v!r}"
print("lockfile pins ok")
' || fail "lockfile pins"

# Stub npm (creates the same layout a real npm ci would) and sudo (no-op).
make_stubs() {
  mkdir -p "$1"
  cat > "$1/npm" <<'STUB'
#!/bin/sh
prefix=""
prev=""
for a in "$@"; do
  if [ "$prev" = "--prefix" ]; then prefix="$a"; fi
  prev="$a"
done
mkdir -p "$prefix/node_modules/.bin" "$prefix/node_modules/playwright" "$prefix/node_modules/playwright-core"
printf '%s\n' '#!/bin/sh' 'echo "Version 0.0.87"' > "$prefix/node_modules/.bin/playwright-mcp"
chmod +x "$prefix/node_modules/.bin/playwright-mcp"
printf '%s\n' '{"browsers":[{"name":"chromium","revision":"1260"}]}' > "$prefix/node_modules/playwright-core/browsers.json"
printf '%s\n' 'process.exit(0);' > "$prefix/node_modules/playwright/cli.js"
STUB
  printf '%s\n' '#!/bin/sh' 'exit 0' > "$1/sudo"
  chmod +x "$1/npm" "$1/sudo"
}
make_stubs "$tmp/stubs"

fake_bin() {
  mkdir -p "$1/node_modules/.bin" "$1/node_modules/playwright-core"
  printf '%s\n' '#!/bin/sh' 'echo "Version 0.0.87"' > "$1/node_modules/.bin/playwright-mcp"
  chmod +x "$1/node_modules/.bin/playwright-mcp"
  printf '%s\n' '{"browsers":[{"name":"chromium","revision":"1260"}]}' > "$1/node_modules/playwright-core/browsers.json"
}
fake_browser() {
  mkdir -p "$1/chromium-1260/chrome-linux64"
  printf 'fake chrome\n' > "$1/chromium-1260/chrome-linux64/chrome"
  chmod +x "$1/chromium-1260/chrome-linux64/chrome"
}

# Fast path: marker holds the pins, the server binary runs, and this version's
# browser executable exists -> exit 0 at once, without npm or sudo. The output
# directory is created even on the fast path.
P="$tmp/fast"
fake_bin "$P"
printf '%s\n' "$PINNED" > "$P/.lid-playwright-version"
fake_browser "$tmp/browsers"
out=$(PLAYWRIGHT_BROWSERS_PATH="$tmp/browsers" LID_PLAYWRIGHT_PREFIX="$P" \
  LID_PLAYWRIGHT_OUTPUT_DIR="$tmp/fast-out" bash scripts/install.sh) \
  || fail "fast path exited non-zero"
case "$out" in *"fast path"*) ;; *) fail "fast path not taken: $out" ;; esac
[ -d "$tmp/fast-out" ] || fail "fast path did not create the output dir"

# B1 regression: on a real integration run Lid writes package.json and
# package-lock.json into the prefix before the script runs, so the script must not
# copy them onto themselves. Pre-populated prefix, no marker, stubbed npm/sudo:
# the script gets past the copy step and completes the (stubbed) install.
P="$tmp/shipped"
mkdir -p "$P"
cp package.json package-lock.json "$P/"
mkdir -p "$tmp/empty-browsers"
out=$(PATH="$tmp/stubs:$PATH" PLAYWRIGHT_BROWSERS_PATH="$tmp/empty-browsers" \
  LID_PLAYWRIGHT_PREFIX="$P" LID_PLAYWRIGHT_OUTPUT_DIR="$tmp/shipped-out" \
  bash scripts/install.sh) || fail "shipped-files slow path exited non-zero: $out"
case "$out" in *"npm ci"*) ;; *) fail "did not get past the copy step: $out" ;; esac
[ "$(cat "$P/.lid-playwright-version")" = "$PINNED" ] || fail "shipped-files: marker not written"

# S3 regression: marker and binary fine but this version's browser build was
# deleted -> NOT the fast path; the slow path runs again. Once the browser is
# back, the fast path applies.
P="$tmp/nobrowser"
mkdir -p "$P"
cp package.json package-lock.json "$P/"
fake_bin "$P"
printf '%s\n' "$PINNED" > "$P/.lid-playwright-version"
out=$(PATH="$tmp/stubs:$PATH" PLAYWRIGHT_BROWSERS_PATH="$tmp/empty-browsers" \
  LID_PLAYWRIGHT_PREFIX="$P" LID_PLAYWRIGHT_OUTPUT_DIR="$tmp/nb-out" \
  bash scripts/install.sh) || fail "missing-browser run exited non-zero: $out"
case "$out" in *"fast path"*) fail "fast path taken with no browser build: $out" ;; esac
case "$out" in *"npm ci"*) ;; *) fail "missing-browser run did not reinstall: $out" ;; esac
fake_browser "$tmp/empty-browsers"
out=$(PLAYWRIGHT_BROWSERS_PATH="$tmp/empty-browsers" LID_PLAYWRIGHT_PREFIX="$P" \
  LID_PLAYWRIGHT_OUTPUT_DIR="$tmp/nb-out" bash scripts/install.sh) \
  || fail "restored-browser fast path exited non-zero"
case "$out" in *"fast path"*) ;; *) fail "fast path not taken after browser restored: $out" ;; esac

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
scripts/test-skills.sh
