# The pipeline as the check

Most teams run the project's full check in a pipeline for every pull or merge request. Running the same check on a laptop for the same commit is the same work twice. A project that names its pipeline in `agent-kit.json` gets one full check per change, in the pipeline, and none on the computer where the agents work.

## The setting

```json
"check_pipeline": {
  "jobs": [
    "check-repo",
    {"name": "check-code", "when": ["**"]},
    {"name": "check-web", "when": ["web/**", ".gitlab-ci.yml"]}
  ],
  "definition": ["scripts/ci/**"],
  "local": ["task check"],
  "focused": [
    {"paths": ["web/**/*.spec.ts"], "dir": "web", "run": "pnpm exec vitest run {files}"},
    {"paths": ["server/**/*.go"], "dir": "server", "run": "go test {dirs}"}
  ]
}
```

| Key | Holds |
|---|---|
| `jobs` | required: the pipeline's jobs that make the full check, each by its exact name on the host. A plain name is needed for every commit. With `when`, the job is needed when a changed file matches one of the globs. Take the globs from the path rule of the job itself. `["**"]` is for a job that runs for every request but not on the development branch |
| `definition` | globs of files that decide what the pipeline does, beside the usual ones (`.gitlab-ci.yml` in any folder, `.gitlab/`, `.github/workflows/`, `.github/actions/`) |
| `local` | other commands that are the full check or most of it, such as a task runner's name for it. They are refused in every folder of the repository. `check` and every part's `check` are known already |
| `focused` | the narrow commands for a commit in between. `paths` picks the changed files an entry is for, `dir` is where it runs, `{files}` and `{dirs}` become those files and their folders, as words of their own |

In a glob, `**` is any depth and `*` stays within one folder. Write `{a,b}` as two globs, and leave out `[ab]`, `?`, `+`, a backslash and a leading `!`, which the code hosts read in different ways: with one of these the whole setting cannot be used, because a rule that matches nothing would make its job look unneeded.

It works with the built-in GitHub and GitLab drivers. Without the key, a project works as before.

**Where it is read.** From `agent-kit.json` on the development branch of origin, never from the branch at hand, so a change cannot drop or weaken it for itself. A project that keeps its adapter out of the repository has it in `private/agent-kit.json` of the main folder, and then only that file counts. A private file without the setting switches nothing off. When the default branch has no adapter and no private one has the setting, each branch on origin whose own adapter names it as the development branch is looked at. If several with the setting do, nothing passes until `agent-kit.json` is on the default branch. It applies once the change that adds it is merged. A value that cannot be used lets nothing pass and starts nothing.

## What counts as a pass

`kit-bin/checks/check-pipeline passed <commit>` asks the code host each time; nothing is stored. It passes only when all of this holds:

- The pipeline is of exactly that commit, and belongs to a request or a branch of the project itself. A fork's does not count, nor one that a person, a schedule or another program started.
- The request goes into a branch that `environments` names, and did not change its target after the pipeline began.
- The newest pipeline of each such request and branch is green.
- Every needed job is in it and succeeded. A job may be missing only when its own `when` says that the changed files do not need it. The changed files are those since the merge base with the development branch.

Red and cancelled is exit 1. Running, skipped, missing or a host that does not answer is exit 3: no result yet. One line says which and links the pipeline. There is no override for an outage: while the host is down nothing can merge there, so a local pass would open nothing.

Every gate that wants a pass asks this: `playtest-verdict` (and so `land`, `code-host merge --record` and the hourly merge), `code-host ask`, `catch-up` when it lands (also with `--no-check` or `--check`), and `check-commit`.

## What does not run here

- `check-commit` only reads the pipeline. `catch-up --no-land` makes the merge and checks nothing. `open-request` opens the request, which starts the pipeline.
- `catch-up --check`, `static_checks` and a `focused` command are refused when they are the full check.
- The `check-guard` hook refuses a typed `check`, a part's `check` and each `local` command. It has no switch. Added options do not hide the check. A run of the same test tool counts as the check in any spelling (`python -m pytest`, `npx vitest`) and with any options. A test filter, an existing test file or a folder inside another one makes it a narrow run. More than three folders do not. Nor does any of it after `make`, `task`, a script file, a program the kit does not know, or a package script that is several commands. Where `go test ./...` is the full check, `go test` is refused with more than three packages, and with `...` at the top or one folder below it: `./tests/...` is refused, `./tests/login/...` is not. The hook does not read script files that run the check inside: name those under `local`. It reads typed text, so it stops the forms an agent would type, and not a command that somebody disguises on purpose, nor a large run split into several commands of three packages each. A disguised run gains nothing: no gate takes its result.

## Commits in between

A test commit, a fix or a slice gets the focused commands for the files it changed, and no pipeline of its own:

- `kit-bin/checks/check-changed HEAD --base <ref>` runs them and records the pass for those files. It names the changed files that no entry covers; the pipeline checks them later.
- `test-first --red` runs them on the test commit, and needs at least one. `test-first --base` and `slice-run` ask for the recorded pass.

Code keeps a narrow run narrow. A command must take `{files}` or `{dirs}`, so it gets only what changed. One that holds the full check is refused, also when `{dirs}` comes out as the folder of all tests. All of them together are stopped after 10 minutes. Their pass never counts as a pass of the full check.

`code-host ask` wants the pass for a request into a branch that `environments` names. One into another branch, such as a slice's into the branch of its item, needs none.

## A release

`/release` needs the pass of the development branch's tip. That commit is often new, made by the last merge. When the project also runs its pipeline on the development branch, that one counts. When it runs only for requests, the tip has no pipeline until the release request is open: `/release` then opens the request first and waits for its pipeline before it asks for the merge. A job whose rule names only requests is missing from the branch's own pipeline, and `"when": ["**"]` allows that on the tip, so the release request's pipeline is the complete one. Before the merge, `check-commit` must pass on the same commit again.

## The full check, once

The full check runs once: as the pipeline of the request into the development branch, on its final head. A new commit there needs a new pipeline. Wait for it with `kit-bin/host/cr-watch <request> --until green`.

## When a change edits the pipeline

A green run of an edited pipeline proves only what the edit left in. `kit-bin/checks/check-pipeline edits <commit>` lists the pipeline files a change touches, and `agent-kit.json` when a key that decides the check changes. Then `playtest-verdict` wants a line under `## Only you can check` that names each file, the question of `code-host ask` names them, the hourly merge leaves the request to the owner, and `catch-up` prints them when it lands the change.
