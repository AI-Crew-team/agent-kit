# Adapt mode

Adapt mode puts the kit's files into a project that already exists. It runs no generator, creates no app, and never deletes or empties a file. Everything else in [SKILL.md](../SKILL.md) holds: the question format, "I'm not sure", lookups, the answers file built with `jq`.

## Choosing the mode

After preflight, look at the current folder with read-only git commands and propose one mode in one sentence.

- A git repository with files: "This folder already has a project. I will adapt it to the kit and create nothing new. Is that right?"
- Files and no git repository: say that adapt mode needs a git repository, give `git init`, and stop. The person runs it, makes a first commit if they want the committed layout, and types `/scaffold` again.
- An empty or missing folder: new-project mode.

The skill never switches mode on its own. The person's answer decides. A no to the sentence above ends the run, or goes to new-project mode only when the person asks for a new project in a new folder.

## What the skill reads

The isolation rule of SKILL.md changes here, for adapt mode only. The skill reads this project's own files: its instructions file (`AGENTS.md`, or `CLAUDE.md` when there is no `AGENTS.md`), its task runner file (`package.json` scripts, a `Makefile`, `justfile` and the like), its `.gitignore`, and its existing `agent-kit.json`. It reads no other project, lists no folder next to this one, and never asks a subagent to.

## Audit

The audit runs first, before the plan of step 1 and before any question. It reads manifests and file names only: `bash <skill folder>/scripts/audit.sh scan <project> --track <track>` prints one line per finding (kind, id, size, text). `references/eol.json` holds the end-of-life data and is dated: the `checked` date is today's on the day it is written, and the `researcher` agent of the watch list rechecks the file on each run and fixes it when a release schedule has moved.

A finding is critical or an improvement, and small or large. The five critical problems, each with the command behind it:

- A runtime past end of support (the Node, Go or Python version pinned in `.nvmrc`, `.node-version`, `engines.node`, `go.mod` or `pyproject.toml`, compared with `references/eol.json`).
- A known vulnerability of high severity: `pnpm audit --audit-level high`, `npm audit --audit-level=high` or `govulncheck ./...`, chosen from the manifest. `AGENT_KIT_AUDIT_VULN_CMD` replaces it. A missing tool is not a finding, and one that does not answer `--version` is missing.
- A secret in the repository: `gitleaks` over the working tree and the history. The value is never printed. Rotate it first, then remove it.
- No lockfile (a Go module with `require` and no `go.sum` counts).
- No automated check: no test script, test runner, test file or tests folder.

Improvements are everything else: no linter, no formatter, no test runner, ESLint where the house tool is oxlint (`replace-eslint`), and a framework several majors behind (`migrate-framework`). A tool the house stack replaces is an improvement, not a critical problem.

- Small findings are fixed in the same run: `bash <skill folder>/scripts/audit.sh fix <project> --check "<the project's check>"`. Set `AGENT_KIT_AUDIT_REPLACE_CMD` to the replacement command below; with it unset the script prints `skipped: replace-eslint (no replace command)`. The same run adds the house tools for `no-linter` (oxlint), `no-formatter` (oxfmt), `no-test-runner` (vitest) and `no-lockfile` (the package manager). Each fix is one commit when the project's check passes after it (`kept: <id>`, so the tree is clean for the adapt step), and a tool replacement counts as small only then. When the check fails, the script reverts the change and files a tracker item, because in a large project a new linter can fail on hundreds of existing lines.
- With no tracker script in the project yet, a failed fix's title goes to the pending file (git ignores its folder), and so does a title that the script refuses. Once the adapt run has copied the tracker script, file each line of it with the script's `new M` command, the title on stdin, then delete the file. With the Lanify tracker, put `AGENT_KIT_LANIFY_WRITE=1` in front of the command:

```
bash scripts/tracker.sh new M < one-title-per-run
# the pending file: private/pending-items.txt
```

- Large findings become tracker items only after the person's yes.
- An existing project with nothing found keeps its stack and gets the factory parts.
- Layout: `bash <skill folder>/scripts/audit.sh layout <project>` reads folder names only, never a source file, and says whether the project fits [layout.md](layout.md): a top-level folder outside the fixed names, and whether a server module has the three layers. It is a report. Adapt mode never moves files, and the answers file takes no `parts` here.

