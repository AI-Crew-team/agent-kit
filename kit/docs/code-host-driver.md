# The code-host driver

`/auto-ship`, `/approve-ship` and `kit-bin/host/cr-watch` talk to a code host only through `kit-bin/host/code-host COMMAND`. It picks a driver and runs COMMAND with it. They never call a host's own command-line tool themselves, so the fast track works the same on any host that has a driver.

## Which driver

1. **The project's adapter.** `code_host.driver` in `agent-kit.json` (found as `project-adapter.md` says). A built-in name runs the kit's driver: `github`, `gitlab`, or `git` (a host without change requests). Any other value is the project's own driver: a shell command run with `sh -c` from the repository root, the command and its arguments appended as separate words (`"driver": "bash scripts/code-host-driver.sh"`).
2. **No adapter, or no key.** The host of the `origin` remote: a host whose name holds `github` or `gitlab` gets that built-in, any other host `git`.

`kit-bin/host/code-host driver` prints the choice and why. A self-hosted instance whose name holds neither word, or another host, sets `code_host.driver`. `templates/project/code-hosts/driver-template.sh` is the stub to fill in.

## Words

A change request (CR) is the host's request to merge one branch into another, given to every command as its link or its number in the `origin` repository. An item is the host's own issue, for a repository with no `agent-kit.json`. A check is one CI job or status on the CR's head. A thread is a discussion on the CR that can be resolved.

## Commands

Text goes in and out as UTF-8. JSON goes to stdout as one object. Times are UTC, `YYYY-MM-DDTHH:MM:SSZ`. Only `open` and `reply` read stdin.

