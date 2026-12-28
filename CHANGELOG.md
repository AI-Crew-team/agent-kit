# Changelog

## v0.0.3

- `agent-kit` says when a newer version is out, above the list of accounts, for every tool.
- The message at the start of a Claude Code session suggests `agent-kit update`.

## v0.0.2

- Choose accounts and tools from a list with the arrow keys or `j` and `k`, and type to filter it. You no longer type numbers.

## v0.0.1

The first version, for internal testing on Mac and Linux.

- Works with Claude Code, Codex and Grok. Antigravity is included, but we have not tested it in a real session.
- Brings the brain, the skills, the four steps from idea to release, and the refusals.
- Tried on Linux from a local copy: install with the script, update and remove. The Homebrew install is new.

Known limits:

- The merge check trusts the session files your coding tool writes.
- After you type "merge", `gh pr merge` merges whatever the pull request holds at that moment, also a commit made after the review.
- Nothing checks that you asked for a tag before an agent pushes one.
- The refusals stop accidents. An agent that runs a script can get around them.
- `/report-bug` does not exist yet. Write to reports@ai-crew.dev.
- A new Vue project with analytics needs pnpm 12. With pnpm 11, `/scaffold` stops with `ERR_PNPM_IGNORED_BUILDS` for `core-js`. Check yours with `pnpm --version`.
- On a Mac, `agent-kit lanify` refuses a token you type. Connect the Mac with the Lanify connector first; then it asks for none.
