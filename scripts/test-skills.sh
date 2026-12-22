#!/usr/bin/env bash
# Negative tests of the skill bundle checks in validate.py (epic 208, SK5/SK6): the real
# extension passes, and each broken copy is refused with the expected message.
set -euo pipefail
cd "$(dirname "$0")/.."

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
fail() { echo "FAIL: $*" >&2; exit 1; }
validator=scripts/validate.py
skill=skills/playwright-testing

python3 -I "$validator" > /dev/null || fail "the extension itself is invalid"

# fresh: a copy of what the validator reads, with the shipped sources present so the
# only errors are the ones each case intends.
fresh() {
  rm -rf "$tmp/r"
  mkdir -p "$tmp/r"
  cp -r lid-extension.yaml setup.md integrations skills scripts "$tmp/r/"
  cp package.json package-lock.json "$tmp/r/"
}
# expect NAME MESSAGE: the copy must be refused with MESSAGE.
expect() {
  if python3 -I "$validator" "$tmp/r" > /dev/null 2> "$tmp/err"; then fail "$1: passed"; fi
  grep -qF -- "$2" "$tmp/err" || { cat "$tmp/err" >&2; fail "$1: expected '$2'"; }
}

fresh; python3 -I "$validator" "$tmp/r" > /dev/null || fail "a fresh copy does not pass"

fresh; rm -rf "$tmp/r/$skill"
expect missing-dir "does not exist"

fresh; sed -i 's/^name: playwright-testing$/name: other-name/' "$tmp/r/$skill/SKILL.md"
expect name-mismatch "must match the skill's directory"

fresh; sed -i 's/^name: playwright-testing$/name: Playwright_Testing/' "$tmp/r/$skill/SKILL.md"
expect invalid-name "must be 1 to 64 lowercase letters"

fresh; sed -i '/^description:/d' "$tmp/r/$skill/SKILL.md"
expect no-description "must be 1 to 1024 characters"

fresh; python3 -I -c '
import pathlib, sys
p = pathlib.Path(sys.argv[1])
lines = p.read_text().splitlines()
lines = ["description: " + "x" * 1025 if line.startswith("description:") else line for line in lines]
p.write_text("\n".join(lines) + "\n")' "$tmp/r/$skill/SKILL.md"
expect long-description "must be 1 to 1024 characters"

fresh; rm "$tmp/r/$skill/SKILL.md"
expect no-skill-md "requires a SKILL.md at its root"

fresh; ln -s references/troubleshooting.md "$tmp/r/$skill/link.md"
expect symlink-file "symlinks are refused in a skill bundle"

fresh; printf '\n{{credentials.x}}\n' >> "$tmp/r/$skill/SKILL.md"
expect credential-ref "may not hold credential references"

fresh; printf '\xff' >> "$tmp/r/$skill/references/troubleshooting.md"
expect not-utf8 "not UTF-8 text"

fresh; sed -i 's|path: skills/playwright-testing|path: ../outside-skill|' "$tmp/r/integrations/playwright.yaml"
expect path-escape "is not a relative path inside the repository"

fresh; printf '  - path: skills/playwright-testing\n' >> "$tmp/r/integrations/playwright.yaml"
expect duplicate-name "two skills named"

echo "skill bundle tests passed"
