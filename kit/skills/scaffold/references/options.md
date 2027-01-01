# Where the code and the tasks can live

One block per adapter the kit ships. Each line is `- key: ` and one value in backticks. A list is a JSON array. The skill reads the rows with `jq` and shows `about` to the person in these words.

- `adapter` is the name the answers file takes: `tracker` is `file`, `github`, `linear`, `jira` or `lanify`, `code_host` is `git`, `github` or `gitlab`.
- `needs` lists the commands that must be on the path.
- `signed_in` is the command that proves the person is signed in, or `none`. Run it before offering the option. For a tracker that reads credentials from the environment it is the adapter's own `statuses` command, which only reads. The skill never asks for a credential in the chat and never puts one on a command line: the person starts the session with the variables set from their own secret store.
- `credentials`, when present, names the environment variables the adapter reads. Tell the person which ones.
- `needs_remote` is `yes` when the option only works with a repository on a server.
- `setup` is `yes` when the option has a one-time setup, which the script runs on the person's yes.

## Trackers

### File tracker (tracker)
- adapter: `file`
- about: `Keeps each task as a text file inside the project, on your computer only. It is free and needs no account.`
- needs: `["jq"]`
- signed_in: `none`
- needs_remote: `no`
- setup: `no`

### GitHub issues (tracker)
- adapter: `github`
- about: `Keeps each task as an issue on GitHub, where you can read and edit it in the browser. A free GitHub account is enough.`
- needs: `["gh","jq"]`
- signed_in: `gh auth status`
- needs_remote: `yes`
- setup: `yes`

### Linear (tracker)
- adapter: `linear`
- about: `Keeps each task as an issue in Linear, which the team already uses. Linear has its own plans and prices, and the kit only needs an API key from your account.`
- needs: `["curl","jq"]`
- signed_in: `bash <skill folder>/../../templates/project/trackers/linear.sh statuses`
- credentials: `["LINEAR_API_KEY","LINEAR_TEAM"]`
- needs_remote: `no`
- setup: `no`

### Jira (tracker)
- adapter: `jira`
- about: `Keeps each task as an issue in Jira Cloud, which the team already uses. Jira has its own plans and prices, and the kit only needs an API token from your account.`
- needs: `["curl","jq"]`
- signed_in: `bash <skill folder>/../../templates/project/trackers/jira.sh statuses`
- credentials: `["JIRA_API_TOKEN","JIRA_EMAIL","JIRA_SITE","JIRA_PROJECT"]`
- needs_remote: `no`
- setup: `no`

### Lanify (tracker)
- adapter: `lanify`
- about: `Keeps each task as a card on a board in Lanify, where you can also watch the agents work. It needs a Lanify account (the kit adds no cost of its own), this computer connected to it (one step in your terminal), and gitleaks, which scans every text before it goes to Lanify.`
- needs: `["curl","jq"]`
- signed_in: `bash <skill folder>/../../bin/host/lanify statuses`
- credentials: `["LANIFY_TOKEN"]`
- needs_remote: `no`
- setup: `no`

Connect, once for each computer: the person runs `bash <skill folder>/../../bin/host/lanify-setup` in a terminal of their own (write out the full path for them). With the Lanify connector it asks nothing; else it asks for the server's address and an agent token from Lanify (Agents, your agent). You cannot run it for them, and the token never goes into the chat. Wait for their word, then run `bash <skill folder>/../../bin/host/lanify workspace`: it prints the workspace and `READ` or `READ_WRITE`. With `READ` no task can be filed or moved, so say that the agent needs read and write access in Lanify. If they do not want to connect now, take another tracker.