Default replacement command for ESLint to oxlint, as the skill sets it: remove `eslint` and its plugins and configuration file from the dependencies, add `oxlint`, point the `lint` script at `oxlint`, and keep the project's own rules out of scope. The Vue template rules oxlint lacks are not carried over.

How each track sees the result. The technical track gets the full list with tool names. The non-technical track gets the critical problems and the large proposals in plain words, one at a time, each with the risk and a rough cost, and is asked before anything is filed.

## The questions

One question per message, in the question format of `SKILL.md`. Propose an answer from what you read, so a yes accepts it. Every choice question ends with "I'm not sure".

1. **Commit or private.** "May the kit's files be committed to this repository?"
   - Yes, the committed layout: `agent-kit.json` at the root, scripts under `scripts/` (the structure check in `<project>/scripts/structure/`, with `structure-baseline.json` at the root; the code checks in `<project>/scripts/lint/` with their baselines), and the "Task tracking" section in the instructions file. The script makes one commit on a new branch `kit-setup`, staged by name: the files it wrote, and what the mutation tool's install command added, changed or deleted. Untracked files count as uncommitted even when `status.showUntrackedFiles` hides them. Before the first write it refuses, with exit 2 and nothing written: uncommitted changes (name the files and ask the person to commit or stash them), a symbolic link at a file it writes, temporary ones and git's `info/exclude` included, or on the way to one (in the private layout `private/` itself may be a link), a file where it needs a folder or a folder where it needs a file, a `private/scaffold-answers.json` or `private/scaffold-state.json.tmp` that no run left (the answers file passed, or an equal copy of it, is fine), and, for the committed layout, an ignore rule that covers a file it would commit (the message names the rule: change it, or choose the private layout). A check that fails in the trial run also stops it there. A failure after the first write undoes nothing, in both layouts: whatever failed, the run keeps that exit code (1 for a step of its own), lists the files the run wrote and the branch it was on, and says for a mutation tool install that the command may have changed more. Pass that on. The same command goes on where it stopped while those files are as the run left them; otherwise it exits 2, names the paths and gives the steps to start over by hand. It never removes or restores a file, and never runs `git reset` or `git clean`. A repository with no commit needs "make a first commit" before this layout.
   - No, the private layout: `private/agent-kit.json`, `private/scripts/`, `private/structure-baseline.json` and the code checks' baselines beside it, the ignore lines in `.git/info/exclude`, and the section in `CLAUDE.local.md` at the repository root. Nothing is committed and `git status` stays clean. It works in a repository with no commit.
   Answers field `layout`: `committed` or `private`.
