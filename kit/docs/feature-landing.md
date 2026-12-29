# Landing in a project with shared feature docs

`kit-bin/landing/auto-land` and `kit-bin/host/code-host merge` both ask `kit-bin/stages/feature-docs landing ID` before a merge into the development branch. The hourly merge, `--now` and a merge by hand get the same answer. The request's description decides which check runs. `open-request` and the hourly merge recognise a docs request the same way, and both treat it as a part of its item, which stays open.

| Description has | What must hold |
|---|---|
| `Feature: ID` and `Spec: docs/features/...` | a docs request: the approval covers its head, and it changes only this item's two files and lasting documentation |
| `Cleanup: ID REQUEST COMMIT` | a missed cleanup: it removes the two files as published and nothing else, after the item or all its slices landed |
| neither, and the item is published | the implementation, below |

An implementation lands when:

- this machine has the verified publication, and the local files still match it;
- the request comes from the integration branch the plan names, because the release looks for that branch;
- `feature-docs cleanup` passed on this machine for this publication;
- the current development branch is part of the request's head;
- the item's shared files are gone from that head, and no other item's files changed;
- the commit it makes has the `Publication:`, `Slice outcomes:` and `Late checks:` lines, and the outcomes name every slice. The hourly merge composes that text from `## Why` and `## What changes`. A merge by hand uses its `--message`. Only an implementation needs these lines: a docs request is read from the request itself, so the `--message` of its merge by hand is not checked for them.

The playtest verdict is checked as well, as for every item. A new head or a new base starts the checks again. A request without an item, or for an item that was never published and is not in the delivery flow, passes this check, unless it changes a file in an item's folder under `docs/features/`. The same holds for an item that finishes in private mode. When Git cannot compare the request with development, it is refused. In shared mode a branch of a local child item such as `feat/12.1-x` is refused into the development branch: file the item first. Into the integration branch of its item it merges as a slice.

## Older kits

An older kit does not know the `feature_docs` key. `kit/project-checks/feature-landing.sh` finds what it let through, from Git history alone: a published folder with one file missing, a path of one machine, and a landing of a published item without its `Publication:` line. `kit-bin/checks/project-checks` runs it. To hold everyone to it, copy the script into the project and run it in CI with the full history: `bash scripts/feature-landing.sh .` Exit 2 means shared mode is off.
