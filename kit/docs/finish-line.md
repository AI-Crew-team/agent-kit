# Finish line

Applies to every project that uses the kit. It is text only; scripts come after, if practice shows they are needed.

Why: follow-up issues were opened almost as fast as work was closed. Most were real bugs, and about a third of those were defects of a slice that had just landed. So the main fix is to catch them inside the change, and to keep everything else out of the queue until the owner asks for it.

## 1. A defect of this change is fixed in this change

A defect in behaviour this change added, or the same slip on a sibling surface (list and detail, web and desktop, the other tab or form that shares the code), is a blocker. It is fixed in the same change, never filed. Found after the merge but before the release: the same issue goes back through `/build`, which announces `sent-back`, and gets a fix slice. After the issue is closed: a new Bug that names the issue it came from (`Found in: #N`). The reviewer checks sibling surfaces by name.

## 2. Kinds

Classify every finding outside the change's Done when lines. Test in this order; the first match wins.

1. **Critical**: stored data lost or wrong, a guard or scope bypassed, a secret exposed, a crash. However unlikely. It preempts the queue: file it as ready to start and tell the owner at once.
2. **Bug**: a check that fails or flakes and can block a merge or release.
3. **Bug**: you can write steps the owner (or an agent following the project's workflow) takes with today's data and features, with no database edits, crafted input or clock tricks. The steps go in the issue. No steps, no Bug. A wrong figure on screen is a Bug, not Critical. A Bug goes to the backlog; the owner pulls it.
4. **Edge case**: needs a state the project does not have today.
5. **Improvement**: everything else (features, refactors, tooling polish, new checks).

The reviewer classifies. The orchestrator may raise a kind, never lower it.

## 3. Who files what

- Agents file only Critical and Bug, and the Workaround item below. Every other agent-found Edge case and Improvement goes to the project's noticed file. Only the owner promotes a line to an issue.
- **Workaround exception.** A workaround is code that makes a symptom go away without fixing the first wrong decision, such as a `setTimeout` that waits for something to be ready. An agent copies what the codebase already does, so one workaround becomes the pattern. When a reviewer finds a workaround, or an API used wrongly that other code may copy, the orchestrator files one item, although it is an Improvement. It is the only Improvement an agent files. The item has two checklist lines: a lint rule that blocks new cases, whose message names the fix, and a cleanup of the existing cases. The reviewer marks it `Workaround:` in its notes. It does not count toward the cap of three notes, and it blocks the current change only when this change adds the workaround.
- A filing follows the project's write mode (`project-adapter.md`, `tracker.writes`). In `auto` the agent files with `tracker.file_bug`. In `ask` it shows the item first and files it on the owner's yes. In `never` it files nothing: it gives the owner the title and description as a `Tracker:` line, and a Critical still goes to the owner at once.
- An audit or a release review makes **one** issue with a checklist, never one issue per finding.
- The noticed file is one per project, in its gitignored private folder. One line per finding, appended with a single shell append (`>>`, safe across parallel worktrees): `YYYY-MM-DD | Edge case or Improvement | found in #N | what, where`. Nothing is dropped automatically: at the weekly prune the owner sees every line and says drop or promote.

## 4. Stops

- **Merge limit:** a daily number of merges the owner sets in the project's workflow (for example 6 for a project whose merges wait on the owner, 20 for a fast solo app). At the limit the agent stops and says so.
- **One parent in progress at a time.**
- **After a release** the agent reports what shipped and names no next item.
- At the end of any change the agent reports the findings by kind in one line and stops. It does not propose follow-ups.

## 5. Measure

Every agent-filed issue carries `Found in: #N`. Each week count agent-filed issues per landed slice, and review this rule with those numbers.

## What a project adds

- Where its noticed file lives, and how Critical is filed (a status or label).
- Its merge limit, and how to count today's merges.
- Its sibling surfaces, if the generic list above misses some.
