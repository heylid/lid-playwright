#!/usr/bin/env bash
# Installs the pinned @playwright/mcp and its Chromium into this sandbox (epic 159, PW5).
#
# Idempotent: the fast path (marker holds the pinned versions and the server binary
# runs) exits at once. Otherwise: npm ci of the pinned packages into the prefix,
# sudo install-deps for Chromium's system packages, then Playwright's own Chromium.
# A version bump takes effect at the next boot, when the marker no longer matches.
#
# Defends its own settings: it never touches a project's node_modules, the global npm
# configuration, or other versions' builds in ~/.cache/ms-playwright. If the prefix
# already holds a package.json that is not this extension's, it exits non-zero naming
# it and changes nothing.
set -euo pipefail

# The pins. package.json and package-lock.json (repository root, shipped to the prefix
# as integration files) carry the same versions; the marker names them so a bump is a
# deliberate diff in both places.
MCP_VERSION="0.0.87"
PLAYWRIGHT_VERSION="1.66.1"
PINNED="@playwright/mcp $MCP_VERSION playwright $PLAYWRIGHT_VERSION"

PREFIX="${LID_PLAYWRIGHT_PREFIX:-/home/lid/.local/share/lid-playwright}"
OUTPUT_DIR="${LID_PLAYWRIGHT_OUTPUT_DIR:-/home/lid/playwright-output}"
MARKER="$PREFIX/.lid-playwright-version"
SERVER_BIN="$PREFIX/node_modules/.bin/playwright-mcp"
START=$(date +%s)

log() { echo "[lid-playwright] $* (elapsed $(( $(date +%s) - START ))s)"; }
fail() { echo "[lid-playwright] error: $*" >&2; exit 1; }

command -v node >/dev/null 2>&1 || fail "node is not on PATH; nothing installed"
command -v npm >/dev/null 2>&1 || fail "npm is not on PATH; nothing installed"
NODE=$(command -v node)

# --- fast path -------------------------------------------------------------
# The marker and a running server binary are not enough: if this version's browser
# build was deleted from the cache (setup.md tells users to prune builds when disk
# is full), the fast path must not claim success while navigation would fail. The
# expected executable's revision comes from the installed playwright-core's own
# registry, so exactly this version's build is checked (other versions' builds are
# neither used nor touched).
BROWSERS_PATH="${PLAYWRIGHT_BROWSERS_PATH:-$HOME/.cache/ms-playwright}"
BROWSER_EXE=""
BROWSERS_JSON="$PREFIX/node_modules/playwright-core/browsers.json"
if [ -f "$BROWSERS_JSON" ]; then
  REV=$("$NODE" -e 'const b=require(process.argv[1]); const x=b.browsers.find(v=>v.name==="chromium"); if (x) console.log(x.revision)' "$BROWSERS_JSON" 2>/dev/null || true)
  if [ -n "${REV:-}" ]; then
    BROWSER_EXE="$BROWSERS_PATH/chromium-$REV/chrome-linux64/chrome"
  fi
fi
if [ -f "$MARKER" ] && [ "$(cat "$MARKER")" = "$PINNED" ] \
  && [ -x "$SERVER_BIN" ] && timeout 5 "$SERVER_BIN" --version >/dev/null 2>&1 \
  && [ -n "$BROWSER_EXE" ] && [ -x "$BROWSER_EXE" ]; then
  mkdir -p "$OUTPUT_DIR" || fail "$OUTPUT_DIR exists and is not a directory; not changing it"
  log "already installed ($PINNED); fast path"
  exit 0
fi

# --- defend the prefix -----------------------------------------------------
if [ -e "$PREFIX" ] && [ ! -d "$PREFIX" ]; then
  fail "$PREFIX exists and is not a directory; not changing it"
fi
if [ -f "$PREFIX/package.json" ] \
  && ! grep -q '"name": "lid-playwright"' "$PREFIX/package.json"; then
  fail "$PREFIX/package.json is not this extension's (no \"name\": \"lid-playwright\"); not changing it"
fi
if [ -e "$OUTPUT_DIR" ] && [ ! -d "$OUTPUT_DIR" ]; then
  fail "$OUTPUT_DIR exists and is not a directory; not changing it"
fi

# --- pinned packages -------------------------------------------------------
# Lid writes package.json and package-lock.json into the prefix before scripts run;
# when the script is run by hand from a checkout it falls back to the repository's.
SRC_DIR=""
if [ -f "$PREFIX/package.json" ] && [ -f "$PREFIX/package-lock.json" ]; then
  SRC_DIR="$PREFIX"
else
  SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
  if [ -f "$SCRIPT_DIR/../package.json" ] && [ -f "$SCRIPT_DIR/../package-lock.json" ]; then
    SRC_DIR=$(cd "$SCRIPT_DIR/.." && pwd)
  fi
fi
[ -n "$SRC_DIR" ] || fail "package.json and package-lock.json not found in $PREFIX or the repository checkout"

mkdir -p "$PREFIX" "$OUTPUT_DIR"
# On a real integration run Lid has already written both files into the prefix
# (SRC_DIR == PREFIX), so copying them onto themselves would fail under set -e.
# Copy only when they came from somewhere else (a checkout).
if [ "$SRC_DIR" != "$PREFIX" ]; then
  cp "$SRC_DIR/package.json" "$PREFIX/package.json"
  cp "$SRC_DIR/package-lock.json" "$PREFIX/package-lock.json"
fi

log "npm ci (@playwright/mcp $MCP_VERSION, playwright $PLAYWRIGHT_VERSION) into $PREFIX"
# npm ci installs only into the prefix's own node_modules (deleting that directory
# first); it never reads or writes a project's node_modules or the global config.
npm ci --prefix "$PREFIX" --no-audit --no-fund
[ -x "$SERVER_BIN" ] || fail "npm ci finished but $SERVER_BIN is missing"
PW_CLI="$PREFIX/node_modules/playwright/cli.js"
[ -f "$PW_CLI" ] || fail "npm ci finished but Playwright's cli.js is missing under $PREFIX/node_modules"

# --- system packages and browser -------------------------------------------
log "installing Chromium's system packages (sudo playwright install-deps chromium)"
sudo --non-interactive "$NODE" "$PW_CLI" install-deps chromium

log "installing Chromium (playwright install chromium)"
# The full build, not --only-shell. Measured on 1.66.1: with only the headless shell
# installed, playwright-mcp --browser chromium fails to navigate ("Browser
# chrome-for-testing is not installed; expected executable at
# ~/.cache/ms-playwright/chromium-1260/chrome-linux64/chrome"), because the server
# resolves chromium to the full Chrome-for-Testing build even headless. With the
# full build it navigates, snapshots as text and screenshots to a file.
"$NODE" "$PW_CLI" install chromium

# --- marker (last, so a failure above retries on the next boot) -------------
printf '%s\n' "$PINNED" > "$MARKER"
log "installed: $PINNED (server: $SERVER_BIN, output: $OUTPUT_DIR)"
