# Setting up a new machine

This page takes a fresh Mac or Linux machine to a working profile, in order. The second half explains who owns each file in a profile, so nothing is lost or overwritten in the move. Run `kit/bin/doctor` at the end.

## Bootstrap

### 1. Tools

On a Mac:

```
brew install jq git gitleaks node
```

With the Linux package of the kit, the programs the kit needs come along, gitleaks, node, `lsof` and `sqlite3` included. The programs for saved passwords, the clipboard, notifications and cron are recommended there and not required. On Alpine they are not installed.

With the install script or a clone, on Debian or Ubuntu, and on Fedora:

```
sudo apt install git jq curl perl nodejs gitleaks
sudo dnf install git jq curl perl perl-Digest-SHA nodejs gitleaks
```

Debian 12 has no `gitleaks` package, and `apt` then installs nothing: take the word out of the line and install the build from the [release page of the gitleaks project](https://github.com/gitleaks/gitleaks/releases). Its git, 2.39, is one version too old to undo a release (`code_host.revert`); `doctor` says so.

For saved passwords add `libsecret-tools` (Fedora: `libsecret`) or `pass`; for the clipboard `wl-clipboard` or `xclip`; for notifications `libnotify-bin` (Fedora: `libnotify`). The hourly merge needs systemd or cron. Add `lsof` (same name on Fedora), which the kit asks whether a process uses a worktree: without it no merged worktree is removed by itself. `doctor` warns when `lsof` is missing. If you use T3 Code, add `sqlite3` (Fedora: `sqlite`): the kit reads T3 Code's database with it, and without it a "merge" you type there does not count. `doctor` warns about that too.

`bash` and `shasum` come with macOS. Install Claude Code itself from [Anthropic's instructions](https://code.claude.com/docs/en/setup), then start it once per profile to sign in. A checkout used for kit development also needs the tool versions in its `mise.toml`.

### 2. Get the kit

A normal install needs no clone, because the `agent-kit` command does it: see [Install](https://github.com/AI-Crew-team/agent-kit#install) and the [guide](https://github.com/AI-Crew-team/agent-kit/blob/main/docs/guide.md#install-and-start). This page is the lower-level way, from a clone.

```
git clone https://github.com/AI-Crew-team/agent-kit.git
cd agent-kit
```

Clone your brain repository too, if you keep one. Run every command below from the root of the kit's clone.

To run from a pinned release instead of the checkout, create the release copy with `update` (step 6). The checkout must have the tag and `origin` must have the same commit.

### 3. Machine-local files

These files live in `~/.config/agent-kit/`, outside every repository. They hold names and settings only, never secret values. A new machine starts without them, so create each one you need. On a machine with T3 Code, decide `thread_handoff` in `settings.json` first.

| File | Holds | Read by |
|---|---|---|
| `secrets.txt` | One saved password per line, by its name in the Keychain or the Linux password store: `ITEM[@ACCOUNT]  what it is for`. `#` starts a comment. | `bin/with-secret` (fail closed: an unlisted item is refused), `bin/doctor` |
| `name-denylist.txt` | Names that must never appear in a shared file, one per line, case-insensitive. | `bin/doctor`, the commit scan |
| `commit-owners.txt` | The code-host accounts whose repos must follow Conventional Commits and the branch names, one per line, compared without case. `#` starts a comment. | the commit-msg hook (`kit-bin/checks/commit-hooks`), `bin/doctor` |
| `brain-denylists.txt` | Paths of private phrase lists that the brain commit scan checks, one per line. | the commit scan on brain changes |
| `vault-notes` | One line: the path of the folder of the owner's notes. Optional. The old name `clean-code-notes` still works when `vault-notes` is absent. | `bin/insights/vault-note`, `bin/insights/digest-notes` (through the `clean-code` and `scaffold` skills) |
| `settings.json` | Optional. One JSON object of machine settings. `"remove_finished_worktrees"`: removal is on without this file or key, and `"all"` says the same: agents remove every finished worktree (merged, clean, unused) that sits in a folder where sessions make worktrees (`.worktrees/` or `.claude/worktrees/` in the main folder, `<main folder>.worktrees/`, `~/.t3/worktrees/`), by real path; one anywhere else stays. `"none"` turns removal off and makes them list those only; a file that cannot be read, or another value, counts as `"none"`, with a line on stderr. `"remove_merged_branches"`: on without this file or key, and `"all"` says the same: merged short-lived branches are deleted on positive proof, in a project whose `agent-kit.json` names `environments.dev.branch` (in any other, never), locally and on the host (`kit/README.md`, "Merged branches"); `"none"` deletes none and opens change requests without source branch removal; a file that cannot be read, or another value, counts as `"none"`, with a line on stderr. `"push_guard_off_in"`: a list of repositories that are open for pushes, such as `["~/projects/notes"]`. Each entry is the top folder of a git working tree, absolute or starting `~/`, and stands for that whole repository with its linked worktrees. A subfolder, a folder that holds repositories, the home folder and anything above it open nothing, and so does a settings file that lies inside the pushed repository or the session's. A push passes when the line holds nothing but literal `cd`s and `git push ...` or `git -C <literal folder> push ...`, and every push runs in a listed repository; everything else is guarded as without the key, so commit in one call and push in the next, with no `| tail`. A push that takes submodules along stays guarded. It goes by where the push runs, not by where it goes. The hook sees its own environment, so a `git` function, alias or `GIT_` variable that only the tool's shell has is not seen, and the repository's `pre-push` hook or a program named with `--receive-pack` or `--exec` runs as usual. It does not change the owner's "merge", the refusal of request merges in Codex, Grok and Antigravity, the deny list or branch protection on the host. Unattended loop sessions get it too. It holds wherever `push-guard` runs: in Claude Code, and through `command-guard` in Codex, Grok and Antigravity. `"update_notice_after_days"`: a whole number; the session-start line about a newer version waits until that version has been known on this machine for that many days without a newer one, and never longer than 14 days after the first missed version. 0, no key or another value shows it at once. `doctor --profile` says what `push_guard_off_in` and `update_notice_after_days` do. `"thread_handoff"`: the one setting a machine with T3 Code has to decide; off without this file or key, and until it is `true` or `false` the first `/planning`, `/build` or `/playtest` in T3 Code asks before it starts, and `doctor --profile` warns. Decide it with `kit-bin/stages/thread-handoff --set true` or `--set false`, which keeps the other keys. `true` makes a stage that ends in a T3 Code thread (one where `T3CODE_THREAD_ID` is set, outside the autoloop) open the next stage's thread instead of printing `/clear` and a command; a value other than `true` or `false` is off too, with a line on stderr. `"clean_task_files"`: agents clean the task folders of landed and released items by themselves without this file or key, and `"all"` says the same; `"none"` turns that scan off, as does a file that cannot be read or another value, with a line on stderr. `"repository_paths"`: where the repositories that a project's `agent-kit.json` lists under `repositories` lie on this machine, as `{"<host/owner/repo>": "<absolute path>"}`. Without an entry the kit takes the folder `../<name>` beside the project's main checkout. The folder counts only when its origin, for fetch and push, is that repository. Agents must not change this file's settings, except `thread_handoff` through that command, with your answer. | `kit-bin/landing/sweep` and `task-files sweep`, after a landing and at the start of every stage; the `push-guard` and `update-check` hooks; `doctor --profile`; `kit-bin/stages/thread-handoff`, which the stage skills and the `next-step` hook ask; `kit-bin/ship/related-repo` |

Set `AGENT_KIT_SECRETS`, `AGENT_KIT_DENYLIST`, `AGENT_KIT_COMMIT_OWNERS`, `AGENT_KIT_BRAIN_DENYLISTS`, `AGENT_KIT_VAULT_NOTES` or `AGENT_KIT_SETTINGS` to use another location. Doctor also reads `$BRAIN_DIR/lint/project-names.txt` when a brain exists.

Copy these files from the old machine over a channel you trust (a disk, not chat or email), or write them again from the table in your ownership notes. Do not keep them in a repository.

The kit's scripts also keep logs in `~/.local/state/agent-kit/`: `stages.jsonl`, `checks.jsonl`, `moments.jsonl` and `outcomes.jsonl`. Copy the folder over as well. Nothing recreates `outcomes.jsonl`, the record of each landed and reverted item that `kit-bin/outcomes/revert-rate` reads; without it the rate starts again from zero. The folder `held/` in it is the holding folder (`$AGENT_KIT_HELD` names another): `kit-bin/stages/scratch-clean`, `kit-bin/landing/retire-worktree`, `handoff-archive` and `task-files` move what a removal could lose there, such as ignored files that exist only in a finished worktree or a temp repository with uncommitted files, and they stay for 3 days (30 for files from a worktree and for task files, which `kit-bin/landing/task-files restore N` brings back). `kit-bin/stages/held list` shows them with their age and original path, `held restore ID` puts one back, and `held purge` removes the old ones (every `held put` purges first). Do not copy `held/` to a new machine.

### 4. Keychain items

The Keychain does not travel with the files. For each item in `secrets.txt`, create it again on the new machine, in a terminal you type into. An agent's shell has no terminal for the prompt, and the value must not pass through a chat.

```
security add-generic-password -U -s ITEM -a ACCOUNT -w
```

`-w` as the last option makes `security` ask for the value. Leave out `-a ACCOUNT` for an item with no account. Take each value from the service that issued it or from a password manager. If a value is lost, issue a new one and revoke the old.

Check an item exists without reading it (no `-w`):

```
security find-generic-password -s ITEM >/dev/null && echo present
```

On Linux `with-secret` asks `secret-tool` first (the desktop's keyring) and then `pass`, which also works on a server without a desktop. Save an item with one of these; each asks for the value:

```
secret-tool store --label=ITEM service ITEM account ACCOUNT
pass insert ITEM/ACCOUNT
```

Without an account, leave out `account ACCOUNT`, or save it as `pass insert ITEM`.

Doctor warns, by name only, for each listed item that the Keychain or the Linux store lacks.

Items that other tools read directly (not through `with-secret`) are not in `secrets.txt`. List them in your ownership notes so they are not forgotten.

### 5. Other tools that write into a profile

Anything that adds to a profile outside the kit (a terminal multiplexer's hook, a status line script, personal skills) needs its own setup run. Your dotfiles or setup script owns those. Run them first, because install refuses to merge when `settings.json` changes during its run.

### 6. Install per profile

A profile is a folder that `CLAUDE_CONFIG_DIR` points at. Create it, then install into it. Repeat for each profile.

```
mkdir -p ~/my-profile
kit/bin/install --profile ~/my-profile --dry-run
kit/bin/install --profile ~/my-profile --brain $BRAIN_DIR --project NAME
```

The `--brain` and `--project` flags are optional. Steps 7 and 8 say what they do.

For a pinned release, use `kit/bin/update --profile ~/my-profile --tag vX.Y.Z` in place of `install`. Both read and write the manifest in `PROFILE/.agent-kit/manifest.json`.

For machine-wide Git hooks, set `AGENT_KIT_MACHINE_HOOKS=on` on the Claude profile install command or run `kit-bin/checks/commit-hooks machine` separately. This puts the kit's commit-msg hook (Conventional Commits 1.0.0) and pre-push hook (branch names `<type>/<id>-<slug>`) into git's template folder and sets the global `init.templateDir` when it is unset, so every repo you create or clone from then on gets the hooks, whichever agent commits or pushes. A repo that existed before gets them with `git init` run again inside it, which adds a missing hook and changes nothing else; a repo with an older copy of the kit's hooks gets the current one with `kit-bin/checks/commit-hooks repo <folder>`. The hooks check a repo that has `agent-kit.json`, a repo with no remote, and a repo whose remote belongs to an account in `commit-owners.txt` (step 3); other repos keep their own rules. Set `AGENT_KIT_MACHINE_HOOKS=on` for the machine-hook and owners-list checks in `doctor --profile`.

Install only adds to `settings.json`. It never replaces a value someone else set, and it stops on a conflict before writing.

### 6b. The auto-merge timer (optional)

The hourly merge is off unless a project's `agent-kit.json` has an `auto_merge` key: `"auto_merge": {"after_minutes": 60}` turns it on. It also needs this timer and the project on its list. Each computer merges only the requests its own agents opened, so teammates who share the key never merge each other's work; a request opened before this rule with no record waits for your "merge". So does a request that changes what counts as a passed check: `check`, `check_passed`, the `check_inputs` list or `check_pipeline` in `agent-kit.json`, or the pipeline that `check_pipeline` names. That merge is the host's squash merge and does not run a project's `land` command; your typed "merge" does. In a project with the key, `/playtest` sets both up when they are missing; to do it yourself, run this once per machine, from one profile, by the profile's own link:

```
~/my-profile/kit-bin/landing/auto-land --install-job
~/my-profile/kit-bin/landing/auto-land --add ~/path/to/project
```

`--install-job` starts a timer named `local.agent-kit.auto-land`: a LaunchAgent on a Mac, a systemd user timer on Linux, or a crontab entry on a Linux machine where systemd has no user session. It runs `auto-land` every 10 minutes while the machine is awake; `--interval SECONDS` changes that. It must be called through `<profile>/kit-bin/landing/auto-land`, because that link follows each release; any other path refuses. `--add` lists a project; `--applies`, run inside a project, says whether the hourly merge happens there; `doctor` warns when a project is listed and the timer is missing, or a listed project has no `auto_merge` key. A systemd timer stops when you log out; `loginctl enable-linger` keeps it running. A merge that is stuck shows a notification, on Linux through `notify-send`. Without it `doctor` warns, and the job's two logs get a line each time a notification was due.

On Linux, a shell with no user session of its own (`su`, `sudo -u`, a cron job) cannot talk to your systemd. From there `--remove-job` removes the timer's files, fails, and prints the one command to run from your own login (`install --uninstall` of the profile that owns the timer prints it too); `--install-job` changes nothing while a systemd timer is there or may still be loaded after such a removal. The next `--remove-job` or `--install-job` from your own login stops the old timer too.

To see it work: `kit-bin/landing/auto-land --job-status` says whether the job file, the loaded job and its program are there. `kit-bin/landing/auto-land --dry-run` says what would merge and why a request waits. Two logs: `~/.local/state/agent-kit/auto-land.jsonl` (one line per request) and `~/.local/state/agent-kit/auto-land-job.log` (what the job printed). To stop it: `kit-bin/landing/auto-land --remove-job`.

### 7. Brain

`--brain DIR` appends `DIR/rules.local.md` to the rendered `AGENTS.md`, points sessions at `DIR/index.md`, merges `DIR/settings/claude/*.json`, links `DIR/skills/*/`, renders `DIR/agents/*.md` and sets `BRAIN_DIR` in `settings.json`. Clone the brain to the same path the settings fragments expect before you install, or edit the fragments first.

### 8. Project fragments

`--project NAME` merges `DIR/projects/NAME/settings/claude/*.json` and installs that project's hooks, for example a per-project deny list or a guard. The manifest remembers `--brain` and `--project`, so later runs need neither.

A fragment may hold an absolute path to a project checkout. A new username or a new folder layout makes that path wrong. Edit the fragment, then run install again.

### 9. Plugins, marketplaces and MCP servers

The kit does not install these. Re-add each one by hand and record it in your ownership notes.

```
claude plugin marketplace add OWNER/REPO
claude plugin install NAME@MARKETPLACE
claude mcp add --scope user NAME ...
```

Run them with `CLAUDE_CONFIG_DIR` set to the profile. Plugins and marketplaces land in `PROFILE/plugins/` and in `settings.json` (`enabledPlugins`, `extraKnownMarketplaces`). MCP servers land in `PROFILE/.claude.json` under `mcpServers`.

`.claude.json` can hold a plain-text key for an MCP server (an `env` value or an `Authorization` header). Never copy that file to a new machine. Re-add the server with a fresh key, and read only its key names when you inspect the file (`jq '.mcpServers | keys'`).

### 10. Doctor

```
kit/bin/doctor --profile ~/my-profile
```

Doctor checks that links resolve, hooks pass their tests, installed hashes match the manifest, the rendered `AGENTS.md` is current, and that the Keychain items listed in `secrets.txt` exist. It also reads every hook command and the status-line command in `settings.json` and warns for each absolute path in them that does not exist (the script and any path argument), which catches a hook or status line that still names the old home folder. Other settings values are never read.

Zero failures and no unexplained warnings mean the profile is sound.

## Ownership model

Every file in a profile has exactly one owner. The owner is the only thing that creates, changes or removes it. When two owners write the same file, one overwrites the other on the next run, and the loss shows up weeks later.

| Owner | What it owns | Recreated by |
|---|---|---|
| The kit | Everything in `PROFILE/.agent-kit/manifest.json`: skill links, agent files, the rendered `AGENTS.md` and `CLAUDE.md`, the `settings.json` entries it added, installed hooks | `install` or `update` |
| Your dotfiles or setup script | Shell aliases that set `CLAUDE_CONFIG_DIR`, tool integrations that add hooks or skills to a profile | the setup script |
| Claude Code | Runtime state: history, sessions, projects, caches, backups, plugin caches, `.claude.json`, settings it writes itself (`theme`, `model`, `enabledPlugins`) | Claude Code, on first use |
| You, by hand | Anything else: personal skills, a status line script, settings you edited, per-project memory | a copy, or writing it again |

### Find the owner of a file

1. Look in the profile's manifest. A `links`, `rendered`, `hooks` or `settings` entry names the kit as owner. `jq 'keys' PROFILE/.agent-kit/manifest.json` lists the sections.
2. A file that Claude Code writes while it runs (history, sessions, caches) belongs to Claude Code. It is not worth copying.
3. A file your setup script writes belongs to the script. Search the script for the file name.
4. A file nobody writes is yours. It is the one that disappears with the old machine, so give it a home in a repository or a backup.

### What breaks on a new machine

- **Absolute paths in `settings.json`.** Hook commands, the status line and guards name scripts by absolute path. The kit's own entries are rewritten by `install` or `update`. Entries from any other owner keep the old path until that owner rewrites them.
- **Per-project memory folders.** Claude Code keys them by the project's absolute path (`PROFILE/projects/<path with slashes as dashes>/memory`). A new username or a new project folder starts empty. Copy a folder across and rename it to the new key, or let it start over.
- **Keychain items.** They do not move with files. See step 4.
- **The brain and project checkouts.** Settings fragments may name them by absolute path (step 8).

### Table to fill in

Copy this table into your own private notes, one row per file or folder in each profile (top level), plus the machine-local files, backups and `.claude.json`. Keep Keychain items, plugins and MCP servers as separate lists by name, with the place each is configured.

| Path | Owner | How it is recreated on a new machine | Notes |
|---|---|---|---|
| | | | |

Fill it once, then update it when you add a tool that writes into a profile. A row with no owner is a finding: assign one before the old machine goes away.
