# Project checks

One script per manual step a release asks of a project, such as an edit to its `.mcp.json`. `kit/bin/checks/project-checks DIR` runs every script here against the project in DIR. Use `--only NAME` to run a single check. The runner exits 2 if that check does not apply. The SessionStart hook `update-check` runs them for the session's folder, and `doctor --project DIR` runs them too.

A check is `NAME.sh`, run as `bash NAME.sh PROJECT_DIR`. It reads and never writes. Its exit code says:

- 0: the step is done.
- 1: the step is missing. Line 1 of stdout says what is wrong, in one sentence. The lines after it give the exact edit.
- 2: the step does not apply to this project. Base this on a file that the step changes: a project without that file is skipped.

Any other exit code counts as a broken check, and the runner reports it as one.

Line 2 of the script is `# changelog: <the CHANGELOG.md line's first words>`, so a reader can find the release that asked for the step.

The CHANGELOG.md line that asks for the step starts a sentence with `By hand:` and names the check as `project-checks/NAME.sh`. `bin/sync-starter --apply` refuses a `By hand:` line that names no check file that exists.

## Local checks

The runner also runs every `NAME.sh` in a local folder: `$AGENT_KIT_LOCAL_PROJECT_CHECKS`, default `~/.config/agent-kit/project-checks`. Use it for a check that is one person's or one machine's, not the kit's. A local check follows the same contract as above, except that it needs no `# changelog:` line. A missing folder changes nothing. A local check with the same name as a kit check is ignored, so the kit's wins. `--only NAME` finds local checks too.