| Command | Does | Prints |
|---|---|---|
| `info` | reads the repository | JSON: `driver` (its name), `change_requests` (`true`, or `false` for a host without them), `viewer` (the signed-in account, or `null`), `default_branch`, `merge_methods` (the ones the repository allows, of `merge`, `squash`, `rebase`), `closes` (the line that closes an item when the CR merges, `<N>` for its id, or `null`) |
| `item N` | reads item N | JSON: `title`, `body`, `url`, `state` (`open` or `closed`), `author` (its login, or `""`), `written_by` (below) |
| `find BRANCH` | looks for an open CR from BRANCH | its link, or nothing |
| `list BASE` | looks for the open CRs into BASE | their links, one per line, oldest first, drafts included; nothing when there is none |
| `open BASE` | stdin: the title on the first line, then the description. Pushes the current branch to `origin`, never forced, then opens a CR from it into BASE, not a draft. With one open already, the push updates it, and text on stdin replaces its title and description. With none open and no title or description: exit 2, nothing pushed. Refuses BASE as the current branch. When `find` showed no open CR before and `open` printed a link, the front door records the CR for this clone's hourly merge; after a `find` that fails it records nothing and says so on stderr | `text: written` when it wrote the text, then the link. A host without change requests pushes the branch and prints one line, `none (<reason and the merge commands>)` |
| `snapshot CR` | reads the CR | JSON, below |
| `merge CR --method M --expected-head SHA [--message TEXT]` (typed as `kit-bin/host/code-host merge CR --method M [--message TEXT] --record PLAYTEST.md`: the front door runs `kit-bin/gates/playtest-verdict` on the CR's head and hands the validated SHA to the driver. It also refuses while the item waits for another one (`stages.md`, "Order between items"): the gate's exit 3 with `--record`, exit 1 with `--outside-workflow`, and exit 1 also with a passing `--record` from another folder, since the CR's own branch is asked too. Supply `--expected-head SHA` when the head was already checked to reject a change since that check. For a CR made outside the delivery flow, type `--outside-workflow --expected-head SHA` in place of `--record`: the front door refuses (exit 1) when the CR's branch shows a sign of the flow, a request record with `origin` `workflow` or a handoff folder naming the branch, and otherwise strips the option. Both options, or neither, exit 2. An empty or blank `--message` is refused with exit 2, before any driver call, in both forms) | merges the CR with method M (`merge`, `squash` or `rebase`) with a host-side check of the expected head as the host's rules allow, or puts it in the host's merge queue when the host requires one. TEXT is the last paragraph of a merge commit's message, so a trailer in it is read as one; `merge --method squash --message TEXT` lands one commit whose subject is the CR's title and whose body is TEXT; the GitHub driver passes the title as `--subject`, the GitLab driver as the first line of the squash message. Never bypasses a rule (no admin merge) | `merged <commit>` or `queued` |
| `hold CR` | turns off the CR's auto-merge and takes it out of a merge queue | `held`, or `nothing to hold` |
| `draft CR on\|off` | marks the CR a draft, or ready | the link |
| `label CR add\|remove NAME` | adds or removes label NAME on the CR. Adding one it has, or removing one it lacks, changes nothing. The GitHub driver creates a label the repository does not define; GitLab creates one on use | `labelled NAME` or `unlabelled NAME` |
| `reply CR [THREAD]` | stdin: the reply. Posts it in THREAD, or on the CR itself without one | the reply's link |
| `resolve CR THREAD` | resolves the thread | the thread's id |
| `log CR CHECK` | the failed part of CHECK's log (CHECK is a check's `id` from the snapshot) | log text; a check with no log on the host prints `no log: <link>` |
| `rerun CR CHECK` | reruns CHECK's failed jobs | the link |
| `branch NAME` | reads what the host knows about branch NAME, for branch cleanup (`sweep`, which asks only in a project whose adapter names `environments.dev.branch`; without it no branch is deleted, the GitHub `merge` keeps the head branch and the GitLab `open` asks for no source removal). Only requests of this repository count as NAME's own; no forks | one JSON object `{"protected": bool, "open": bool, "merged": [{"head": "<40-hex>", "base": "<branch>", "merged_at": "<UTC>", "url": "..."}]}`. `"open"`: an open request, drafts included, has NAME as its source, or any open request has it as its target. `"merged"`: the merged requests from NAME. A branch the host no longer has is not protected and still lists its merged requests. `sweep` deletes on the host's word only for a `merged_at` after its first run in the repository. Exit 3 for a host without requests: only a landing's own claim deletes (`sweep --just-landed`). In a run that already got its list of merged requests, exit 3 here is a failure of the host like any other: every branch stays. Any other failure keeps every branch, and so does an answer that is empty or holds more than one object, to this command or to `info` |
| `merged BASE SINCE` | lists the requests of this repository merged into BASE after SINCE (UTC), with every page the host has; no forks. `sweep` asks it once a run, whatever the number of local branches, and then asks `branch NAME` only about the branches it matches by name and head commit. Requests merged before SINCE may be in the list too | one JSON object `{"merged": [{"branch": "<source branch>", "head": "<40-hex>", "merged_at": "<UTC>", "url": "..."}]}`. It prints the whole list or fails: a failed or unreadable page, a rate limit or a limit of its own is exit 1 with the reason on stderr, and then `sweep` deletes nothing. Exit 3 for a host without requests. A driver without the command keeps every branch but the one a landing names (`sweep --branches --just-landed`) |
| `guards` | optional. Reads, for the whole project, what `branch` says about open requests and protection. `sweep` asks it once a run, after `code-host merged`, and then takes the merge facts from that list and asks `branch NAME` about none | one JSON object `{"open": ["<branch>"], "protected": ["<branch>"]}`. `"open"`: every branch of this repository that an open request, drafts included, has as its source or its target. `"protected"`: every protected branch the host has. It prints both whole or fails. A driver without the command, one that fails or one whose answer cannot be read leaves `sweep` to ask `branch NAME`, as before. The GitLab driver has it; the GitHub driver has not, because GitHub tells a branch's rules one branch at a time |
| `pipeline REF` | reads the newest pipeline (GitHub: workflow run) on the branch REF; no CR is needed. Exit 2 with no REF | one JSON object `{"state", "url", "sha"}`. `state` is `success`, `failed`, `running` (queued and pending too) or `none` (no run on that branch: empty `url` and `sha`). The git driver has no pipelines: it always answers `none`, exit 0. `/release` waits on it before the tag |
| `commit-pipelines SHA` | GitHub and GitLab only: reads the newest pipeline of each request and branch for exactly that full commit. `check-pipeline` reads it ([check-pipeline.md](check-pipeline.md)); a project's own driver is never asked | a JSON list, empty with no pipeline. Each: `id`, `url`, `sha` (the commit asked for), `ref`, `source` (`request` or `branch`), `state` (`success`, `failed`, `running`, `skipped`, `manual`), `whole` (`true` on GitLab, where a commit has one pipeline; `false` for a workflow), `fork`, `targets` (the branches its request goes into), `retargeted` (the request got another target after the pipeline began), `jobs` (each a `name` and a `state`) |

