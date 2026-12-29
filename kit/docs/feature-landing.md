# Landing in a project with shared feature docs

`kit-bin/landing/auto-land` and `kit-bin/host/code-host merge` both ask `kit-bin/stages/feature-docs landing ID` before a merge into the development branch. The hourly merge, `--now` and a merge by hand get the same answer. The request's description decides which check runs.

| Description has | What must hold |
|---|---|
| `Feature: ID` and `Spec: docs/features/...` | a docs request: the approval covers its head, and it changes only this item's two files and lasting documentation |
| `Cleanup: ID REQUEST COMMIT` | a missed cleanup: it removes the two files as published and nothing else, after the item or all its slices landed |
| neither, and the item is published | the implementation, below |

An implementation lands when:

- this machine has the verified publication, and the local scope still matches it;
- the current development branch is part of the request's head;
- the item's shared files are gone from that head, and no other item's files changed;
- the description has the `Publication:`, `Slice outcomes:` and `Late checks:` lines, and the outcomes name every slice.

The playtest verdict is checked as well, as for every item. A new head or a new base starts the checks again. A request without an item, or for an item that was never published and is not in the delivery flow, passes this check, unless it changes a shared spec or plan. A branch of a local child item such as `feat/12.1-x` is refused in shared mode: file the item first.

## Older kits

An older kit does not know the `feature_docs` key. `kit/project-checks/feature-landing.sh` finds what it let through, from Git history alone: a published folder with one file missing, a path of one machine, and a landing of a published item without its `Publication:` line. `kit-bin/checks/project-checks` runs it. To hold everyone to it, copy the script into the project and run it in CI with the full history: `bash scripts/feature-landing.sh .` Exit 2 means shared mode is off.
