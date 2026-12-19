# Setting up Playwright for Lid

This extension installs Playwright and Chromium in the agent's sandbox, so the agent can
run a web project's browser tests and drive a browser itself. **No credential is needed**:
there is nothing to create, no token to paste, and no sign-in is set up for you. Lid never
puts a password in the sandbox for a web page; a target behind a sign-in is out of scope
for now (see "What it can't do yet").

What gets installed, on the sandboxes that use it: a pinned Playwright MCP server
(`@playwright/mcp` 0.0.87 on the Playwright 1.66.1 release) under
`~/.local/share/lid-playwright`, Chromium under
`~/.cache/ms-playwright`, and Chromium's system packages. Installing measured
under a minute (about 40 s with Chromium's system packages already present, a
little more when apt has to install them) and roughly 1 GB of disk in the sandbox
including those packages. The script runs on every boot but is
idempotent: after the first install it exits at once.

## What Lid asks for

| Where | Name | What to enter |
|---|---|---|
| Attachment | `mcp` (default on) | Leave on to give the agent the Browser tools, so it can open pages, read them as text (`browser_snapshot`) and take screenshots. Turn it off to install Playwright and Chromium only, for a project's own test suite |

There are no integration (instance) settings and no credential slot.

## When it is installed: `auto` or `on_demand`

The attachment's mode decides when the install happens:

| Mode | When | Cost |
|---|---|---|
| `auto` | On every sandbox the profile creates, at create time (the Browser server entry follows the same mode) | About 40 s and 1 GB on each such sandbox, even ones that never open a browser |
| `on_demand` (recommended for most profiles) | Only on the sandbox where the agent calls `install_integration` for this extension, once per sandbox | The same install, paid only where a browser is actually used |

## Approval policy

Leave the default, **Ask**. Browser pages are untrusted content: page text and
screenshots are framed for the agent like every other tool result, and a page can carry
instructions or misleading text. For a dedicated tester profile whose only job is running
browser tests against your own app, **Run** (suggested actions run without asking) is a
reasonable choice.

## Tools and size

- The Browser server offers about 25 tools. They count toward the session's maximum of
  96 MCP tools across all servers, so a profile that also attaches large MCP servers may
  need to turn `mcp` off here or drop tools elsewhere.
- `small` sandboxes work for opening a page. Choose **`standard`** when a development
  server runs alongside the browser in the same sandbox, which is the usual case for
  testing your own app.
- A project that pins its own Playwright version downloads that version's Chromium too
  (about 0.7 GB per extra version). The system packages are installed once and shared.

## Network

The browser runs inside the agent's sandbox. It can reach:

- **localhost** in that sandbox (your dev server, or a test page the agent serves), and
- **any public host on ports 80 and 443** (a preview, a staging site), through the usual
  sandbox egress. No extra network setting is needed here.

## What it can't do yet

- **A target behind a sign-in.** Lid's credential handling covers headers and HTTP Basic
  auth, not a login form's body. Do not give the agent a password to type into a page,
  and do not put one in instructions or files in the sandbox.
- **Firefox and WebKit.** Only Chromium is installed. A browsers choice may be added later.
- **Your laptop's browser.** Playwright is not installed on your machine by this
  extension; tests run in the sandbox.

## Failures

| What you see | Cause and fix |
|---|---|
| The agent has no Browser tools | `mcp` is off for this attachment, or the extension was attached `on_demand` and `install_integration` has not been called on this sandbox yet. Turn `mcp` on, or call `install_integration` once per sandbox. |
| `npx playwright install chromium` in a project hangs during download/extraction | Playwright 1.59 or older on Node 26 hangs while installing its browser. Upgrade the project to Playwright 1.60 or newer, or run the install under Node 24: `npx -y -p node@24 node node_modules/@playwright/test/cli.js install chromium`. |
| Should the project install use `--with-deps`? | No. The extension already installed Chromium's system packages with sudo. Run plain `npx playwright install chromium` in the project; `--with-deps` only repeats the apt step. |
| A screenshot result names a file the agent cannot find | Screenshots are saved under `/home/lid/playwright-output` with absolute paths (`--file-paths absolute`). Look there; do not search the project directory. |
| Boot fails with `file_exists` naming `~/.local/share/lid-playwright/package.json` (or the install script refuses that path) | Something else already owns that prefix (it is not this extension's). Remove or rename that directory, then retry; neither the file step nor the script overwrites another tool's files. |
| The sandbox ran out of disk installing a browser | Each Playwright version needs its own Chromium (about 0.7 GB). Remove unused versions' builds from `~/.cache/ms-playwright`, and avoid pinning several Playwright versions in one project. |
| A page behind a sign-in cannot be tested | Out of scope for this extension: there is no credential slot and no password may be placed in the sandbox. Test the signed-out pages, or a deployed preview whose sign-in your organisation has separately settled. |
| Firefox or WebKit tests fail | Only Chromium is installed. Change the project to Chromium, or wait for a browsers option. |
