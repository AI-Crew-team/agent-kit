---
name: brain-lint
description: Checks the user's brain for dead links, an index out of step with the files, missing sources and dates, and notes that contradict each other. Repairs the index and reports what needs judgement. Typed by the user as /brain-lint, and followed at the end of a triage.
disable-model-invocation: true
metadata:
  origin: own
  licence: MIT
  share: yes
  tools: [claude, codex, antigravity, grok]
---

# Check the brain

The brain is the user's private folder of Markdown notes at `$BRAIN_DIR`. Agents believe what it says, so a wrong note does more harm than a missing one. The script checks form. You check meaning, and the user settles it.

Sessions only add inbox files. Triage and this skill edit the shared files, so do not run this while a triage is open elsewhere.

If your rules give a command that sets `BRAIN_DIR`, put it before each command here. If the variable is still empty, stop and say that no brain is attached.

## 1. Look first

```sh
"${CLAUDE_SKILL_DIR}/scripts/lint.py"
```

Your tool may not fill in `${CLAUDE_SKILL_DIR}`. If it is empty, use the folder that holds this file.

Read each `index: dead link` before you repair anything. Search for the file under another name. If it was renamed, correct the path in the index line by hand, which keeps its summary. The repair deletes lines whose links are all dead.

## 2. Repair until no problems are left

Run the script again with `--fix`, handle what it lists, and repeat. Exit code 0 means no problems. Warnings may remain.

| The script says | What to do |
|---|---|
| `index: added <file>` or `index: placeholder summary` | Read the file and replace everything after the link's colon, `TODO` included, with one line on what it holds. |
| `index: removed a dead line` | Compare it with the added lines. If the file only moved, put the old summary back. |
| `index: dead link` | The line also has a working link. Correct or remove the dead one by hand. |
| `dead link: <file>:<line>` | Point it to the target's new place. If the target is gone, delete the link and keep the sentence if it still holds. |
| `no source cited` | Link the original in `sources/` or give the web address. Use `source: own` in the front matter only for the user's own rule. If you cannot tell where it came from, ask. |
| `no date` | Copy the date from the decision's file name into `date:`. |
| `superseded decision kept` | Check that the newer decision tells what changed, when and why. Then ask before you delete the old one. |
| `inbox:`, `over 40 lines`, `over 150 lines`, `entry without a` | Report it. Suggest `/brain-triage` for the inbox. Only the user removes taste entries or supplies a missing reason. |

Never invent a source or a date to silence the script. A problem that waits for the user's answer goes in the report.

## 3. Read for meaning

Files that pass step 2 can still contradict each other. Read `taste.md`, every guideline, and the notes and decisions changed since the last triage. If you cannot tell when that was, take the last 30 days:

```sh
git -C "$BRAIN_DIR" log --since="30 days ago" --name-only --format= -- notes decisions projects | sort -u
```

Without git history, go by the files' modification times. Look for:

- two files that cannot both be followed, such as "squash every branch" in a guideline and "keep each commit" in a decision;
- a fact the world has moved past: a project file names a host, path or command that no longer exists. Check it where the project is on this machine.

For each find, name both files, quote both statements with their dates, and say which looks current and why. For a stale fact, name the file, the statement and what you saw instead.

Do not change what a rule means. Do not settle a disagreement by deleting a note. The user picks.

## 4. Finish

If the brain is a git repository and the user has agreed to commits in it, commit the files you changed. On a short-lived branch, push too. On a long-lived branch such as `main`, wait until the user asks for the commit. In every other case skip git and say that the changes are saved but not versioned. During a triage, leave this to the triage.

Report the repairs in one line, then the open questions, each with your proposal.

Done when the script exits 0 or every problem left is a question to the user, no placeholder remains, and the user has the list from step 3 or knows it is empty.

## Gotchas

- `brain lint: clean` speaks for links, index, sources, dates and sizes. It does not say the notes are true.
- The script reads only the `.md` files directly inside a content folder. It never sees `notes/old/idea.md`.
- Any web address or `sources/` path in a note counts as its source, even one that has nothing to do with the claim.
- The inbox count includes declined items. A count made up only of those needs no action.
