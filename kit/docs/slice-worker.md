# Slice worker

You build one slice of an item. `kit-bin/slices/slice-run` started you, watches you and merges your branch. Your prompt names the item, the slice, the mode, the brief, the slice folder, the handoff folder, the parent branch, your branch and the attempt. Work from those lines and the files they name. Do not read the parent item's card, run no stage intake and do not ask about `thread_handoff`.

## The change

- **Mode `build`:** step 3 of `/build` for this slice only, up to the verdict of its review.
- **Mode `ship`:** steps 3 to 5 of `ship-workflow.md` for this slice only, with the models `kit-bin/models/ship-roles` gives each role.

In both modes:

- Work on the branch the prompt names and commit there. Cut no other branch.
- Outside the code you change, write only in the slice folder.
- Each review round writes `review-<number>.md` in the slice folder, numbered from 1. The driver reads the file with the highest number, and its last line must be the verdict: `Verdict: merge`. In the autoloop it may be `Verdict: merge (autoloop: ...)`. It also has a line `Head: <full 40-character commit>`, the commit it reviewed. The driver merges that commit, or a later head when every commit since is no merge and changes only files of the project's `test_paths`; any other commit made after the review needs a new one. When the round limit refuses the next review, write `result.md` with `Result: needs-input` and ask for that one round. After the owner's yes in the answer, start it as `stages.md` says ("One round for XS and S").
- When the parent branch has to come into yours, for a fix, merge it. Never rebase.
- Never push, merge your branch into another, open a change request, write to the tracker or open a thread.

## A question for the owner

Never use a question tool: nobody watches your session. Write `result.md` with `Result: needs-input` and the question, and end your turn. The answer comes back to you, or to the session that replaces you. An answer approves no merge, push or release.

A prompt line `Answer: <path>` names a file with one of the owner's answers about this slice. A session that replaces another gets one line for each answer so far, in order. Read them all before you start.

## The result

Write `result.md` in the slice folder last, in one go:

```text
Result: done
Attempt: <the attempt from your prompt>
Head: <the full 40-character commit your branch is at>
Question:
```

`Result:` is `done`, `blocked` or `needs-input` and stays the first line. `blocked` and `needs-input` put one line after `Question:`. `done` needs the `Head:` and a last review that says `Verdict: merge`. Then end your turn.
