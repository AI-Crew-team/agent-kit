# Playwright for hands-on testing

Every hands-on check (the `manual-tester` agent in `/playtest` and `/release`) drives a browser through the Playwright MCP server, `@playwright/mcp`. The kit holds the setup and the rules. The server itself is installed only in a project that needs it, never for the user, so a project without it has no `mcp__playwright__*` tools.

## Adding it to a project

1. Add the package as an exact dev dependency, from the repo root: `pnpm add -D --save-exact @playwright/mcp@<version>` (or the project's package manager). In a pnpm workspace (a `pnpm-workspace.yaml` at the root), add `-w`; pnpm refuses `-w` anywhere else. Use the npm `latest` tag. Every release pins an alpha `playwright` build, so the server uses its own browser apart from the project's `@playwright/test`.
2. Download that browser once: `pnpm exec playwright-mcp install-browser chromium` (npm: `npx --no -- playwright-mcp install-browser chromium`).
3. Copy the `playwright` entry from `templates/project/mcp-playwright.json` (pnpm) or `mcp-playwright.npm.json` (npm) into the project's `.mcp.json` and commit it.
4. Approve the server once when Claude Code asks, in each profile that works on the project.

## The flags, and why

- `--browser chromium`: Playwright's own Chromium, never the owner's Chrome and its signed-in profile.
- `--isolated`: the profile lives in memory and is gone when the session ends. No sign-in, cookie or test data carries from one check to the next, and two sessions can test at once.
- `--output-dir private/playwright`: screenshots and traces go into the project's gitignored `private/` folder.
- `--` in the npm entry: with `--no`, npx reads the flags right after the package name, up to the first plain argument, as its own npm config. Plain `npx` and `npx --yes` pass them on. Without `--`, the server gets only `chromium private/playwright` and exits. Claude Code shows that as `CONNECTION_CLOSED`.

Headed, so the owner can watch. Nothing else is turned on: `--caps` stays empty (no vision, PDF, network routing or devtools tools).

## Rules

- `browser_run_code_unsafe` runs any JavaScript in the server process, which the package itself calls RCE-equivalent. `settings/claude/playwright.json` denies it in every profile.
- Data: a preview and dev may be written freely, production never (`stages.md`).
- `--allowed-origins` is not a security boundary (its README says so); the kit does not rely on it.

## Electron

Neither `@playwright/mcp` nor `@playwright/cli` launches Electron. Only a CDP attach is possible, `--cdp-endpoint http://127.0.0.1:<port>`, to a dev build started with `--remote-debugging-port=<port>`. At `/release` step 4 the session starts the desktop dev build against dev with a CDP port (for example in a temporary Docker container), and the tester attaches to it. A desktop line Playwright still cannot reach goes under `## After release (exception)`, a check for the owner in production after the release. The attach is not tested yet. Until it is, every desktop line ends there.

## Not adopted

`@playwright/cli` needs no MCP server and uses fewer tokens, but it installs its own skill files into `.claude/skills/`. The kit keeps one browser tool, the MCP server, so every project tests the same way.
