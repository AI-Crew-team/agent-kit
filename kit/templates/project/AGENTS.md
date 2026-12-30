# <Project name>

<One sentence: what this project is and who uses it.>

## Commands

- Check (lint, types, tests for one change): `<command>`. This is also `check` in `agent-kit.json`.
- Start the app for a hands-on check: `<command>`. It prints the address.
- Full E2E suite: `<command>`, or "none".

## Branches and worktrees

- The main folder stays on the dev branch (`<develop or main>`). Nobody edits code in it.
- Each item is built in a git worktree inside the project at `.worktrees/<N>-<slug>`, made with `git worktree add -b <branch> .worktrees/<N>-<slug> <dev branch>` from the main folder. `.worktrees/` is gitignored. If the test runner or linter scans the whole repo, exclude `.worktrees/` there too, or it runs every worktree's copy.
- Branch names: `<type>/<id>-<slug>`, the type from the commit types below (mostly `feat` or `fix`), the item or slice id as the tracker writes it (`123`, `ENG-42` in capitals, a local slice `12.1`), then a lowercase slug with single hyphens: `feat/123-login-page`. An item, with slices or alone, lands from its branch (`land.sh` reads the id from the name); a slice's branch merges into its parent's branch, never into the dev branch. Git's pre-push hook refuses a new branch with any other name; rename it with `git branch -m`.
- Commit messages follow Conventional Commits 1.0.0 (https://www.conventionalcommits.org/en/v1.0.0/): `type(scope)!: description`, with a type from build, chore, ci, docs, feat, fix, perf, refactor, revert, style and test, then a blank line and a short body when the why is not obvious. The scope is optional; `commit_scopes` in `agent-kit.json`, when set, lists the allowed ones. A breaking change gets `!` before the colon, or a footer that starts `BREAKING-CHANGE:`, with the hyphen, since git reads no trailer with a space in its token.
- Keep the trailers in the last paragraph: `Stage: test` on a commit that changes a test file, whose type is then `test`, and `Refs: <N>` on a commit that lands an item. `check-tests.sh` and `landed-refs` read them.
- Git's commit-msg hook (`kit-bin/checks/commit-hooks repo` puts it in) refuses any other message, and `catch-up` refuses to land a branch that holds one. Never commit with `--no-verify`.

## Specs and briefs

- Specs live in `<the tracker issue body | docs/specs/<N>-<slug>.md>`.
- Sizes: the kit's table in `stages.md`, unless this project defines its own here.

## Task tracking

- Tracker: `<tracker name>`. `agent-kit.json` `tracker` says how each command runs.
- Filing an item: `<how an item is filed>`.
- Writes: `<what agents may write to the tracker>`.
- A slice is `<what a slice is in this tracker>`.
- Size map: `<how the tracker's estimates map to XS to XL, or "none">`.
- When a moment comes, the tracker follows: `<one line per moment that does something, as in "when the build starts, the item moves to In Progress">`.

## Tests

- Test files: `<globs>`, the same as `test_paths` in `agent-kit.json`.
- The check refuses a commit that changes a test file without a `Stage: test` trailer (`scripts/check-tests.sh`, copied from the kit's `templates/project/`).
- A bug gets a failing test before its fix.

## Hands-on checks

- Theme first: `<light | dark>`. Width first: `<1280 | 390>`.
- Sign-in on a preview: `<how a tester signs in, or "none">`.
- Design boards for a changed screen: `<where they live, or "none">`.

## Never touch

- `<paths or data agents must never change: production config, real user data, generated files>`.
- Production is never written to; previews and dev may be.

## Merging and releasing

- The hourly merge is off unless `agent-kit.json` has an `auto_merge` key (`{"after_minutes": 60}`). With it, a change request into the dev branch that `/playtest` says is ready merges by itself after a quiet hour, never into production. Each computer merges only the requests its own agents opened. It also needs the project on the auto-land list and the timer job (`kit-bin/landing/auto-land --applies` says whether both are there); the `wait-for-owner` label holds one request, and `"auto_merge": false` or no key turns it off. That merge does not run `scripts/land.sh`. The owner's "merge #N" runs it, hourly merge or not. `<any daily limit or report the owner wants>`.
- Per-release review: `<for example /code-review once per release, or "none">`.
- Release tag format: `<release tag format>`.
- How code reaches the remote: `<how code reaches the remote>`.
- When an item lands, the working files of its handoff folder `private/features/<N>-<slug>/` move to the holding folder for 30 days; `kit-bin/landing/task-files restore <N>` brings them back. After its `released` moment the folder shrinks to `private/shipped/<N>-<slug>/` (`kit-bin/landing/handoff-archive --apply`, run by `/release` without a question), and that record goes 30 days after the release. `kit-bin/landing/catch-up` removes the worktree it landed. `kit-bin/landing/sweep`, after a landing and at the start of every stage, removes every other finished worktree in a folder where sessions make them, unless `~/.config/agent-kit/settings.json` has `"remove_finished_worktrees": "none"`, which lists them. It also deletes merged short-lived branches, here and on the host, when `agent-kit.json` names `environments.dev.branch` (without it nothing is deleted) and there is positive proof: the landing that merged the branch, or the code host's merge after the first cleanup. What only git shows as merged stays until a person runs it with `--old-branches`. `"remove_merged_branches": "none"` turns deletion off. Each deletion prints the command that brings the branch back; the log is `agent-kit/deleted-branches.tsv` in the git common folder.

## Glossary

- Domain terms live in `<GLOSSARY.md | docs/glossary.md>`; decisions in `<docs/adr/>`. Planning writes new terms there as they settle.

## Findings outside a change

- A defect of the change is fixed in it. Only Critical and Bug issues are filed, in `<tracker>`, plus one item for a workaround the reviewer marks (`Workaround:`).
- Everything else is one line in `private/noticed.md`, read weekly.

## Risk areas

`<money, auth, dates, migrations, or the project's equivalent>`. A change there gets an adversarial test and a security review. Same list as `risk_paths` in `agent-kit.json`.
