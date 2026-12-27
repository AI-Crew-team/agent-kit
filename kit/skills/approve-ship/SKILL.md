---
name: approve-ship
description: "Takes one change or tracker item, unattended, to a change request on any code host that is ready for the owner to merge: prove, review, open, watch CI and review bots, then stop. Never merges. Unlike Claude Code's built-in /ship, it writes the kit's proof record and tracker moments. Typed only, as /approve-ship <item id or what to do>."
disable-model-invocation: true
metadata:
  origin: own
  licence: MIT
  share: yes
  reviewed: 2026-12-15
---

# Approve ship

Run the fast track to a change request (CR) the owner can merge, and stop there. Nobody is watching: decide everything except a blocker yourself.

Read `fast-track.md` in the `auto-ship` skill's folder now (`${CLAUDE_SKILL_DIR}/../auto-ship/fast-track.md`). Its steps 1 to 8, its blockers and its report are the rules here. Every call to the code host goes through `kit-bin/host/code-host`.

## Permissions

`/approve-ship` is the owner's yes to these, for this change only:

- Commit, push and open the CR.
- Rebase this change's branch and push it with `--force-with-lease`. Never force any other branch.
- Run any proof the change needs without asking first: tests, the app, a dev server, a browser. The project's rules on how to test still hold.

Never merge. Never set the CR to merge on green, put it in a merge queue, push to the base branch, or ask another agent to merge. Before the first push to an existing CR, and before every push after it, run `kit-bin/host/code-host hold <cr>`: it turns off a merge someone else set up.

## Stop at the gate

When `kit-bin/host/cr-watch` exits 0 with `ready`, or 4 (only a human approval is missing), and the base check of step 7 found nothing to rebase, read the live CR:

```bash
kit-bin/host/code-host snapshot <cr> | jq '{state, draft, queued, merge, decision, head}'
```

Done when `state` is `open`, `draft` and `queued` are `false`, `merge` is `clean` or `unstable`, or `blocked` with `decision` `review_required`, and `decision` is not `changes_requested`. Then:

0. When the record's `## Only you can check` section has an entry, run `kit-bin/host/code-host label <cr> add wait-for-owner` and show the owner the check and its step as a checkpoint message (`kit-docs/stages.md`): the request must not merge by itself until the owner has done it and says "merge". The label stays until then; `fast-track.md` ("After the owner's check") says how the record moves on.
1. With an item id in a flow project, announce `build-finished` and write `playtest.md` and the door (`fast-track.md`, "An item id").
2. Write the report (`fast-track.md`, "The report"). Add the readiness: `ready`, `waiting on a human approval` (exit 4), or `blocked: <why>`. Add a line confirming the CR is open, unmerged, and draft or not. Keep the worktree: the branch is not merged, so it is work.
3. In a flow project with an item id, first run `kit-bin/gates/may-merge <N>`: non-zero, give no landing command and put its line in the report (`kit-docs/stages.md`, "Order between items"). Else give the owner the landing to run, because `/release` and `kit-bin/landing/sweep` find a change by the `Refs:` trailer of its squash commit (`change-requests.md`, "Landing"). Never the project's `land` command: it pushes nothing, so the host never shows the CR as merged. Two steps, run one after the other, never as one command substitution:
   1. `kit-bin/landing/landing-message <cr> --item <N> --body-only > <file>`, a file in the scratch area. A non-zero exit means nothing is merged: the owner reads its lines and fixes the CR's title or description first.
   2. `kit-bin/host/code-host merge <cr> --method squash --message "$(cat <file>)" --record <playtest.md>` (an empty `--message` is refused; `--record` is the proof record, written as `fast-track.md` says and current for the head). When `squash` is not in the host's `merge_methods`, say so: the owner lands it another way.
   Then `kit-bin/stages/tracker-moment landed <N>`, which adds the filed slices itself. With no item id, give `kit-bin/host/code-host merge <cr> --method merge --record <playtest.md>` and say `/release` will not list the change.

On a host without change requests, the gate is the end of step 6 of the fast track. With an item id, first run `kit-bin/gates/may-merge <N>`: non-zero, give no merge steps and show its line. Else the commands it printed are the owner's merge. With an item id they are the steps `kit-bin/host/code-host open` printed, in that order (`fast-track.md` step 6). The driver holds the list alone, so the skills cannot drift from it.

## The owner pushes back

When the CR is open and the owner disagrees, asks for a change or questions the diff, mark it a draft before you read or edit anything:

1. `kit-bin/host/code-host snapshot <cr> | jq -r .state`. `"merged"` or `"closed"`: stop and report that.
2. `kit-bin/host/code-host draft <cr> on`.
3. `kit-bin/host/code-host hold <cr>`, as in "Permissions".

It stays a draft while you work on it, and when you hand it back unresolved. Once the change is settled and pushed, run `kit-bin/host/code-host draft <cr> off`. Then go back to step 7 of the fast track, so CI and the bots run on the new head before you stop at the gate again.

## Gotchas

- The words "full stop" at the end of a sentence are not this command. The skill starts only from a typed `/approve-ship`.
- `cr-watch` exits 1 with `draft` while the CR is a draft. That line is expected, not a blocker.
