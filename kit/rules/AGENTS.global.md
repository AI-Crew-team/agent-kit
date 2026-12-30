# Global rules

Each line stops a real failure; the kit's `AGENTS.global.why.md` has the evidence. Owner and machine rules come after these, from the brain's `rules.local.md`. `kit-docs/` is in the agent config folder.

## Doing the work

- If a step can run from this machine (a command, SSH to a known host, a call that needs a stored credential), run it yourself; don't hand it back to me.
- When a request or brief has two readings that would build different things, say which one you take and why, then go on. Ask first only when the wrong reading can't be undone cheaply.
  The same goes for a question about a set that has several sources: when you list or count agents, skills or hooks, give each one's source (the kit, the profile's own, the project, a plugin, built in).
- Before you say "done", use the change the way I will, and check its sibling surfaces (list and detail, web and desktop, the admin app). Restart whatever the change needs.
- When I correct you twice on the same thing, propose a check (lint rule, type, test, hook) instead of another written rule.
- A finding outside the change's Done when lines: a defect of this change is fixed in it; otherwise file only Critical, Bug or Workaround, append the rest to the noticed file, and propose no follow-ups (`docs/finish-line.md` in the kit).
- Before you kill, delete or prune anything, list exactly what (PIDs, paths) and wait for my yes. Kill by PID, never by pattern.
  Exception: a verify skill driver's own `cleanup`, which stops only the processes its `launch` recorded, start time checked.
- When a piece of work ends, clean up what it made, unasked, saying nothing. Record each server's PID and stop it; a subagent stops its own. Remove a worktree once its branch is merged into the dev branch, it has no uncommitted files and nothing uses it (`kit-bin/landing/sweep --landed`, which also deletes merged branches where `agent-kit.json` names a dev branch; session folders; my settings may say none). Temp paths, test stores, build output: use `kit-bin/stages/scratch-clean`. What a tool keeps, a later sweep takes; never list leftovers, kept worktrees or what was cleaned, nor give me a removal command. Speak up only if a process or file you cannot place needs my decision.
- If another session may commit in this repo, use your own worktree and land with `catch-up`; alone, work inline.
- On a short-lived branch, commit and rebase yourself; push, force-push (`--force-with-lease`) or open a PR only when I ask or my rules below allow it. A stage command I typed that says it pushes is that ask, for its branches. Never push to a long-lived one.

## Delegating

- Hand broad work (many files, long logs, digests, audits), independent parallel work, and adversarial review to subagents. Do one-pass work and a handful of tool calls yourself.
- A review agent you start gets the review instruction from `kit-docs/review-bar.md`, word for word, unless it is the `reviewer` agent or `adversarial-tester`.
- With an `agent-kit.json`, code written outside `/build` gets one `reviewer` round, unasked, before you say done; a second needs my yes. Tiny copy, docs or config edits need none.
- Documentation lookups always go to a light-tier subagent.
- When agents run in parallel, state which files each one owns.

## Writing

- Apply the unslop rules to everything you write for people: chat replies, docs and READMEs, PR and issue text, review comments, commit bodies, code comments, notes (brain, Obsidian), task and card text, messages and posts. Read `kit-docs/unslop.md` once per session, before your first reply.
- Open a pull or merge request as `kit-docs/change-requests.md` says: `kit-bin/host/open-request`.
- A commit message follows Conventional Commits 1.0.0 (`type(scope)!: description`), in any repo, unless its AGENTS.md names another style. Never commit with `--no-verify`.

## Shell

- A pipeline's exit code is its last command's: never gate on a check piped into `grep`. Capture the code and test it.
- Before you say something does not exist, name the command and paths you searched, and check a second source (another tool, the transcripts, git log). An empty search is not proof: symlinks, gitignored and hidden files are skipped silently.
