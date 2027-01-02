# agent-kit

The kit is developed, tested and released in this repository. It is written for people who don't know its authors.

- Nothing private goes in: no names of people or clients, home paths, prices, production data, secrets or links into someone's notes. `bin/check-staged` compares a commit with the name list in `~/.config/agent-kit/name-denylist.txt` (you write it, one name per line; without it that scan is skipped with a warning), and gitleaks looks for secrets. Your own notes and rules live in your brain folder, outside this repository.
- Work on a short-lived branch and open a pull request into `main`. Commit messages follow Conventional Commits 1.0.0.
- A change to `kit/` adds a line to `CHANGELOG.md` in the same commit.
- Docs follow the change: when a user will notice it, the same commit updates `kit/README.md`, `kit/docs/`, `README.md` or `docs/`. A new skill or hook gets its sentence in `bin/public-docs.json`; then run `bin/public-docs write --draft`. `bin/public-docs check --draft` finds stale lists, dead links and names of commands that are gone.
- Every skill and hook declares `origin`, `licence` and `share` (`kit/docs/metadata.md`). A new tool, skill or package goes through `kit/docs/vetting.md` first.
- A feature works in Claude Code, Codex, Grok and Antigravity, or the same change lists its gap in `docs/reference/tools.md`.
- Prove install changes on a throwaway `CLAUDE_CONFIG_DIR`, never on a real profile.

## Tests

- While working, run only the affected suites: `bin/tests-affected` (`--list` shows them). A commit runs no suite and no hook test.
- A pull request into `main` runs the affected hook suites (`kit/hooks/*/test.sh`) on GitHub, on the commit the merge would make: the check `hook tests` (`bin/hook-check`). So for a pull request, run the others here with `bin/tests-affected --non-hooks`, once, on the final commit. Without a pull request, run them all: `bin/tests-affected`, and `bin/tests-affected --linux-only` on Linux.
- `bin/hook-inputs.tsv` says which kit files each hook reads, so a change to a shared file runs the right hook suites. A new hook gets a row, or `bin/tests-affected` stops. A new file that a hook or its tool loads gets one too, and nothing tells you when that row is missing: a change to the file then runs no hook suite.
- The full run happens at a release: pushing a tag asks for a pass of every suite (`bin/release-gate`) and refuses the push when one is missing or failed.
- At a release the suites count from GitHub, on exactly the released commit (`bin/github-passes`). `.github/workflows/macos.yml` runs every suite and hook test that no list names on GitHub's Mac computers, and the push is refused without that pass; one that your own computer recorded does not replace it. A suite that `bin/linux-suites.tsv` lists counts from GitHub's Linux systems; add one there only with the evidence the file asks for. Only the suites of `bin/laptop-suites.tsv` run on the Mac of the release; add one there only when GitHub's Macs cannot run it, with the reason. `AGENT_KIT_RELEASE_ALL_HERE=1` runs them all on the Mac; `bin/release check` and the tag push both need it in their environment, and the push guard takes no variable on the push line: the agent is started with it, or a person pushes.
- A branch with `macos` in its name runs the Mac's suites on each push. `tests/macos/seconds.tsv` holds their times, which split them into parts; a suite without a time works too.
- A suite that runs for 30 minutes is stopped and fails, and the others go on. `AGENT_KIT_SUITE_RUN_LIMIT` sets the limit in seconds, 0 for none.
- Suites live one folder deep by area (`tests/<area>/*.test.sh`). `tests/live/` calls real services and runs only at a tag. `tests/launcher.test.sh` and `tests/package.test.sh` test the installer and the Windows package.
- A suite that lacks a tool ends as `SKIP`, with the reason under it. That is no pass: the run exits 1, and a tag push is refused. In a suite, say it with `incomplete` and end with `end_suite` (`tests/results/incomplete.sh`).
- The suites of the code checks need oxlint and Vue: set `AGENT_KIT_TEST_NODE_MODULES` to a `node_modules` folder that holds `oxlint` and `vue`; it is only read. Set it for a release run too (the tag push); nothing sets it for you.
- `tests/linux-*.test.sh` count on Linux only. `tests/linux/build.sh` runs them on GitHub with the tools they need: the affected ones for a pull request (the check `linux package tests`), all of them for a tag, before anything is published (the `build` job of `linux.yml`). `bin/tests-affected` names the affected ones and leaves them to the check. A tag push from a Mac lists them as `PENDING`: the release is good only when the `build` job has passed on that commit. To run one here on Linux, get the tools with `packaging/fetch-linux-tools` and name it: `tests/run.sh tests/linux-repo.test.sh`. A new one goes into `PACKAGE_SUITES` in `build.sh` too.
- `.github/workflows/windows.yml` runs the kit on a real Windows computer, for branches with `windows` in their name.

## Release

This repository releases with `bin/release`, not with the kit's `/release` skill. Start when the owner's latest message is `release vX` (`vX.Y.Z-rcN` is a rehearsal), on a Mac, on a clean checkout of the tip of `main`:

1. `bin/release check vX`, in the background, with `AGENT_KIT_TEST_NODE_MODULES` set.
2. `git push origin vX`, as a call of its own, so the push guard judges it by the owner's word. The pre-push hook runs the release gate.
3. `bin/release finish vX`, in the background.

Exit 3 from `finish` means the run waits for the approval. Give the owner the link and the click it prints at once, and in the same turn start `bin/release finish vX --wait` in the background: nothing else starts the release again after the click. After a failure, fix what it names and run the command it prints; it goes on from there. [CONTRIBUTING.md](CONTRIBUTING.md#release) has what each call does.

## Set up a clone

```sh
git clone https://github.com/AI-Crew-team/agent-kit.git
cd agent-kit
```

Install [mise](https://mise.jdx.dev), [lefthook](https://github.com/evilmartians/lefthook), [gitleaks](https://github.com/gitleaks/gitleaks), `node`, `python3`, `go` (the code checks read the kit's one Go file with it, and their suites need it) and the [programs the kit needs](README.md#linux). Then run `mise install` and `lefthook install`.

The report service in [services/bug-report/](services/bug-report/README.md) has its own README and `npm test`.
