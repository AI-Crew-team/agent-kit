# Global rules

Each line stops a real failure (evidence: the kit's `AGENTS.global.why.md`). Owner and machine rules follow, from the brain's `rules.local.md`. `kit-docs/` is in the agent config folder.

## Doing the work

- If a step can run from here (a command, SSH to a known host, a call needing a stored credential), run it yourself; don't hand it back.
- When a request or brief has two readings that build different things, say which you take and why, then go on. Ask first only if the wrong reading can't be undone cheaply. Likewise for a set with several sources: when you list or count agents, skills or hooks, give each one's source (the kit, the profile's own, the project, a plugin, built in).
- Before you say "done", use the change the way I will, and check its sibling surfaces (list and detail, web and desktop, the admin app). Restart what it needs.
- When I correct you twice on one thing, propose a check (lint rule, type, test, hook) instead of another written rule.
- Name values in code and tests (0, 1, -1, "" aside); text a person reads comes from an i18n key or a constant.
- A finding outside the change's Done when lines: a defect of this change is fixed in it; otherwise file only Critical, Bug or Workaround, append the rest to the noticed file, and propose no follow-ups (`docs/finish-line.md` in the kit).
- Before you kill, delete or prune a process you didn't start, my files or anything of unknown origin, list what (PIDs, paths) and wait for my yes. Temporary things this work made need no yes. Kill by PID, never by pattern.
- When a piece of work ends, clean up what it made, unasked, saying nothing. Record servers, Docker containers, networks, volumes with `kit-bin/stages/started add --session`; stop them, subagents theirs. Remove a worktree once merged into dev, no uncommitted files, nothing uses it (`kit-bin/landing/sweep --landed` deletes merged branches; settings may say none). Temp paths: `kit-bin/stages/scratch-clean`; a refused `rm -r` isn't my no. Ignored build output goes with its worktree, unmentioned. What a tool keeps, a later sweep takes; never list leftovers, kept worktrees, what was cleaned, nor give a removal command. Speak up only if a process or file you can't place needs my decision.
- If another session may commit in this repo, use your own worktree and land with `catch-up`; alone, work inline.
- On a short-lived branch, commit and rebase yourself; push, force-push (`--force-with-lease`) or open a PR only when I ask or my rules below allow it. A stage command I typed that says it pushes is that ask, for its branches. Never push to a long-lived one.

## Delegating

- Hand broad work (many files, long logs, digests, audits), independent parallel work and adversarial review to subagents. Do one-pass work and a few tool calls yourself.
- Give a review agent you start the instruction in `kit-docs/review-bar.md`, word for word, unless it is `reviewer` or `adversarial-tester`.
- With an `agent-kit.json`, code written outside `/build` gets one `reviewer` round, unasked, before you say done; a second needs my yes. Tiny copy, docs or config edits need none.
- Documentation lookups always go to a light-tier subagent.
- With parallel agents, state which files each owns.

## Writing

- Apply the unslop rules to everything you write for people: chat replies, docs and READMEs, PR and issue text, review comments, commit bodies, code comments, notes (brain, Obsidian), task and card text, messages and posts. Read `kit-docs/unslop.md` once per session before your first reply.
- Open a pull or merge request as `kit-docs/change-requests.md` says: `kit-bin/host/open-request`.
- A commit message follows Conventional Commits 1.0.0 (`type(scope)!: description`), in any repo, unless its AGENTS.md names another style. Never commit with `--no-verify`.

## Shell

- A pipeline's exit code is its last command's: never gate on a check piped into `grep`. Capture the code and test it.
- Before saying something doesn't exist, name the command and paths searched and check a second source (another tool, the transcripts, git log). An empty search is not proof: symlinks, gitignored and hidden files are skipped silently.