2. **Code host, branches and environments.** The code host, proposed from the `origin` remote (a host named github gives `github`, one named gitlab gives `gitlab`, any other plain git) and confirmed (`code_host`). With no remote the skill proposes creating one after the adapt (`--create-remote` is not part of adapt mode), and until then the code host is plain git. Which branch is the dev branch and which is production (`dev_branch`, `prod_branch`). How each is deployed (`dev_deploy`, `prod_deploy`). The commands that start the preview and stop it, run the smoke checks on dev and on production, and run the end-to-end suite (`preview`, `preview_stop`, `smoke`, `smoke_prod`, `e2e`). Each has "I'm not sure". That writes the template's placeholder, which exits 2 and names its key. The hand-over lists every such key as not set. Then, when the code host is github or gitlab and the two branches differ, offer the hourly merge as a choice: a) off (recommended, the default), or b) on, a ready change request merges into the dev branch by itself after a quiet hour, never into production. It is off without the `auto_merge` key. On sets `auto_merge` to `on`, which writes `"auto_merge": {"after_minutes": 60}`; off leaves the field out, or sets it to `off` when the existing `agent-kit.json` turns it on; no answer keeps what an existing `agent-kit.json` says.
3. **Check, tests and runtime paths.** The project's check command (`check`), the paths that hold tests (`test_paths`) and the paths that hold code that runs in production (`runtime_paths`). Propose them from the task runner file. The script puts the folder structure check (`kit-docs/structure.md`) in front of `check`, and keeps the project's own command once behind it. It takes the structure profile that fits, part by part with a `parts` map, and stops before writing anything when none or several fit: ask for the answers field `profile`, or set `parts.<name>.profile` in `agent-kit.json`. Behind it go the code checks that can read the project's files: hard-coded values (`literals`) and Vue templates (`vue-template`), from `<project>/scripts/lint/`. A check whose tool is missing (no `go`, `python3`, oxlint or ESLint, or Vue compiler) is not added, and the hand-over says what to install and which commands add it: pass that on. A check that fails or is killed stops the script with the check and the reason: fix that and run the same command again. A later run that ends well names each left-out check again while `check` does not call it. When the kit's scripts would push the project's `scripts/` past the folder limit, those copies are listed in `layout.exclude` as `vendored`. A project that formats with oxfmt or prettier gets the copied folders into `.prettierignore`. A private layout is adapted in the main worktree only. When the run ends with findings no baseline can hold, the check fails until they are solved: say so and pass on its lines. CI that runs `check` needs the full git history. The script fills `land`, `risk_paths` and `critical_modules` without a question.
4. **Tracker.** "Does this project already track its work somewhere?"
   - Yes, with an adapter the kit ships ([options.md](options.md)): run the row's `signed_in` command. It is the adapter's `statuses` command, which needs the tracker's credentials in the environment. Name the variables from the row, never ask for a secret in the chat, and never put one on a command line. If it fails, tell the person to start the session with the variables set from their own secret store, then recheck. Show the status list it prints. `tracker` holds the adapter's name.
   - Yes, with another tracker: the person types its statuses, or you read them with the tracker's MCP tools when the session has them. `tracker` holds `agent:NAME`. When the session reaches it through MCP tools, ask for the name of its MCP server, and show the names you see in `.mcp.json` and in the profile's `.claude.json`; the answers field is `tracker_mcp_server`. Take `none` when the session uses a command line tool instead. With no answer leave the field out and say that the autoloop will not start until `tracker.mcp_server` is set.
   - No: offer the file tracker and the shipped adapters. Run `bash <skill folder>/scripts/pick.sh tracker <code host>` and recommend its first line with its reason, as step 5 of `SKILL.md` does for a new project: `lanify` only when this computer is connected to Lanify, else the code host's own issues (GitHub) or the file tracker. It is a recommendation: the person chooses. For `lanify`, check the connection first and offer the connection step when it fails, as step 5 of `SKILL.md` does; then ask for the Lanify project key (`tracker_project`), run the row's `signed_in` command with `AGENT_KIT_LANIFY_PROJECT` set to it, and take the statuses from the list it prints. For another shipped adapter, propose the default six statuses: `backlog`, `to-do`, `in-progress`, `review`, `merged`, `done`.
5. **The moments.** Show a table with one row per moment: when it happens, and the proposed status. Choose the status from the tracker's own list by name similarity, or "nothing" when no status fits. The person corrects any row. Nothing in an existing tracker is created or renamed.

   | Moment | When it happens |
   |---|---|
   | `planning-started` | `/planning` takes an M, L or XL item |
   | `spec-approved` | the spec is approved |
   | `build-started` | `/build` starts building |
   | `build-finished` | the build is done and handed over |
   | `landed` | the change is merged into the dev branch |
   | `release-checked` | every test on dev passed |
   | `released` | production is live and its smoke passed |
   | `sent-back` | a test failed, or a fix starts after "not ready" |

   The answers field `moments` holds all eight keys. The default map moves `planning-started`, `build-started` and `sent-back` to `in-progress`, `build-finished` to `review`, `landed` to `merged`, `released` to `done`, and leaves `spec-approved` and `release-checked` as `null`. A shipped adapter's value is `scripts/tracker.sh move <N> <status>`, with `--close` after the status for `released`. Write it in this plain `scripts/` form in both layouts; the script rewrites the path to `private/scripts/` for the private layout, also after an interpreter word (`bash scripts/tracker.sh ...`). With `lanify`, the script puts `AGENT_KIT_LANIFY_WRITE=1` in front of each writing command (the moments, `new`, `create_slice`, `file_bug`), in both modes, so write the moments without it. An `owner:` or `agent:` value stays as written. Another tracker's value is an `agent:` line when the session reaches it through MCP tools, otherwise an `owner:` line the person does by hand. A moment with no status is `null`.
