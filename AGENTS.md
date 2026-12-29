# agent-kit

The kit is developed, tested and released in this repository. It is written for people who don't know its authors.

- Nothing private goes in: no names of people or clients, home paths, prices, production data, secrets or links into someone's notes. `bin/check-staged` compares a commit with the name list in `~/.config/agent-kit/name-denylist.txt`, and gitleaks looks for secrets. Your own notes and rules live in your brain folder, outside this repository.
- Work on a short-lived branch and open a pull request into `main`. Commit messages follow Conventional Commits 1.0.0.
- A change to `kit/` adds a line to `CHANGELOG.md` in the same commit.
- Docs follow the change: when a user will notice it, the same commit updates `kit/README.md`, `kit/docs/`, `README.md` or `docs/`. A new skill or hook gets its sentence in `bin/public-docs.json`; then run `bin/public-docs write`. `bin/public-docs check` finds stale lists, dead links and names of commands that are gone.
- Every skill and hook declares `origin`, `licence` and `share` (`kit/docs/metadata.md`). A new tool, skill or package goes through `kit/docs/vetting.md` first.
- A feature works in Claude Code, Codex, Grok and Antigravity, or the same change lists its gap in `docs/reference/tools.md`.
- Prove install changes on a throwaway `CLAUDE_CONFIG_DIR`, never on a real profile.

## Tests

- While working, run only the affected suites: `bin/tests-affected` (`--list` shows them). A commit runs no suite.
- The full run happens at a release: pushing a tag runs every suite without a valid pass on that commit (`bin/release-gate`) and refuses the push when one fails.
- Suites live one folder deep by area (`tests/<area>/*.test.sh`). `tests/live/` calls real services and runs only at a tag. `tests/launcher.test.sh` and `tests/package.test.sh` test the installer and the Windows package.
- `.github/workflows/windows.yml` runs the kit on a real Windows computer, for branches with `windows` in their name.

## Set up a clone

`mise install`, then `lefthook install`. The report service in `services/bug-report/` has its own README and `npm test`.
