---
name: auto-ship
description: "Takes one change or tracker item, unattended, from where the session stands to a merged change request on any code host: prove, review, open, watch CI and review bots, merge. Unlike Claude Code's built-in /ship, which never merges, it merges the change request once the gate passes. Typed only, as /auto-ship <item id or what to do>."
disable-model-invocation: true
metadata:
  origin: own
  licence: MIT
  share: yes
  reviewed: 2026-12-15
---

# Auto ship

Run the fast track to a merged change request (CR). Nobody is watching: decide everything except a blocker yourself.

Read `fast-track.md` in this skill's folder now. Its steps 1 to 8, its blockers and its report are the rules here. Every call to the code host goes through `kit-bin/host/code-host`.

## Permissions

`/auto-ship` is the owner's yes to these, for this change only:

- Commit, push and open the CR.
- Rebase this change's branch and push it with `--force-with-lease`. Never force any other branch.
- Run any proof the change needs without asking first: tests, the app, a dev server, a browser. The project's rules on how to test still hold.
- Merge the CR once the merge gate holds.

## Merge gate

All of these hold on the head commit:

- `kit-bin/host/cr-watch` exited 0 with `ready` on that commit, and the base check of step 7 found nothing to rebase.
- The proof lines from step 4 cover every change in the diff, including the review fixes, and the record's rows are current for this head.
- No human review still requests changes: `decision` in `kit-bin/host/code-host snapshot <cr>` is not `changes_requested`.
- The record's `## Only you can check` section is `none`. With an entry there, run `kit-bin/host/code-host label <cr> add wait-for-owner` first (no workflow record covers this request, so `auto-land` would merge it after the quiet hour without it), then stop before the merge and show the owner the check and its step; the request stays open. When the label command fails, stop at once and say it failed, so the owner knows nothing holds the request. The owner does the check and says "merge" (or reports the result); then follow "After the owner's check" in `fast-track.md`: move each entry from `## Only you can check` into the Proof table, set the section to `none`, remove wait-for-owner, and run this gate again. The merge gate accepts only `none`.
- The change is two-way (`kit-docs/blast-radius.md`, section 9). A one-way change is a blocker: ask before the merge, with the CR link and what a revert would not restore.
- With an item id, `kit-bin/gates/may-merge <N>` exits 0. Else do not merge: show its line and leave the request open and green. Where the hourly merge applies it takes the request later, else run the merge again after the other item landed (`kit-docs/stages.md`, "Order between items").

A bot's "needs human review" label does not hold the merge when every finding was fixed or answered.

## Merge

1. Pick the method from `merge_methods` in `kit-bin/host/code-host info`:
   - In a flow project with an item id, land the item as one squash commit (`change-requests.md`, "Landing"). Do not run the project's `land` command: it pushes nothing, so the host never shows the CR as merged. When `squash` is not in the list, that is a blocker. Two separate steps, never one command substitution:
     1. Compose the body into a file in the scratch area: `kit-bin/landing/landing-message <cr> --item <N> --body-only > <file>`. A non-zero exit is a blocker: show its lines and merge nothing.
     2. Merge: `kit-bin/host/code-host merge <cr> --method squash --message "$(cat <file>)" --record <playtest.md>`. An empty `--message` is refused, so a missing file or text merges nothing. The commit's subject is the CR's title, its body is the text, and the text ends with the `Refs:` trailer. `--record` is always required: it is the proof record of `fast-track.md` step 4, and `merge` refuses a record that does not pass `kit-bin/gates/playtest-verdict` on the CR's head.
   - In a flow project with no item id, use `merge` (a merge commit); when it is not in the list, that is a blocker. Leave out `--message`; keep `--record`.
   - Elsewhere, the method the project's `AGENTS.md` names. Otherwise the only one allowed, and `squash` when several are.
   - The driver never merges past the host's rules. It prints `merged <commit>`, or `queued` when the host put the CR in a merge queue or set it to merge on green: then run `kit-bin/host/cr-watch <cr> --until merged --since <resume> --timeout 540` with a Bash timeout of 600000. Exit 0 is merged. Exit 1 is a failed check, talk or "nothing will merge it": handle it as in step 7, then merge again. Exit 3: run it again.
2. Check it: `kit-bin/host/code-host snapshot <cr> | jq -r '.state + " " + .merge_commit'` prints `"merged"` and the merge commit.
3. With an item id in a flow project, announce `landed` and write `playtest.md` and the door (`fast-track.md`, "An item id").
4. Clean up: `git fetch origin`. When this change made a worktree, remove it with `kit-bin/landing/retire-worktree <path>`; the branch stays. Then run `kit-bin/landing/sweep --landed`, which removes the finished worktrees in the folders where sessions make them, unless the user's machine settings say `"remove_finished_worktrees": "none"`, and then it lists them (`kit-docs/stages.md`, "The stop block").
5. Write the report (`fast-track.md`, "The report"), with the merge commit. In a flow project, add one line: the change is on the dev branch and ships with the next `/release`.

Done when the snapshot's `state` is `"merged"` and the report is written. On a host without change requests, the run ends at step 6 of the fast track, with the merge commands for the owner, or with the line of `may-merge` when the merge waits.

## Gotchas

- "Merged" means the snapshot's `state` is `"merged"`. A `queued` CR is not merged yet.
- A failed merge (a rule, a race with another merge) goes back to step 7 of the fast track, not to a second merge attempt with another method.
