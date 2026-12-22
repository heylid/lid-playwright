# lid-playwright: agent instructions

The Playwright extension for Lid: Playwright and Chromium in the agent's sandbox, so the
agent can run a project's browser tests and drive a browser itself. Public, MIT.
Built-in: Lid pins this repository's commit (lid-profiles, for `lid-extension.yaml`).
How work moves across Lid is in `heylid/lid-system-docs` `CONTRIBUTING.md`; this
repository came from epic heylid/lid-system-docs#159, whose decisions (PW1–PW10, PW16)
and contract C1 bind it. The extension format is lid-system-docs `docs/extensions.md`.

## Layout

- `lid-extension.yaml`: the manifest (`format: 1`, `name: playwright`, `setup: setup.md`;
  no `credential_types`).
- `integrations/playwright.yaml`: the one integration (contract C1): the `mcp` bool
  attachment parameter (default true), `package.json`/`package-lock.json` shipped as
  files to the install prefix, `scripts/install.sh` (`run: boot`, `timeout_s: 600`),
  the `browser` MCP server (stdio, `when: {param: mcp}`), the in-repo `skills:` declaration,
  and the agent instructions. `min_size: null`. No credential slots (PW1, PW9).
- `setup.md`: the setup guide (epic 139; at most 16 KiB, no templates, a `## Failures`
  section). `scripts/validate.py` checks its shape; `scripts/test-setup-guide.sh`
  tests that.
- `package.json`, `package-lock.json`: the exact pins `npm ci` installs —
  `@playwright/mcp` 0.0.87 with `playwright`/`playwright-core` overridden to the
  1.66.1 release (see README, "The pin"). A bump changes both files and the
  `MCP_VERSION`/`PLAYWRIGHT_VERSION` constants in `scripts/install.sh` together.
- `scripts/install.sh`: the boot script. Fast path when the marker
  (`~/.local/share/lid-playwright/.lid-playwright-version`) holds the pins, the
  server binary runs, and this version's browser executable is still in
  `~/.cache/ms-playwright`; otherwise `npm ci` into the prefix, `sudo install-deps
  chromium`, `install chromium`, marker written last.
- `schemas/`: vendored from lid-profiles; never edit here (see `schemas/README.md`).
  Re-vendor when lid-profiles' schemas change, and update the commits named there.
- `skills/playwright-testing/`: the in-repo skill bundle (epic 208, SK6) declared on the
  integration above. `SKILL.md` frontmatter `name` must equal the directory basename
  (`playwright-testing`) and `description` is at most 1024 chars. No `scripts/` (nothing to
  run — an exec bit would map to mode `0755` in the baked bundle); `references/troubleshooting.md`
  only. The builder inlines and validates it at build time; `scripts/validate.py` mirrors the
  bundle checks locally (frontmatter, name == basename, duplicate names, ≤512 files / ≤1 MiB per
  file / ≤8 MiB total, text-only, no symlinks) and `scripts/test-skills.sh` tests that.
- `scripts/`: `validate.py`, `lint.sh`, `test.sh`, `test-setup-guide.sh`, `test-skills.sh` — what CI runs.

## Commands

```sh
pip install jsonschema==4.23.0 pyyaml==6.0.2
python3 -I scripts/validate.py     # manifests vs schemas + setup guide shape + skill bundles
scripts/lint.sh                    # shellcheck
scripts/test.sh                    # install-script tests + setup-guide tests + skill tests
time scripts/install.sh            # real install into the prefix (sudo apt)
```

## Rules

- **Never print a secret yourself**, not even to check its format. This extension holds
  no credentials by design (PW1, PW9): never put a password in instructions, files, or
  a test page, and do not use playwright-mcp's `--secrets`.
- **Clean up after your tests**: stop every process (the MCP server, any localhost
  server you started) and remove every container your run started, and check (`ps`,
  `docker ps`) before you report done. A container that was already running belongs
  to other work: never reuse or stop it.
- **The pins stay exact and on a release.** `npm ci` from the shipped lockfile only;
  the resolved `playwright`/`playwright-core` must be releases, not alphas. If a bump
  needs an alpha, that is a decision for the epic, not a quiet change here.
- **The script defends its settings** (docs/extensions.md): it changes its prefix only
  when the prefix is empty or already its own (the `package.json` name and the marker),
  and otherwise exits non-zero naming the setting. The shipped `files:` entries use the
  default `if_exists: fail`, so a foreign `package.json` in the prefix stops the boot
  at the file step (`file_exists`, exit 73) before the script even runs; the script's
  own check covers hand runs. It never touches a project's
  `node_modules`, the global npm configuration, or other versions' builds in
  `~/.cache/ms-playwright`. The marker is written last, after every step succeeded.
- **Contract C1 is fixed:** the MCP command's flags
  (`--headless --browser chromium --isolated --image-responses allow
  --file-paths absolute --output-dir /home/lid/playwright-output`) were each checked
  against the pinned version's `--help` and live behaviour. `browser_snapshot` must
  return the page as text, and every screenshot must be a file whose absolute path is
  in the result (PW6). Changing a flag needs a live re-check of both.
- **Chromium only** (PW3), in full: `--only-shell` does not serve the pinned server
  (`--browser chromium` resolves to the full Chrome-for-Testing build even headless;
  measured on 1.66.1), so `install.sh` runs plain `install chromium`. Projects install
  their own version's browser with `npx playwright install chromium`, never
  `--with-deps` (PW7).
- **CI runs on GitHub-hosted runners** (public repository): never runs-on or
  self-hosted labels.
- **`schemas/` and the pin:** lid-profiles pins this repository (PW16: the PR head on
  `epic-159-playwright` for epic testing, then the merge commit). Do not edit the
  vendored schemas by hand.
