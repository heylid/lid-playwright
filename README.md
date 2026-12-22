# lid-playwright

The Playwright extension for Lid: Playwright and Chromium in the agent's sandbox, so the
agent can run a project's browser tests and drive a browser itself. Public, MIT.
Built-in: Lid pins this repository's commit (in lid-profiles, epic
heylid/lid-system-docs#159). The extension format is specified in
[`docs/extensions.md` in lid-system-docs](https://github.com/heylid/lid-system-docs/blob/main/docs/extensions.md);
this repository is laid out like [`lid-github`](https://github.com/heylid/lid-github).

## What it does

Attaching the `playwright/playwright` integration to a profile:

- installs a pinned `@playwright/mcp` server and Playwright's Chromium
  into the sandbox with `scripts/install.sh` (on every boot, idempotently), plus
  Chromium's system packages — which a project's own Playwright suite then reuses, so a
  project only runs `npx playwright install chromium` for its own browser build;
- optionally (parameter `mcp`, on by default) gives the agent the **Browser** MCP
  server: `playwright-mcp --headless --browser chromium --isolated
  --image-responses allow --file-paths absolute --output-dir
  /home/lid/playwright-output`. `browser_snapshot` returns the page as text, and every
  screenshot is saved as a file under `/home/lid/playwright-output` whose absolute path
  is in the result (a model that accepts images also sees the image).
- carries the in-repo `playwright-testing` skill (epic 208, SK6): declared as
  `skills: [{path: skills/playwright-testing}]` on the integration and inlined by the
  builder into `~/.agents/skills/playwright-testing` when attached, so browser-testing
  tasks load guidance written for these Browser tools (see "How it is laid out").

There is **no credential**: no credential types and no credential slots (PW1, PW9 of the
epic). A target behind a sign-in is out of scope, and no password ever goes in the
sandbox. Only Chromium is installed (PW3) — no Firefox or WebKit.

## The pin

`package.json` and `package-lock.json` at the repository root pin exact versions:
`@playwright/mcp` 0.0.87 with `playwright` and `playwright-core` overridden to the
**1.66.1 release**. The override is needed because of how the upstream publishes:
every `@playwright/mcp` from 0.0.31 on depends on a `1.x` alpha build of Playwright,
and the last release-pinned one, 0.0.30, depends on playwright 1.54.1 but has no
`playwright-mcp` binary, no `--browser chromium` value and no `--file-paths` flag,
and its Playwright hangs on Node 26 (epic 159 measured the hang for ≤ 1.59; ≥ 1.60
installs in seconds). 0.0.87's own dependency is the 1.66.0 alpha, so overriding to
the 1.66.1 release keeps the server on the release it was built against. `npm ci`
resolves only release builds; CI fails if the resolved playwright is an alpha.

Bumping the pin means changing `package.json`, regenerating `package-lock.json`, and
updating `MCP_VERSION`/`PLAYWRIGHT_VERSION` in `scripts/install.sh` (the marker naming
the pins) in the same commit. At the next boot the marker no longer matches and the
script reinstalls.

## How it is laid out

```
lid-extension.yaml          the extension: name, title, description, its setup guide, its integrations
setup.md                    the setup guide (served to people and to Lid's setup agent)
integrations/playwright.yaml  the integration: the mcp parameter, files, the boot script, the Browser MCP server, instructions, the in-repo skill
skills/playwright-testing/  the skill bundle inlined at build time (SKILL.md + references/troubleshooting.md; no scripts/)
package.json, package-lock.json  the exact pins npm ci installs (shipped to the prefix as integration files)
scripts/install.sh          the boot script (npm ci, install-deps, Chromium, marker)
schemas/                    vendored JSON Schemas (see schemas/README.md)
scripts/validate.py, lint.sh, test.sh, test-setup-guide.sh, test-skills.sh   what CI runs
```

Notes on the files:

- Files are written before scripts run, so `package.json` and `package-lock.json` are
  already in `/home/lid/.local/share/lid-playwright` when `install.sh` runs; run by
  hand from a checkout, the script falls back to the repository's copies.
- The prefix is defended in two places. The shipped `files:` entries use the default
  `if_exists: fail`, so a foreign `package.json`/`package-lock.json` in the prefix
  fails the boot at the file step (`file_exists`, exit 73) before the script runs,
  while reboots and pin bumps pass via the sandbox's write record. And the script
  itself refuses a foreign `package.json`, exiting non-zero naming it and changing
  nothing (that path is what a hand run hits). It never touches a project's
  `node_modules`, the global npm configuration, or other versions' builds in
  `~/.cache/ms-playwright`.
- Chromium is installed in full (`playwright install chromium`), not headless-shell
  only: measured on 1.66.1, `--only-shell` is not enough for the server, because
  `playwright-mcp --browser chromium` resolves to the full Chrome-for-Testing build
  (`chromium-1260/.../chrome`) even with `--headless`, and navigation fails without
  it. The system packages come from that same Playwright's `install-deps chromium`
  (sudo).
- Playwright 1.59 or older in a project hangs on Node 26 while installing its
  browser. The integration's instructions give the Node 24 workaround, or upgrading
  the project to ≥ 1.60.

## Development

CI (`.github/workflows/ci.yml`) validates the manifests against the vendored JSON
Schemas, runs [shellcheck](https://www.shellcheck.net/) on the scripts, and runs
`scripts/test.sh` (the install script's fast path and prefix defence in a scratch
prefix, the setup-guide shape tests, and the skill bundle tests). Run them locally with:

```sh
pip install jsonschema==4.23.0 pyyaml==6.0.2
python3 -I scripts/validate.py     # manifests vs schemas + setup guide shape + skill bundles
scripts/lint.sh                    # shellcheck
scripts/test.sh                    # script + setup-guide + skill tests
```

The schemas belong to lid-profiles, which is private, so copies are vendored in
`schemas/` (see [`schemas/README.md`](schemas/README.md)); the schema job fails if
they are missing. Re-vendor them whenever lid-profiles' schemas change, and update
the commits named there. `validate.py` checks less than lid-profiles' build does: it
checks the JSON Schema, that `source` files exist, the setup guide shape, and the in-repo
skill bundle (frontmatter `name` == directory basename, file counts/sizes, text-only,
no symlinks, duplicate names), but not the templates or `when` references. A manifest
that passes CI can still be refused by the build.

To test the install end to end in a fresh sandbox (Ubuntu 24.04, Node 26):

```sh
time scripts/install.sh            # about a minute; writes the marker last
time scripts/install.sh            # fast path: exits at once
du -sh ~/.local/share/lid-playwright ~/.cache/ms-playwright
# then start the MCP server with the manifest's command and call initialize,
# tools/list, browser_navigate to a localhost page, browser_snapshot and
# browser_take_screenshot; the screenshot lands in /home/lid/playwright-output.
```

And a project on `@playwright/test` ≥ 1.60 should then pass
`npx playwright install chromium && npx playwright test` with no `--with-deps` and no
further setup.

## For extension authors

The format (manifest, parameters, `when`, validation, how Lid builds and pins an
extension) is specified in
[`docs/extensions.md` in lid-system-docs](https://github.com/heylid/lid-system-docs/blob/main/docs/extensions.md).

## License

MIT, see [`LICENSE`](LICENSE).
