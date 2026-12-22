# Troubleshooting: Browser tools in this sandbox

Symptom → likely cause → next step. All tool names are the core set shipped
by this extension's Browser server (pinned `@playwright/mcp` 0.0.87 on the
Playwright 1.66.1 release, headless Chromium, `--isolated`, no `--caps`).

| Symptom | Likely cause | Next step |
| --- | --- | --- |
| No Browser tools listed at all | The `mcp` attachment parameter is off, or the attachment is `on_demand` and `install_integration` has not been called once on this sandbox yet | Turn `mcp` on, or call `install_integration` once per sandbox. Do not fall back to a password or invent another browser |
| `browser_navigate` fails / blank page | Wrong URL or port, dev server not running or not reachable from inside the sandbox, or the host is not localhost / port 80 or 443 | Check the server is listening in this sandbox, then re-check console messages and the network list before retrying |
| Action times out waiting for the element | Element not yet rendered, disabled, covered, or the page is still loading; or a dialog is blocking | `browser_wait_for` the expected text, take a fresh `browser_snapshot`, and only then act on the new ref. Check `browser_console_messages` at `error` level |
| Strict-mode / multiple-match error | The target resolves to more than one element | Re-snapshot, pick the exact `[ref=…]` of the intended node (role + accessible name), or narrow with `browser_find`, a scoped snapshot, or a unique selector. Never guess the first match for a destructive action |
| Ref/target “not found” after an action | Stale ref: navigation, re-render, dialog, or tab switch invalidated the snapshot that produced it | Do not retry the old ref. `browser_snapshot` (or `browser_find`) again and act on the fresh ref |
| Expected text never appears after submit/click | The app rejected the action (validation error, 4xx/5xx), or you are asserting on the pre-action page | `browser_wait_for` with `text`/`textGone` (at most 30 s), then snapshot. Inspect the network list (`browser_network_requests`, `browser_network_request` by index) and console errors before retrying the click |
| Everything stalls after a native dialog | An `alert`/`confirm`/`prompt` is open | `browser_handle_dialog` with `accept` (plus `promptText` for a prompt), then re-snapshot |
| File upload/drop fails | Paths must be absolute with this server (`--file-paths absolute`) | Pass absolute sandbox paths to `browser_file_upload` / `browser_drop` |
| Screenshot file “not found” in the project | Screenshots are saved under `/home/lid/playwright-output`, not the project directory | Use the absolute path in the `browser_take_screenshot` result; look under `/home/lid/playwright-output` |
| Asked for `browser_verify_*`, storage, network-routing, DevTools, vision/coordinate, or PDF tools and they are absent | Those are opt-in `--caps` groups (`testing`, `storage`, `network`, `devtools`, `vision`, `pdf`); this extension's server is started without `--caps` | Assert from `browser_snapshot`/`browser_find`/`browser_wait_for` instead. Do not assume those tools exist |
| Page behind a sign-in cannot be tested | Out of scope by design: no credential slot, and no password may be put in the sandbox (PW1, PW9) | Test signed-out pages, or a preview whose sign-in your organisation has separately settled. Never type a password into a page |
| Firefox or WebKit tests fail | Only Chromium is installed (PW3) | Change the project to Chromium, or report that a browsers option is needed |
| `npx playwright install chromium` in a project hangs | Playwright 1.59 or older on Node 26 | Upgrade the project to Playwright 1.60+, or install under Node 24: `npx -y -p node@24 node node_modules/@playwright/test/cli.js install chromium`. Never `--with-deps`; system packages are already installed |
| Disk fills up installing browsers | Each Playwright version downloads its own Chromium (about 0.7 GB per extra version) under `~/.cache/ms-playwright` | Remove unused versions' builds; avoid pinning several Playwright versions in one project |