Show sessions, for each person and project, only when the project's tracker is Lanify. Run `bash <skill folder>/../../bin/host/lanify-sessions state` in the project folder first.
- `on`: say that the folder is linked and ask nothing. `other`: ask nothing.
- `off`, `old`, `declined` or `unknown`: ask "Show sessions from this project in Lanify?" as a choice block: a) Yes **Recommended**, b) No, c) I'm not sure. Recommended: a, because "Without this, your sessions do not show on the Lanify board." A yes runs `bash <skill folder>/../../bin/host/lanify-sessions on` in the project folder; show its answer. When it exits 1, tell the person that the folder is not linked and what the answer said, never that it is done. A no runs `bash <skill folder>/../../bin/host/lanify-sessions no`, which also stops the reminder at the start of a session.
- `missing`: say that the `lanify` program is not on this computer, and offer to run the connect command, shown word for word: `curl -fsSL https://lanify.app/connect.sh | sh`. Only after a yes, run `bash <skill folder>/../../bin/host/lanify-sessions connect` in the background: it opens a page in the browser, prints a link and a code and waits up to 10 minutes, so show the person both. After it exits 0, ask the question above. On a no, run nothing and offer to stop the reminder with `bash <skill folder>/../../bin/host/lanify-sessions no`.

The answer belongs to this person on this computer: never write it into `agent-kit.json`, the answers file or another file of the repo, and never answer it from one. These steps come after the script and write nothing in the project: when one fails or is refused, the setup is still finished. Say what did not happen and go on with the hand-over.

Connect the repository in Lanify, a step each hand-over names when the tracker is Lanify, so that Lanify sees the project's pushes and merge or change requests. An admin of the workspace does it at `https://lanify.app/<workspace>/settings?tab=integrations&project=<KEY>`: `<workspace>` is the first line of `bash <skill folder>/../../bin/host/lanify workspace`, and `<KEY>` is the project key.

## Code hosts

### Plain git (code host)
- adapter: `git`
- about: `Keeps the code in git on your computer only, and the flow prints the commands you run to merge. It is free and needs no account.`
- needs: `["git"]`
- signed_in: `none`
- needs_remote: `no`
- setup: `no`

### GitHub (code host)
- adapter: `github`
- about: `Keeps the code on GitHub and opens a pull request, a page where a change is reviewed before it is merged. A free GitHub account is enough.`
- needs: `["gh","git"]`
- signed_in: `gh auth status`
- needs_remote: `yes`
- setup: `no`

### GitLab (code host)
- adapter: `gitlab`
- about: `Keeps the code on GitLab and opens a merge request, a page where a change is reviewed before it is merged. A free GitLab account is enough.`
- needs: `["glab","git"]`
- signed_in: `glab auth status`
- needs_remote: `yes`
- setup: `no`

## Tracker questions

Both modes ask these, after the tracker is chosen. New-project mode expects "no tracker yet" as the usual answer to "Does this project already track its work somewhere?", so it offers the table above and recommends the file tracker unless the code host matches a tracker in it. Adapt mode may meet an existing tracker ([adapt.md](adapt.md)).

**Write mode.** "May sessions write to the tracker themselves?" Say each answer in plain words.

- **a)** `auto`: sessions move and file items without asking.
- **b)** `ask`: a session shows each write at its stop and does it only on your yes.
- **c)** `never`: sessions write nothing. Each write appears as a `Tracker:` line for you to do by hand.
- **d)** I'm not sure.

> **Recommended: ask (b)** for an existing tracker that other people use, because nothing changes in their board without your yes.
>
> **Recommended: auto (a)** for the file tracker, because only you read it.

Mark the recommended option with **Recommended** as `kit-docs/choice-block.md` says.

The answers field `writes` holds `auto`, `ask` or `never`.

**Sizes.** When the adapter reports an estimate field, ask "Which value means XS, S, M, L, XL?" with a proposal, and write the five values into `sizes`. Without an estimate field, say that sizes are kept in the item's folder, and write an empty `sizes`.

**Slices.** One sentence saying what a slice will be in this tracker: a sub-task or sub-issue where the adapter makes one, otherwise a separate item with a label, and for the file tracker an item whose id continues its parent's.

## Mutation testing

One question, after the tracker: "Do you want mutation testing on this project?" Say in one sentence what it is: a tool puts small deliberate mistakes into the changed code and checks that a test catches each one. Say what it costs: each change takes longer, often by several minutes, because the tests run again for each mistake.

- **a)** On: every change is checked.
- **b)** Set up and off by default: the tool is installed, and the person turns it on for one item by adding `mutation:on` to the stage command. **Recommended**
- **c)** Off.
- **d)** I'm not sure.