**Removing a merged source branch.** The built-in drivers delete it, or ask the host to, only for a request into `environments.dev.branch`: GitHub's `merge` deletes the head itself, and GitLab's `open` turns source branch removal on for a new request. A request into any other branch, an item's integration branch included, keeps its branch: the kit has no record a driver could use to tell an integration branch from one whose work may never reach the dev branch. A request that exists is left as it is, and one moved to another base on the host later keeps the option it was opened with. Neither happens when `origin` pushes to another repository than it fetches from: the checks read the one and the deletion would go to the other. https and ssh forms of one repository count as the same; several push URLs, or a URL the kit cannot read, count as another. A driver of your own that removes branches keeps to the same rules. GitLab's `open` does not look for requests stacked on the source branch: when a source branch is deleted as part of the merge, GitLab retargets up to four open merge requests that target it to the merge's target (not when the branch is deleted after the merge), and its docs do not say what happens to a fifth ([Update merge requests when target branch merges](https://docs.gitlab.com/user/project/merge_requests/)).

In an agent's session the front door also compares the head with the reviewed commit (`kit-bin/gates/reviewed`): `--outside-workflow --expected-head SHA` needs a record that covers SHA, and `open` records the head of each request it opens. In the owner's own terminal nothing is asked. The hook holds `--record` to a `Head:` commit made no later than the owner's word.

`code-host ask [--dir FOLDER] CR [--outcome TEXT]...` is a front-door command, not a driver one: it reads each request's snapshot, records the head of each and prints the one question to put to the owner (`stages.md`, "Asking for a merge"). Exit 1 says why a request cannot be asked about, and then nothing is recorded.

### Merges and releases with the host's own tool

The `merge-word` hook also holds these in an agent's session. After the owner's word, each has to name the commit the owner was shown:

| Command | Needs |
|---|---|
| `gh pr merge` | `--match-head-commit SHA`. `--auto` is refused |
| `glab mr merge` | `--sha SHA`. Auto-merge without a commit is refused, and so is GitLab's merge option of `git push` |
| The host's merge API | the commit in the call: a `sha` field, or `expectedHeadOid` in GraphQL |
| `gh release create` | `--verify-tag`. Without it `gh` makes a missing tag on the host's default branch |
| `glab release create` | the owner's word and a tag that is here and passes the tag rules. It has no flag like `--verify-tag`, and GitLab makes a tag it does not have yet on its default branch, so push the tag first |

An API call that writes a tag or a release is refused. A refused merge prints the command that works, and the same "merge" still counts.

### Who wrote a text

`written_by` says whose the current text is: `owner`, `other` or `unknown`. `owner` only when the host shows that the signed-in account wrote it: that account is the author and nobody else edited it. `other`: another account is the author. `unknown`: it cannot be shown either way. The kit treats `unknown` as `other`, and so does a driver that prints no `written_by`. Text that is not `owner` reaches a ship run only through `kit-bin/reader/read-item` and `read-talk`, which give it to a reader with no tools (`ship-workflow.md`, "Text written by others").

- **GitHub** shows the author, the last editor, the edit history and, for an issue, who renamed its title. An edit by another account, or a history too long to read, is `unknown`.
- **GitLab** does not show who edited a description or a note, so only a text of the signed-in account that was never changed is `owner`. A note the session resolved counts as changed; the driver marks such a note `resolve_only`.

### The snapshot

