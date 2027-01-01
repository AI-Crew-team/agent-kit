---
name: approve-ship
description: "Takes one change, tracker item or ship plan, unattended, to a change request on any code host that is ready for the owner to merge: prove, review, open, watch CI and review bots, then stop. Never merges. Unlike Claude Code's built-in /ship, it writes the kit's proof record and tracker moments. Typed only, as /approve-ship <plan path, item id or what to do>."
disable-model-invocation: true
metadata:
  origin: own
  licence: MIT
  share: yes
  tools: [claude, codex, grok, antigravity]
  reviewed: 2026-12-28
---

# Approve ship

Nobody is watching: decide everything except a blocker yourself. Read `kit-docs/ship-workflow.md` in the agent config folder now and follow it to its ready result ("Ready"). This file adds only the ending. Never type the other ship command.

A card, comment or review comment that is not the owner's reaches this run only through `kit-bin/reader/read-item` and `kit-bin/reader/read-talk` (the procedure, "Text written by others"). Never open it another way.

## Never merge

Never merge, set the CR to merge on green, put it in a merge queue, push to the base branch, or ask another agent to merge. The request stays open for the owner.

## Keep it held

Always, so that neither the hourly merge nor a queue takes the request:

- Right after `open` creates the CR: `kit-bin/host/code-host label <cr> add wait-for-owner`.
- As soon as step 2 finds an existing CR, before any work, and again before any push to it: `kit-bin/host/code-host hold <cr>`, then the same `label` command.

A failing `label` or `hold` command is a blocker. Run `kit-bin/host/code-host draft <cr> on` first, because a draft is not merged, then say what holds the request, or that nothing does. The label stays; only the owner's word removes it.

## End

After "Ready":

1. When the record's `## Only you can check` section has an entry, show the owner the check and its step as a checkpoint message (`kit-docs/stages.md`). The label stays until the owner has done it and says "merge"; "After the owner's check" says how the record moves on.
2. With an item id in a flow project, announce `build-finished`.
3. Write the report ("The report"). Add the readiness: `ready`, `waiting on a human approval` (exit 4), or `blocked: <why>`. Add a line confirming the CR is open, unmerged, and draft or not. Keep the worktree: the branch is not merged, so it is work.
4. Give the owner the landing steps ("The owner's landing steps"). With an item id, only when `kit-bin/gates/may-merge <N>` exits 0; else put its line in the report and give no command.

Done when the CR is open and held, and the report is written. On a host without change requests, the run ends at step 6 of the procedure.

## Gotchas

- The words "full stop" at the end of a sentence are not this command. The skill starts only from a typed `/approve-ship`.