6. **Write mode.** "May sessions write to the tracker themselves?" Three answers in plain words, as [options.md](options.md) has them. The answers field is `writes`.
7. **Sizes.** "Which value means XS, S, M, L, XL?" when the adapter reports an estimate field, with a proposal. Otherwise one line saying sizes are kept in the item's folder, and `sizes` stays empty.
8. **Slices.** One sentence saying what a slice will be in this tracker, as options.md says.
9. **Mutation testing.** The question in options.md. On `on` or `ready` in a project that has code, offer the baseline: "Shall I file an item for a module-by-module mutation baseline of the existing code?" A yes files it through `tracker.new` under the write mode, after the script has run. It is no script step.
10. **Feature docs location.** The question in options.md, "Feature docs". With `feature_docs` in the existing adapter (`agent-kit.json`, or `private/agent-kit.json` in the private layout), show it as the current answer, recommend keeping it, and put it in the answers only when the person changes it; no answer keeps what the adapter says. An adapter without the key counts as never asked: ask for a choice. With the private layout of question 1, shared is refused: offer the committed layout first. Show the current approvers the same way. A change from shared to private removes `feature_docs_approvers`, so say that in the playback. Answers fields `feature_docs` and `feature_docs_approvers`.
11. **Playback and yes.** Write the answers file to a temp path, run the script with no action flag and print every answer read back from that file, then its plan: each file it writes or leaves alone, the commit on `kit-setup` for the committed layout, the mutation tool install when `mutation` is `on` or `ready`. Ask "Is this right and complete?". A no names the answer to change and the questions that depend on it.

## Switching feature docs

For a project that already has its adapter, the script changes only where feature specs and plans live. It runs inside the project and takes no answers file:

```
bash <skill folder>/scripts/scaffold.sh --feature-docs private|shared [--approvers ID,ID] [--yes]
```

Without `--yes` it prints what would change and writes nothing. Show that, ask the question of options.md, "Feature docs", with the current value, and run with `--yes` on a yes. It finds the adapter as the kit does, changes only `feature_docs` and `feature_docs_approvers`, and commits nothing: in the committed layout, say that `agent-kit.json` has an uncommitted change. It refuses shared for a private layout, so offer the committed setup first. Open items finish in the mode they started in. Switching publishes nothing and deletes nothing.

## Old tracker keys

A project whose `agent-kit.json` has `tracker.set_status` is on the old eight statuses. Read its commands, never the project's code. Propose a `moments` map by name similarity between the statuses the old commands set and the tracker's status list, and ask the person to correct it. At the playback say that the old `set_status` and `release_items` keys will be removed. On a yes, put `"migrate_old_keys": "yes"` in the answers. Without it the script leaves both keys in place. Whatever the answer, the script adds every tracker key the block lacks (`new`, `writes`, `moments`, `size` when the tracker has sizes, `show`, `create_slice`, `file_bug`, `name`) and keeps the values already there.

## Running it

Run the script once with `--yes`. It changes only the keys the answers cover in an existing `agent-kit.json`, copies scripts only where the path does not exist, replaces the "Task tracking" section between its own marker lines, adds the ignore lines, and ends with `kit-bin/doctor --project` on the result. Show every doctor line that is not ok. A second run with the same answers changes nothing.

## The hand-over

First see to the hourly merge, unless the script's line says it is off or does not apply, or there is no remote yet: `kit-bin/landing/auto-land --add <target>`, then, when `--job-status` says no timer runs, the profile's own `kit-bin/landing/auto-land --install-job` (step 11 of `SKILL.md` has the path and what to do when a step is refused). Then `--applies --project <target>`, and tell the person its line. In the committed layout the adapter is on `kit-setup`, so the timer skips the project until the person merges that branch: say so. The playback names both the line and these two steps, so the person's yes covers them.

With the Lanify tracker, ask the question "Show sessions" of [options.md](options.md), also when the project was adapted before and only this person is new to it, and name its step "Connect the repository in Lanify" with the link in the block below.

One block. What was created. The commit message hook: the script installs git's commit-msg hook (Conventional Commits 1.0.0) and pre-push hook (branch names `<type>/<id>-<slug>`) in the repository and writes `commits_since` into `agent-kit.json`, so only commits from now on are checked; when the repo's hooks run through a hook manager or it has its own commit-msg hook, pass on the script's line on what to add. For the committed layout: the work sits on `kit-setup`, the branch checked out before has the same head as before, and the person merges it with `git merge kit-setup` from the branch they choose, or reviews it first. Each key listed as not set. Each of the land and tracker scripts the script left alone: a short difference in full, a long one as a count of changed lines and the `diff -u` command that shows it. A tracker script left alone that has no `move` command gets its own line: the moments need it. For the private layout: nothing was committed. Last, a new session in the project's full path and one command in a fenced block: `/build <N>` for an XS or S item, `/planning <N>` for M and up.