```json
{
  "url": "<the CR's link>", "state": "open | merged | closed", "draft": false, "title": "", "body": "", "base": "<branch>",
  "branch": "<branch>", "head": "<40-hex commit>", "head_date": "<the head commit's committer time>",
  "labels": ["<name>"], "created": "<when the CR was opened>",
  "merge": "clean | unstable | dirty | behind | blocked | draft | unknown",
  "decision": "approved | changes_requested | review_required | none",
  "queued": false, "merge_commit": null, "viewer": "<login>",
  "checks": [{"id": "", "name": "", "required": true, "url": "", "started": "", "bucket": "pass | fail | pending"}],
  "talk": [{"kind": "", "who": "", "written_by": "owner | other | unknown", "bot": false, "at": "", "url": "", "body": "", "thread": null}],
  "head_marks": [{"who": "", "on_head": true}],
  "unresolved": [{"thread": "", "url": ""}]
}
```

- `body`: the CR's description, as the host holds it; an empty string when it has none. `landing-message` takes the squash commit's body from it.
- `labels`: the names of the CR's labels; an empty array when it has none.
- `created`: the UTC time the CR was opened.
- `merge`: `clean` mergeable; `unstable` mergeable while a check outside the required ones fails; `dirty` conflicts with the base; `behind` the base moved and the host requires the CR to be up to date; `blocked` a rule holds the merge (an approval, a protected-branch rule); `draft`; `unknown` the host is still working it out.
- `decision`: `review_required` when the host still needs an approving review (`cr-watch` exits 4 when that is all that blocks the merge); `changes_requested` when a reviewer asked for changes and has not taken it back.
- `queued`: auto-merge is on, or the CR is in a merge queue.
- `checks`: one entry per name, the newest run of it. A name tells two checks apart: the workflow and the job where the host runs several workflows (`ci / test`), else the job. `required`: the base branch requires it to pass; a host without required checks marks every check that must pass for the merge. `bucket`: `pass` covers success, neutral and skipped.
- `talk`: everything people and bots wrote on the CR: comments, reviews with a body or a verdict, thread comments. Never a draft, never a system note, never a CI or deploy bot (its news arrives as checks). Its kind field is `comment`, `review (<verdict>)` or `thread comment on <path>`. `at` is when it was published, but a bot's comment counts at its last edit, because review bots rewrite their summary in place. `thread` is the id `reply` and `resolve` take, or `null`. `written_by` is above. `cr-watch` prints the text of an `owner` entry only, and reports an entry of the `viewer` when its `written_by` is `other` or `unknown`, except one with `resolve_only: true` (optional: only its time moved, by resolving the thread).
- `head_marks`: one entry per review or bot comment, `on_head` when it reviewed the head commit (a review on it, or a comment that names its short commit).
- `unresolved`: the threads still open.

## Rate limits

The built-in drivers wait out a rate limit on a call that only reads and try again: for the time the host names, else a minute, with at most four tries and 120 seconds of waiting for one call. Past that the call fails, and a failure never means yes. A call that writes (a merge, a comment, a label) is sent once. GitHub's primary limit ("API rate limit exceeded") resets up to an hour later and is not waited for. A driver of your own does its own waiting.

## Exit codes

`0` done. `1` the host refused or failed (its message on stderr). `2` bad arguments, a missing tool, or a CR, item or repository the host cannot find. `3` the host has no such thing (a host without change requests or items). A failure that may pass on a retry (network, sign-in) is `1`: `kit-bin/landing/auto-land` reads `2` or `3` from `info` as "this project takes no part in the hourly merge", and anything else as "unknown".

## A host without change requests

The `git` driver: `info` says `"change_requests": false`, `open` pushes the branch and prints the merge commands, and every other command but `info` exits 3. `/auto-ship` and `/approve-ship` then stop after the push and hand the owner the merge commands. Nothing in the kit pushes the base branch.


## Deployment setup

Protect the deployment branches, release tags and deployment environments. Limit deployment credentials to the corresponding environments.

- **GitHub.** Use GitHub-hosted runners for checks and restrict the deployment runner group to the trusted workflow on a protected ref.
- **GitLab.** Assign the `isolated` tag to a disposable runner with no deployment access. Register the `self-hosted` runner as protected and scope deployment variables to their environments.
