# Commands and settings

What you type in the terminal, and the files where you change how the kit behaves. Commands for a session, such as `/planning`, are on the [skills page](skills.md).

## agent-kit

| Type | What happens |
|---|---|
| `agent-kit` | Lists your accounts to [choose from](../guide.md#the-list). Enter starts the one you last used in this project |
| `agent-kit NAME` | Starts that account, such as `agent-kit claude-work`. Anything after the name goes to the tool |
| `agent-kit TOOL` | Starts your only account of that tool, or lists them. `TOOL` is `antigravity`, `claude`, `codex` or `grok` |
| `agent-kit add` | Lists the settings folders you have that are no account yet, and adds the ones you choose. See [folders you already have](../guide.md#folders-you-already-have) |
| `agent-kit add NAME` | Adds an account in the folder `~/.NAME`, new or existing. `NAME` is the tool, a hyphen and a word: small letters, digits and hyphens |
| `agent-kit accounts` | Lists your accounts, then the settings folders that are not connected. Sets nothing up |
| `agent-kit ignore FOLDER` | Hides a settings folder you leave out on purpose, so it is no longer named or offered. Nothing in it changes |
| `agent-kit ignore` | Lists the hidden folders |
| `agent-kit ignore --undo FOLDER` | Shows a hidden folder again |
| `agent-kit inspect NAME` | Shows one account: its folder, the version of the kit, and what to type into T3 Code. Shows no passwords and changes nothing. `--json` prints it for a script |
| `agent-kit update` | Moves every account to the newest version |
| `agent-kit check` | Tests every account. In Codex it fails until you trust the kit's check, see [tools](tools.md#turn-the-check-on). `agent-kit check NAME` tests one. Takes a few minutes and also needs `gitleaks` and `node` |
| `agent-kit lanify` | Connects the kit to your task list in Lanify, see [below](#connect-lanify) |
| `agent-kit remove` | Takes the kit out of every account. `agent-kit remove NAME` takes it out of one |
| `agent-kit help` | Prints this list |

Options of `agent-kit add`:

| Option | What it does |
|---|---|
| `--folder DIR` | Uses a settings folder you already have. You stay logged in |
| `--brain DIR` | Connects the account to the brain in `DIR`. If the folder is missing, the kit makes an empty brain there |
| `--no-brain` | Gives the account no brain |

Without `--brain` or `--no-brain` the account uses `~/brain`. The guide has [examples of each choice](../guide.md#choose-a-brain).

To install with the script and without questions, name the tools first:

```sh
gh api -H "Accept: application/vnd.github.raw" repos/AI-Crew-team/agent-kit/contents/install.sh | AGENT_KIT_TOOLS="claude codex" bash
```

The names are `antigravity`, `claude`, `codex` and `grok`. For a named tool the kit adds every settings folder it uses. A tool with no folder gets a new account, such as `claude-main`.

Without a terminal and without `AGENT_KIT_TOOLS`, setup changes no account. It prints the folders it found and the command that adds each. The [guide](../guide.md#install-and-start) shows how to install.

### With the Linux package

The package puts the command at `/usr/bin/agent-kit` and brings the kit with it. The command takes the kit from the package and puts your copy in `~/.local/share/agent-kit/source`. It downloads nothing for that.

`agent-kit update`, `agent-kit check` and `agent-kit remove` work as described above. One thing differs: a newer version of the kit comes with your system's updates. After such an update, `agent-kit update` moves your accounts to it. A package that added no repository of its own tells you where to get the newer package.

If you installed with the script before, your copy moves to the package the first time you run `/usr/bin/agent-kit`. A copy that is newer than the package stays as it is until the package is as new.

When `agent-kit remove` has taken the kit out of the last account, it prints the command that removes the package.

## Your own rules

| File | Who reads it | Active after |
|---|---|---|
| `~/brain/rules.local.md` | Every account that uses this brain | `agent-kit update` |
| `AGENTS.own.md` in an account's folder | That account. The kit makes the file when you add a folder that has rules of its own, and you can write one yourself | `agent-kit update` |
| `~/brain/skill-names.tsv` | Your own names for skills, see [skills](skills.md#your-own-names) | `agent-kit update` |

Don't edit `AGENTS.md` in an account's folder. The kit writes it again at each update, and stops when it finds your changes in it.

In Antigravity the file is `~/.gemini/config/AGENTS.own.md`. In Claude Code, Codex and Grok it is directly in the account's folder.

## Settings for this computer

`~/.config/agent-kit/settings.json` is optional. It holds for every account on this computer. You edit it yourself; agents must leave it alone, except for `thread_handoff`, which they store after you answered. An example with all settings:

```json
{
  "remove_finished_worktrees": "none",
  "remove_merged_branches": "none",
  "push_guard_off_in": ["~/projects/notes"],
  "update_notice_after_days": 3
}
```

| Setting | What it does |
|---|---|
| `"remove_finished_worktrees": "none"` | Agents list finished working copies of your project (Git worktrees) and remove none. Without the setting they remove one when its changes are merged, it has no uncommitted files and nothing uses it |
| `"remove_merged_branches": "none"` | Agents delete no branch. Without the setting they delete a short-lived branch once the code host shows it merged, or right after the landing that merged it, locally and on GitHub or GitLab, and never a long-lived, protected or unmerged one. What only git shows as merged stays. A project whose `agent-kit.json` names no `environments.dev.branch` (or is missing or unreadable) has no branch deleted. `git branch <name> <sha>` brings one back |
| `"clean_task_files": "none"` | The task files of a merged change stay where they are. Without the setting they move to a holding folder, which keeps them for 30 days |
| `"thread_handoff": true` | In T3 Code a finished step opens a new thread for the next step, instead of telling you what to type. `false` keeps the message. While it is neither, `/planning`, `/build` and `/playtest` ask you in T3 Code before they start, once for each computer |
| `"push_guard_off_in": ["~/projects/notes"]` | Agents may push to every branch from these repositories, `main` and forced pushes included. See [below](#let-agents-push-in-one-repository) |
| `"update_notice_after_days": 3` | The message about a newer version waits until that version has been known on this computer for 3 days. If another version comes out in between, the days start again, but you never wait longer than 14 days after the first one you missed. `0` shows the message at once, as without the setting. Claude Code only: the line the `agent-kit` command shows is not delayed |

`agent-kit check` says what the settings `push_guard_off_in` and `update_notice_after_days` do on your computer, and warns about an entry that has no effect. On a computer with T3 Code it also warns while `thread_handoff` is undecided.

### Let agents push in one repository

The kit refuses a push to a branch that others rely on. For a repository where that doesn't matter, such as your own notes, you can allow it with `push_guard_off_in`.

- Each entry is the top folder of one repository, written in full or starting with `~/`. Its other working copies count too. A folder that holds several repositories opens nothing.
- The command may hold only `cd` and `git push`. The agent commits in one command and pushes in the next.
- A push that takes submodules along is still refused.
- It works in every supported tool, and in `autoloop` too, where nobody is watching.
- Merging a pull or merge request still needs your "merge", and branch protection on GitHub or GitLab still applies.

## Settings for a project

`/scaffold` writes `agent-kit.json` in the project. These are the keys people change later. The [full list](../../kit/docs/project-adapter.md) is written for agents.

| Key | What it does |
|---|---|
| `"check": "npm test"` | The command that must pass before a change can merge |
| `"check_pipeline": {"jobs": ["check"]}` | Your pipeline on GitHub or GitLab is the full check. Agents no longer run it on your computer: they test the files they changed, and a change merges only when the pipeline of its last commit is green. `kit/docs/check-pipeline.md` has every option. |
| `"auto_merge": {"after_minutes": 60}` | A change that passed everything merges into the development branch by itself after an hour without activity. Without the key it waits for your "merge". The key is on for everyone who has the repository, and each computer merges only the changes its own agents opened. Your computer must be on for it to run |
| `"autoloop": true` | After you approve a goal, build and playtest run without you, up to the merge. Claude Code and Codex only |
| `"mcp_server": "linear"`, inside `tracker` | The name of the MCP server for your task tracker. `autoloop` needs it when your agent reaches the tracker through an MCP server, and does not start without it. Write `"none"` when no MCP server is needed |
| `"mutation": false` | The kit doesn't break new code on purpose to see if the tests notice. Turning it on takes more than `true`: it needs a tool for your language, so ask the agent to set it up. The full list has the keys |

The timer behind `auto_merge` belongs to one account. `/scaffold` installs it when you turn automatic merging on. You can also do it yourself, in that account's folder:

| Type | What happens |
|---|---|
| `~/.claude-main/kit-bin/landing/auto-land --install-job` | Installs the timer, once for this computer |
| `~/.claude-main/kit-bin/landing/auto-land --add ~/path/to/project` | Puts a project on the timer's list |
| `~/.claude-main/kit-bin/landing/auto-land --job-status` | Says whether it runs |
| `~/.claude-main/kit-bin/landing/auto-land --remove-job` | Removes it |

On Linux it needs systemd or cron.

`writes` under `tracker` says whether an agent may change your task list: `auto`, `ask` or `never`.

## Connect Lanify

If your task list is in [Lanify](https://ai-crew.dev/projects/lanify), connect the kit to it once on each computer. Type this yourself in a terminal, because it asks for a token:

```sh
agent-kit lanify
```

1. It asks for the address of the server and for an agent token. You get the token in Lanify, under Agents, your agent. It is not shown while you paste it. If this computer is already connected, it may ask nothing.
2. It tries the token before it saves anything. A token that may only read is refused, because the kit has to add and move tasks.
3. It saves the token with your other [saved passwords](#saved-passwords) and says which workspace it is connected to.

If a step fails or you stop it, the earlier token and files are put back. You can run it again at any time. On Linux it needs `secret-tool` or `pass`. Without `gitleaks` the kit can read your tasks but writes nothing to Lanify.

## Turn a refusal off

Each refusal has its own switch, listed on the [refusals page](refusals.md).

## Saved passwords

An agent can run a command that needs a password without seeing the password. You save it once and allow its name.

1. Save it. Each command asks for the password, so type it in a terminal and never in a chat. `ITEM` is a name you choose, and `ACCOUNT` is your user name for the service.

   | System | Type |
   |---|---|
   | Mac | `security add-generic-password -U -s ITEM -a ACCOUNT -w` |
   | Linux with a desktop | `secret-tool store --label=ITEM service ITEM account ACCOUNT` |
   | Linux, also on a server | `pass insert ITEM/ACCOUNT` |

2. Add a line with `ITEM@ACCOUNT` to `~/.config/agent-kit/secrets.txt`. The agent can use only the names in this file.

On Ubuntu and Debian `secret-tool` is in the package `libsecret-tools`, on Fedora in `libsecret`.

## Check logs

Each time the kit runs your project's `check`, it writes a line to a log in `~/.local/state/agent-kit`. The log shows whether a check failed while the computer was busy, when a test can run into its time limit without a real fault. The kit only writes these numbers down and decides nothing from them.

| File | Holds |
|---|---|
| `checks.jsonl` | Checks of finished commits |
| `test-first.jsonl` | Checks that new tests fail before the code exists |

| Field | Meaning |
|---|---|
| `ran_s` | Seconds the check ran |
| `load_start`, `load_end` | How busy the computer was before and after: the system's load average over one minute |
| `cpus` | Number of processor cores. A load well above this number means a busy computer |

A field is `null` when the check did not run or the number could not be read. The [full list of fields](../../kit/docs/stages.md#check-logs) has a command that shows the failed checks with their load.
