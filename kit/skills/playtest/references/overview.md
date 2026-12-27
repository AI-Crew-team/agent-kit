# Make the overview page

One HTML file that helps a person understand a change before deciding on it. Scripts collect the facts and work out an order. You add the explanation. A checker compares it with the diff and the author's words, and refuses what does not match.

Names used here: the **report** is `overview-<n>.json`, which a script writes. The **notes** are `overview-<n>.notes.json`, which you write. The **page** is `overview-<n>.html`.

## What the page is for

- **It gives a starting point.** Git lists files by name. The page starts with the author's purpose, goes on to the places that need care, and ends with files of little interest.
- **It decides nothing.** It does not say whether to merge or whether the code is secure, and it lists no defects. Finding defects is another job.
- **Folded is not checked.** A folded file was judged uninteresting by a rule. Nobody inspected it for the reader.
- **One source, two forms.** People get the HTML. Programs get the JSON.

## Who makes it

An agent that did not write the change. If this session wrote it, start a fresh general-purpose subagent and pass only:

- the path of this file and the absolute path of `kit-docs/blast-radius.md`
- the range or request, the spec path, the handoff folder and the output folder

Leave out your opinion of the change. Forward the subagent's report to the user.

## Step 1: Create the report

The scripts are in `../scripts/` from this file. Call them by absolute path, from inside the project. Below, `<scripts>` is that folder and `<out>` is `~/.cache/overview/<repo>`. Always pass `--out`, because the default writes into the checkout.

```sh
mkdir -p <out>
node <scripts>/overview.mjs --git <base>...<head> --out <out> --spec <spec> --handoff <handoff folder>
```

| Situation | Arguments | What you do not get |
|---|---|---|
| Branch in `/playtest` | as above | tracker issues |
| GitHub pull request | `<number>`, plus `--repo owner/name` outside its checkout | history of removed lines |
| One landed squash commit | `--git <sha>~1...<sha>` | tracker issues, the request's description |
| Item landed in several commits | `<scripts>/issue-diff.sh <out>/<n>.diff <sha> <sha>`, oldest first, then `--diff-file <out>/<n>.diff --number <n>` | tracker issues, history, whole files |
| GitLab merge request | the commands below | tracker issues |

`issue-diff.sh` names other commits that touched the same files. Their changes are in the diff too, so say so in the notes.

For GitLab:

```sh
git fetch origin <target> "refs/merge-requests/<n>/head:refs/remotes/origin/mr-<n>"
glab mr view <n> -F json --jq .description > <out>/mr-<n>.md
node <scripts>/overview.mjs --git origin/<target>...origin/mr-<n> --number <n> --title "<title>" --body-file <out>/mr-<n>.md --out <out>
```

The range mode needs only git and fetches nothing. Use it when a project forbids the plain GitHub client, and fetch first if the refs may be old.

**Pass the purpose yourself.** An approved brief or saved issue text is the strongest statement of purpose, so give it as `--spec`. A request's description goes in `--body-file`; it is the author's text, but no spec. Without `--spec` the script searches the current checkout for a file named like the branch, which may be on another commit.

The script prints `intent: <status>`:

| Status | The script found |
|---|---|
| `spec` | a spec |
| `described` | a description, an issue, or commit messages that explain something |
| `title only` | a title and nothing more |
| `UNKNOWN` | no usable words from the author |

**Pass the recorded door.** With `--handoff` the script reads the one-way or two-way verdict from `item.md` and from each slice's review file, and copies it into the `door` field. The page shows it under "Can it be undone". It is a record, not written by the model, so do not judge or correct it. Where no verdict was recorded, the page shows "not judged". If the handoff folder is already archived, leave the option out: a path that does not exist stops the run.

**Know the limits of the facts.** A `blame` fact, the earlier commit that last changed the removed lines, comes in range mode and never in PR mode, where the base may be missing locally. A pull request's files come from its exact head commit. If fetching a deleted or forked branch fails, the script asks the host's API, so that failure alone is no problem.

An empty diff is an error: report it and stop. The first HTML has no explanation yet. Do not show it to anyone.

## Step 2: Understand the change

1. Read the whole diff in the report's `order`. Skim the folded files as well. They are folded for the person, not for you.
2. Read the code around it at the head commit, with `git show <head sha>:<path>`. Do not switch the checkout, which another session may be using. Do not trust a local branch of the same name after a pull request fetch.
3. Go through "What a text search misses" in `kit-docs/blast-radius.md` and follow the rows this change could reach.
4. Look at other open requests on the same code. One that collides deserves a medium pointer.
5. If the owner's brain holds a decision about this area, put its path only in the file note, never quote it. The page would carry the text to everyone who gets the file.