> **Recommended: b**, because the tool is ready for the change that needs it and the others stay fast.

The answers field `mutation` holds `on`, `ready` (b) or `off`.

- `on` and `ready` need the stack row's `mutation_tool`, `mutation_reader`, `mutation_test` and `mutation_install` ([stacks.md](stacks.md)). A row without them gets only `off`, and so does a stack found by a lookup. Say why in the question: the kit has no vetted mutation tool for that stack.
- The tool is a new dependency of the project. Name it, say why, and wait for a yes. On yes, copy the four fields into the answers file with `jq` and set `mutation_install_ok` to `yes`. On no, store `off`.

## Feature docs

One question, in both modes: "Where should feature specs and plans live? Private: keep them on this machine under private/features/. Shared: commit them under docs/features/ for everyone with repository access." Say with it that anyone can read shared files in a public repository, including from history after they are removed.

- **a)** Private. **Recommended**
- **b)** Shared.
- **c)** I'm not sure.

> **Recommended: a**, because nothing leaves this machine, and you can switch later.

The answers field `feature_docs` holds `private` or `shared`. Every new interactive setup needs a choice: "I'm not sure" gets the explanation and the question again, never a silent default. When the project already has an answer, show it and keep it unless the person changes it.

Shared needs the committed layout. A private layout promises no tracked changes, and the script refuses the two together. When the person wants shared and chose the private layout, offer the committed layout first, and go back to that question on a yes. On a no, keep `private`. Never commit a private configuration.

On `shared`, ask one more: "Whose approval of a docs request counts?" It takes numeric code-host user IDs (`feature_docs_approvers`, a list of positive integers). `gh api users/<login> --jq .id` prints one on GitHub, `glab api "users?username=<name>"` on GitLab. With none, leave the field out and say that publication cannot be verified on another machine until `feature_docs_approvers` is set.

## Hosting

One question, in the git flow step, before the tag format: "Where will the app run?"

- **a)** On your own machine: the pipeline builds, deploys and smoke-tests it with Docker Compose on a runner you own. **Recommended**
- **b)** A managed host: you set the deploy and smoke commands later.
- **c)** Later.
- **d)** I'm not sure.

> **Recommended: a**, because the kit ships the deploy and smoke scripts and the pipeline file for it, so a release works with no more setup. The non-technical track gets a without the question.

The answers field `hosting` holds `own-machine` (a), `managed` (b) or `later` (c).

- `own-machine` needs `dev_address` and `prod_address`, the http or https addresses where the dev and production copies answer (ask for them, one per message). It deploys on a `vX.Y.Z` tag, so the tag format must be semver: offer only that format and say why.
- `managed` takes the two addresses when the person has them. `later` takes none. Both leave the deploy and smoke commands as placeholders that exit 2, and the hand-over says so.
- In adapt mode the same fields apply, and the optional `tag_format` sets the tag filter of the pipeline file.

## Agent wordings

A tracker the kit has no adapter for is reached through the person's own AI tools. The answers file then says `agent:NAME`, and the script writes these six values with the tracker's name in place of `<tracker name>`. The skill never writes them and never takes wording from a lookup. The moments are not here: they come from the person's answers, as `agent:` lines when the session reaches the tracker through MCP tools and `owner:` lines otherwise ([adapt.md](adapt.md)).

- show: `agent: use the <tracker name> tools to read item <N> and print its title on the first line, then its description`
- size: `agent: use the <tracker name> tools to read the size of item <N> and print one of XS, S, M, L or XL, or nothing when it has none`
- children: `agent: use the <tracker name> tools to list every subtask of item <N>, one tab-separated line each, in order: id, open or closed, the ids that block it or -, title; nothing when there is none`
- create_slice: `agent: use the <tracker name> tools to create a slice as a child item of item <N> from the title and brief you were given, set as blocked by each item its After: line names when the tracker has such links, and print the new id`
- new: `agent: use the <tracker name> tools to create a new item from the title and description you were given, and print the new id`
- file_bug: `agent: use the <tracker name> tools to file a new item with the severity, title and description you were given, and print the new id`