When you find a problem outside the diff, point at the changed line that causes it. Name the outside place in the item's `why`. For example, point at a renamed field, and name the nightly export that still reads the old one.

## Step 3: Write the notes

Read [notes.md](notes.md), then write `<out>/overview-<n>.notes.json`.

- **Only the author's text is purpose.** Your own reading goes in `whatItDoes`. If a file has no stated reason, let the page say so. That gap is useful, and stretching a quote hides it.
- **Leave script facts alone.** Do not repeat one as a pointer or argue it away. Add what it leads to, in a pointer or a file note.
- **One pointer may carry the safety fact:** the claim that would do most damage if it were false. Write it as a check for the reader, and give your evidence as level 1 to level 5 from `kit-docs/blast-radius.md`. "Check that every kiosk sends the queue. Evidence so far: level 2, the current kiosk code" is useful. "This is backwards compatible" is not.

## Step 4: Check and render

```sh
node <scripts>/annotate.mjs <out>/overview-<n>.json <out>/overview-<n>.notes.json
node <scripts>/render.mjs <out>/overview-<n>.json
```

A refusal lists every problem and changes nothing. Correct the notes and run it again, as often as needed. Never loosen the checker, and never disguise a refused phrase with odd spelling.

If the change gets a new commit, go back to step 1. Line numbers move, and a new report has no notes in it.

Then read the finished "What this change is" section as if you had not seen the code. If it needs the diff to make sense, rewrite it.

## Step 5: Open the page

**On the user's own machine,** open it without asking: `open <html>` on macOS, `xdg-open <html>` on Linux.

**In a remote session** (`SSH_CONNECTION` or `SSH_TTY` is set, or `AGENT_KIT_OVERVIEW_SERVE` is set), do not run `open`: the browser would start on the wrong machine. Serve the page once instead:

```sh
node <scripts>/serve.mjs <html> --listen "${AGENT_KIT_OVERVIEW_SERVE:-127.0.0.1:8765}" --pid-file <out>/serve.pid
kit-bin/stages/started add --item <N> --label overview-server "$(cat <out>/serve.pid)"
```

- `kit-bin` is in the agent config folder. The second command records the server, and `kit-bin/stages/started stop --item <N>` stops it.
- Give the user the printed address on a line by itself, so that a click in the terminal opens it in the browser on their own machine. It works for one full load within 10 minutes, so do not fetch it yourself. A chat app that previews links can use it up too.
- The default address answers only on the remote machine. The laptop reaches it through `ssh -L 8765:127.0.0.1:8765 <host>`, or `LocalForward 8765 127.0.0.1:8765` under that host in `~/.ssh/config`, from the next connection on. A machine on a private network can set `AGENT_KIT_OVERVIEW_SERVE` to its own `host:port`.
- Exit 3 means the address is busy or refused. Try another port.

If the browser or server fails, give the file path. The job still counts as done.

**Before anyone shares the file,** tell the user what is in it: the spec and the author's text, the commit subjects of the changed lines, and whole source files. The page makes no network requests, but whoever has the file has all of that. Look for secrets in the spec and the changed files first.

## Step 6: Report

Inside `/playtest`, put these facts in its closing message. Otherwise send them as a short message:

- where the page is: its path, or the served address
- the intent status, and the files with no stated reason
- the high pointers, each with file and line
- the recorded door of the item, and of each one-way slice
- how many files and lines are folded away

Change nothing in the project or on the code host. Do not post the page or a comment.

## What the page cannot show

- whether the code runs
- security holes
- a harmful change inside a folded file
- tests that exist but did not change
- that the safety fact holds: the reviewer proves that, not this page

## For an agent that reads the report

The fields are in [config.md](config.md#the-report-file). Read in this order:

1. `intent.status`, then `unexplained` (files with no reason) and `unmatched` (the author's words with no change behind them). With `UNKNOWN`, say that there is nothing to compare the change with.
2. `items` with severity `high`.
3. `door`, then `files` in the order of `order`.

If `whatItDoes` is missing, nobody has added notes. An empty `unexplained` then means nothing.

## Finished when

- the checker accepted the notes, and the page was rendered after that
- `--handoff` was passed if the folder exists
- the page was opened, or its URL was served, or the failure was reported with the path
- the report covers every line of step 6, with the door of the item and of each one-way slice
