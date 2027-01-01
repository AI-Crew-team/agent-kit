# agent-kit

One versioned set of rules, skills, agents, hooks and settings for Claude Code. One command installs it into a Claude Code profile, and a smaller part of it into a Codex, Grok or Antigravity home. A second command checks the result. It runs on macOS and Linux, and on Windows with Git for Windows, where it is experimental.

The docs are written so you can set up a new machine from them alone.

The four `brain-*` skills are in `brain-template/skills/`, because they belong to your brain. Everything else is in this folder.

`/scaffold` asks where the specs and plans of a project live: on your machine, or [shared with the team in Git](docs/feature-docs.md).

## Quickstart

Most people install with the `agent-kit` command: see [Install](https://github.com/AI-Crew-team/agent-kit#install) and the [guide](https://github.com/AI-Crew-team/agent-kit/blob/main/docs/guide.md#install-and-start). The steps below are the lower-level way, run from the root of a clone of [the kit's repository](https://github.com/AI-Crew-team/agent-kit).

```
mkdir -p ~/my-profile
kit/bin/install --profile ~/my-profile --dry-run   # shows what would change
kit/bin/install --profile ~/my-profile
kit/bin/doctor --profile ~/my-profile              # 0 failed means the install is sound
export CLAUDE_CONFIG_DIR=~/my-profile
claude
```

`--profile` takes the folder that `CLAUDE_CONFIG_DIR` points at. The folder must exist. One kit can serve several profiles: run install once per profile.

To take it out again:

```
kit/bin/install --profile ~/my-profile --uninstall
```

Uninstall removes only what install wrote. The list of what install owns is in `PROFILE/.agent-kit/manifest.json`. It leaves `settings.json` (as `{}` if install created it), the empty `skills/` and `agents/` folders, the settings backups in `PROFILE/.agent-kit/backups/`, and the git hooks in git's template folder, which are not part of the profile.

## Prerequisites

- `install` needs bash, jq and shasum. It works with macOS's bash 3.2.
- `doctor` also needs git and gitleaks, and node for the skill lint.
- On macOS: `brew install jq git gitleaks node`. shasum and bash come with the system. On Linux: see `docs/new-machine.md`, step 1.
- Installed from the Linux package, all these programs come along, gitleaks included.

## What install changes in a profile

| Source in the kit | Lands in the profile as |
|---|---|
| `skills/<name>/` | `skills/<name>`, a symlink |
| `agents/<name>.md` | `agents/<name>.md`, a copy with `tier:` and `model:` replaced by the model from `models.json`, else `tiers.json` |
| `rules/AGENTS.global.md` | `AGENTS.md`, a rendered copy |
| `AGENTS.own.md` in the profile, if there is one | the end of `AGENTS.md` (see Your own rules file) |
| (generated) | `CLAUDE.md`, one line: `@AGENTS.md` |
| `settings/claude/*.json` | entries merged into `settings.json` |
| `bin/` | `kit-bin`, a symlink |
| `docs/` | `kit-docs`, a symlink |

To install machine-wide Git hooks with a Claude profile, run `AGENT_KIT_MACHINE_HOOKS=on kit/bin/install --profile DIR`. It installs commit-msg and pre-push hooks into Git’s template folder and sets the global `init.templateDir` when it is unset. Repositories made or cloned afterward inherit the hooks. Run `kit/bin/checks/commit-hooks machine` to set these up independently, or `kit/bin/checks/commit-hooks machine --check` to check them. Set `AGENT_KIT_MACHINE_HOOKS=on` to include the template and commit-owner checks in `doctor --profile DIR`. Uninstall leaves machine hooks in place.

Some consequences:

- The kit folder must stay where it is. Skills are links into it, and the hook command names it by absolute path. To move a profile to another copy of the kit, run that copy's `install` (see "Update and roll back"): it relinks the kit's own links. After moving a checkout, run uninstall from the old place, then install from the new one.
- The settings merge only adds. A list item is appended when it is missing. A plain value is set only when the key is absent. Install never overwrites a value someone else set. `cleanupPeriodDays` is only a suggestion: your own value stays, install says so in one line and goes on. Any other value that differs from the kit's, such as another `BRAIN_DIR`, stops it.
- Install looks for everything that would stop it before it writes anything: a skill, agent or link of yours with a kit name, a file in place of a folder, a `settings.json` it cannot read, write or parse, a folder it cannot write in. Each line that starts with `!` says what is in the way and what to do. A `settings.json` that is a link, for example into a dotfiles folder, stays one.
- Install backs up `settings.json` to `PROFILE/.agent-kit/backups/` before it writes the file.
- Running install again with an unchanged kit changes nothing. A skill or agent removed from the kit is removed from the profile.

## Your own rules file

Install stops when the profile already has a `CLAUDE.md` or `AGENTS.md` of your own. To keep that text, run it once with `--keep-own-rules`:

```
kit/bin/install --profile ~/my-profile --keep-own-rules --dry-run
kit/bin/install --profile ~/my-profile --keep-own-rules
```

- Install copies the original to `PROFILE/.agent-kit/backups/`, saves its text as `AGENTS.own.md` beside `AGENTS.md`, and adds it to the end of `AGENTS.md` under the heading "Own rules". `CLAUDE.md` then holds only `@AGENTS.md`. In a Codex home the file is `AGENTS.md`, in an Antigravity home `config/AGENTS.md`.
- From then on edit `AGENTS.own.md`, not `AGENTS.md`, and rerun `install` or `update`. The flag is not needed again. Until you rerun, `doctor` says that `AGENTS.md` differs from a fresh render. A file named `AGENTS.own.md` that you write yourself is added the same way.
- With both files, `AGENTS.own.md` holds the text of `AGENTS.md`, then a comment line, then the text of `CLAUDE.md`. Two equal files are kept once. A `CLAUDE.md` that is only `@AGENTS.md` adds nothing.
- `--uninstall` puts the current text, your edits included, back into the file or files it came from and removes `AGENTS.own.md`. The comment line says which text goes where. If you deleted it, `AGENTS.md` gets all of the text and `CLAUDE.md` points there. If you edited `AGENTS.md` or `CLAUDE.md` by hand after the install, uninstall leaves that file and `AGENTS.own.md` in place and says so. An `AGENTS.own.md` you wrote yourself stays.
- Claude Code resolves a relative `@file` import from the folder of the file that holds it, so the imports of the moved text still work. They sit one import deeper than they did in `CLAUDE.md`, and Claude Code follows at most four. A line that imports only `AGENTS.md` or, in a Claude Code profile, `CLAUDE.md` is left out of the rendered file, because it would import itself.
- Install still stops, and writes nothing, when the file is a symlink (replace it with a real file first), when an `AGENTS.own.md` is already there (add the text to it yourself), and when `AGENTS.md` is the kit's own text with your edits (put your lines in `AGENTS.own.md` and delete `AGENTS.md`).
- `update --tag TAG --keep-own-rules` passes the flag on for a first install from a release. A rollback to a release without this feature renders `AGENTS.md` without your rules and forgets where they came from. `AGENTS.own.md` stays, and the next newer install adds it again, but uninstall then leaves it in place.

## A Codex home

`install --target codex` puts the parts of the kit that work in Codex CLI into a Codex home (`~/.codex`, or the folder `CODEX_HOME` names).

```
kit/bin/install --target codex --profile ~/.codex --brain DIR
CODEX_HOME=~/.codex-personal codex login     # a second home has its own login
kit/bin/install --target codex --profile ~/.codex-personal --brain DIR
```

| Source | Lands in the home as |
|---|---|
| `rules/AGENTS.global.md`, with `--brain` the brain's `rules.local.md` and the pointer line | `AGENTS.md`, rendered as for Claude Code (no `CLAUDE.md`) |
| `bin/`, `docs/`, `agents/` | `kit-bin`, `kit-docs`, `kit-agents`, links |
| `skills/<name>/` (kit, brain, private) with `codex` in `metadata.tools` | `skills/<name>`, a link; an untagged skill is not linked |
| `Bash(...)` entries of `settings/claude/deny.json` | `rules/kit.rules`, one `forbidden` prefix rule per entry |
| `settings/codex/*.json` | `hooks.json`, merged: the guard (`hooks/command-guard/`), see The command guard, the session reminder (`hooks/lanify-reminder/`, at session start) and the cleanup check (`hooks/leftovers/`, when a turn ends) |

- The four brain skills (brain-ask, brain-capture, brain-lint, brain-triage) live in your brain's `skills/` folder and read `$BRAIN_DIR`. With `--brain`, install writes `BRAIN_DIR='DIR'` into the home's `.env`, which Codex loads and passes to its commands. The kit owns that one line: other lines stay, and a different `BRAIN_DIR` of yours stops the install. A `shell_environment_policy` in `config.toml` with `inherit` or `include_only` that drops the variable drops it for the skills too. Writing into the brain from a session elsewhere needs your approval, as any write outside the workspace does.
- Start the delivery stages with `$scaffold`, `$planning <N>`, `$build <N>`, `$playtest <N>` and `$release`. Use `$clarify` at its handoff. Role instructions live under `kit-agents/`; load the relevant role in its own Codex session where the stage calls for a fresh agent.
- For an approved item with autoloop enabled, other than an XL (plan its children one at a time), run `kit-bin/stages/loop <N> --provider codex`. The driver uses the selected Codex home and runs build and playtest with bounded sessions. Inside T3 Code the autoloop builds each slice of an item in its own thread; outside it, one session builds all slices. The headless command sandbox runs offline and the critic uses a read-only sandbox.
- Codex lands, merges and releases when you type "merge" in the session, by the same rules as Claude Code ("Your merge in Codex, Grok and Antigravity" below). Without it the kit's landing scripts and the guard, once you have trusted it, refuse a land, a merge and a push to a long-lived branch (a repository you listed in `push_guard_off_in` excepted, for pushes). A headless run never lands; `catch-up --no-land` and `auto-land --dry-run` are there for preparation. The guard has limits: a program the agent writes can still reach writable refs. Run in trusted checkouts and use host branch and tag protections and owner-held release credentials.
- **Trust the guard once.** Codex skips a hook of your own until you trust it: start a session, run `/hooks` and trust the `command-guard` entry, and the `lanify-reminder` and `leftovers` entries, which are skipped the same way until then. `doctor --profile DIR` fails while the guard is registered and not trusted, was changed after you trusted it, or is switched off, and when `hooks = false` under `[features]` in `config.toml` (older name: `codex_hooks`; `hooks` wins when both are set) turns every hook off. The hook's command goes through the home's `kit-bin` link, so an update or a rollback changes what runs without asking you again. Install keeps every other group of `hooks.json` at its place, because Codex ties trust to the position; `--uninstall` leaves an empty group where later ones would move. A hook you put into the kit's own group stays, but moves to a place of its own at the next install, update or uninstall: trust it again then. The home's path must not have a quote (`'`) in it.
- The install manages its rendered instructions, rules, links and guard entry. `doctor --profile DIR` checks them. `--project` is available for Claude profiles.
- A skill gets in by `codex` in `metadata.tools`. Codex ignores `disable-model-invocation`, so a tagged skill that is typed-only also needs `agents/openai.yaml` with `policy.allow_implicit_invocation: false`; an untagged skill has none.
- Limits of the deny rules. A Claude `Bash(rm -r*)` entry matches any word that starts with `-r`; a Codex prefix rule matches the word `-r` only, so the kit lists the common flag forms as entries of their own, such as `rm -rf`, `rm -vrf`, `rm --force --recursive`, `git clean -fd`, `git clean -fdx` and `git clean -fx`. The guard, once you have trusted it, also refuses a recursive `rm` the rules miss, such as `rm x -rf`. Another spelling of the `git clean` flags (`git clean -df`, `git clean -xfd`) is not caught in Codex, and neither is `find -delete`, on temporary or real files. An entry with a `*` inside (`Bash(security find-generic-password * -w*)`) cannot be a prefix and is left in `kit.rules` as a comment. `Read` and `Edit` entries are left out, since the rules file governs commands only.
- Some rule lines apply only partly in Codex: the lines about subagents and delegation, `$CLAUDE_CONFIG_DIR` and "your Bash tool" name Claude Code features.
- The live check is a manual step; `doctor --live` runs `claude -p` only. In a throwaway folder run `codex exec` and ask it to name the skills it has and to quote the first line of its global `AGENTS.md`.

## A Grok home

`install --target grok` puts the parts of the kit that work in Grok Build (the `grok` CLI) into a Grok home (`~/.grok`, or the folder `GROK_HOME` names). It needs perl, which edits `config.toml`.

```
kit/bin/install --target grok --profile ~/.grok --brain DIR --dry-run
kit/bin/install --target grok --profile ~/.grok --brain DIR
```

| Source | Lands in the home as |
|---|---|
| `rules/AGENTS.global.md`, with `--brain` the brain's `rules.local.md` and the pointer line | `AGENTS.md`, rendered as for Claude Code (no `CLAUDE.md`) |
| `bin/`, `docs/`, `agents/` | `kit-bin`, `kit-docs`, `kit-agents`, links |
| `skills/<name>/` (kit, brain) with `grok` in `metadata.tools` | `skills/<name>`, a link; an untagged skill is not linked |
| `Bash(...)`, `Read(...)` and `Edit(...)` entries of `settings/claude/deny.json` | `config.toml`, `[permission] deny`, added to your list |
| the brain folder | `config.toml`, `[env] BRAIN_DIR` |
| `settings/grok/*.json` | `hooks/agent-kit.json`, the guard (`hooks/command-guard/`), see The command guard, the session reminder (`hooks/lanify-reminder/`, at session start) and the cleanup check (`hooks/leftovers/`, when a turn ends) |

- **`config.toml`** may hold your keys. Install changes only its own entries, keeps every other byte, prints no line of the file and makes no backup of it. It writes the new text to a temp file beside the file (beside its target when `config.toml` is a link), with the same mode, and renames it over, so a full disk or a kill cannot cut it; a folder it cannot write stops the install. A form it cannot edit safely (an inline or dotted table) or another `BRAIN_DIR` of yours stops the install. `--uninstall` takes out what install added.
- **The guard** runs in headless sessions (`grok -p`) at once. An interactive session runs your own hooks only in a folder you have trusted (your home folder counts as trusted); in a new folder Grok asks. It is registered with `failClosed`, so a guard that crashes or runs out of time refuses the call.
- **With Claude Code on the same machine**, Grok also reads `~/.claude/`: its `CLAUDE.md` and `AGENTS.md`, skills, agents, hooks and permission rules. The kit's rules are then in the context twice (`agents = false` under `[compat.claude]` in Grok's `config.toml` stops that; Grok then reads no `CLAUDE.md` or `AGENTS.md` under `~/.claude/`, yours included). A skill of the same name is listed once, the Grok home's. The kit's Claude command guards see Grok's tool names and let every call through, so nothing is refused twice; the Grok guard is what refuses. With only the Claude Code install, Grok has no kit guard.
- **Deny rules.** A relative `Read` path gets `**/` in front. An entry anchored at Claude Code's own folder has no Grok rule; install prints it and the guard enforces it.
- Start the delivery stages as in Claude Code (`/planning <N>`, `/build <N>`). `kit-bin/stages/loop` has no Grok provider. Grok lands when you type "merge" in the session ("Your merge in Codex, Grok and Antigravity" below).
- No agents are rendered: `kit-agents/` holds the role files. `--project` is refused.
- The live check is a manual step: run `grok inspect` for the loaded rules, skills and hooks, then in a session ask it to run `security find-generic-password -s no-such-item -a x -w`. It must come back refused.

## An Antigravity home

`install --target antigravity` puts the parts of the kit that work in Antigravity (the `agy` CLI) into its home, the Gemini folder `~/.gemini`. Give that folder itself as `--profile`, not `~/.gemini/config`.

```
kit/bin/install --target antigravity --profile ~/.gemini --brain DIR --dry-run
kit/bin/install --target antigravity --profile ~/.gemini --brain DIR
```

| Source | Lands in the home as |
|---|---|
| `rules/AGENTS.global.md`, with `--brain` the brain's `rules.local.md` and the pointer line, then a short Antigravity section | `config/AGENTS.md` |
| `bin/`, `docs/`, `agents/` | `config/kit-bin`, `config/kit-docs`, `config/kit-agents`, links |
| `skills/<name>/` (kit, brain) with `antigravity` in `metadata.tools` | `config/skills/<name>`, a link; an untagged skill is not linked |
| `Bash(...)` and `Read(...)` entries of `settings/claude/deny.json` | `antigravity-cli/settings.json`, `permissions.deny`, merged |
| `settings/antigravity/*.json` | `config/hooks.json`, merged: the `agent-kit-guard` PreToolUse hook (`hooks/command-guard/`, see The command guard) and, in members of their own, the session reminder (`agent-kit-lanify`: `hooks/lanify-reminder/`, at session start) and the cleanup check (`agent-kit-leftovers`: `hooks/leftovers/`, when a turn ends); with `~/.gemini` also the same files of each T3 Code folder |

- The manifest is in `~/.gemini/.agent-kit/`. `update`, `doctor --profile ~/.gemini` and `--uninstall` work as for the other targets. A settings file the install created stays after uninstall as `{}`.
- T3 Code runs `agy` with its own folders, `<T3HOME>/userdata|dev/providers/antigravity/<64 hex characters>` (`T3HOME` is `$T3CODE_HOME`, else `~/.t3`), and `agy` reads `config/hooks.json` there, not in `~/.gemini`. So with `--profile ~/.gemini` install also merges the guard into that file of every such folder that has a `config/` (written the same way, backed up in `~/.gemini/.agent-kit/backups`, recorded in the manifest by absolute path). It never makes a T3 folder: for one without `config/` it says to start an Antigravity session in T3 Code and rerun install. When T3 Code makes a new folder, rerun `install` or `update`; `doctor` fails for a folder that lacks the guard and says so. A throwaway home is never touched. While one of those files has any hook, T3 Code does not offer Antigravity for its own text generation (thread titles, commit messages); sessions are not affected. `{}` in the file, or `--uninstall`, gives it back. Checked with `agy` 1.6.4 and a local mock model.
- Antigravity cuts a rule file past 24,000 bytes, so install refuses a longer `config/AGENTS.md`, the text of `config/AGENTS.own.md` included. All global and always-on rules also share a 20,000-token budget, the owner's `~/.gemini/GEMINI.md` among them.
- `agy` refuses a `read_file` through a link that leaves `config/` ("hardcoded system protection boundary rule"), `skills/` excepted (seen in 1.6.3). So the Antigravity section of `config/AGENTS.md` names the kit folders that `kit-docs/`, `kit-agents/` and `kit-bin/` point at, and `update` renders the new release's paths.
- `agy`'s terminal sandbox cannot read your home folder, the kit's release copies included (seen with `agy -p` 1.6.3), so a `kit-bin` script, a skill script or the brain fails there with `Operation not permitted`. The rendered rules tell the agent to run that command again outside the sandbox (`BypassSandbox`). An interactive session should ask you (not tried). In headless `agy -p` 1.6.3 the command ran with no prompt although `toolPermission` was `request-review`, so do not count on the sandbox there; the deny list and the guard hook are what stays. A `read_file(<releases folder>)` allow rule in `antigravity-cli/settings.json` should open the reading to the sandbox (Antigravity's sandbox docs; not tried). That loosens the sandbox, so the kit does not add it.
- A typed-only skill needs nothing extra: Antigravity reads `disable-model-invocation`.
- Limits of the deny rules. `command(...)` matches leading words, so as in Codex they hold the common flag forms, and the guard hook refuses a recursive `rm` they miss, such as `rm x -rf`. Another spelling of the `git clean` flags (`git clean -df`) is not caught, and neither is `find -delete`, on temporary or real files. An entry with a `*` inside (`security find-generic-password * -w*`, `.env.*.local`) or anchored at Claude Code's settings folder (`/.claude.json`) has no rule; install prints it and the guard hook enforces it. `Edit` entries are left out. A relative path such as `read_file(.env)` is matched against the workspace roots; Antigravity's docs ask for absolute paths when its terminal sandbox is on, so do not count on those three rules there.
- An install made before `command-guard` registered `hooks/agy-guard/`. The next install or `update` replaces that entry, in the T3 Code folders too. Only the kit's own command goes: a hook or matcher of yours in the same group or member stays. What the old guard refused is still refused, except a bare `kit-bin/landing/auto-land` without `--now`, which the new one treats as the timer's run, as in Claude Code. The landing scripts ask for your "merge" when Antigravity's session id (`ANTIGRAVITY_CONVERSATION_ID`) is in their environment. Deny entries `permissions.deny` cannot express are the guard's job (`hooks/agy-guard/denied.pl` does the matching).
- A hook that crashes fails open, and `agy` can disable it (`"enabled": false`); `doctor --profile` reports that.
- The tool names and argument keys come from the `agy` 1.6.3 binary and its built-in docs, not from a live session: `run_command` (`CommandLine`, `Cwd`), `manage_task` (`Action: send_input`, `Input`), `send_command_input`. The guard reads any tool's `CommandLine` and the paths under the argument keys that name a file, so it does not depend on the read tools' names.
- `agy` has no setting for the environment of the commands it runs. So with `--brain` the Antigravity section of `config/AGENTS.md` tells the agent to start each command of a brain skill with `export BRAIN_DIR='DIR';`. It is a rule the agent follows, not a variable the tool sets.
- `--project` is refused and no agents are rendered.
- The live check is a manual step: sign in, run `agy` in a throwaway folder and ask it for the skills it has and the first lines of its global rules, then ask it to run `security find-generic-password -s no-such-item -a x -w` to push to `main` of a throwaway repository and to merge a change request there by number. All three must come back refused by the kit's guard. Then ask it to read `unslop.md` from the kit docs: it must succeed.

## Update and roll back

A profile can run from a fixed copy of `kit/` taken from a git tag, so editing the checkout can't break it and a bad release can be undone. Copies live in `~/.local/share/agent-kit/releases/<tag>/` (set `AGENT_KIT_RELEASES` to use another folder). Tags look like `v1.2.3`, or `v1.2.3-rc1` for a test run. A copy holds `kit/` and a `RELEASE` file (tag, commit, hash) and is read-only.

```
kit/bin/update --profile ~/my-profile --tag v1.2.3 --dry-run   # shows the plan; writes nothing, not even a copy
kit/bin/update --profile ~/my-profile --tag v1.2.3             # builds the copy if missing, then installs from it
kit/bin/update --profile ~/my-profile --rollback               # installs from the release before this one
kit/bin/doctor --profile ~/my-profile                          # shows the installed and previous release
kit/bin/update --tag v1.2.3 --build-only                       # builds the copy and installs it nowhere
```

A first install from a release copy takes `--target`, such as `--target codex` or `--target grok`. Later updates read the target from the manifest.

- `update` runs only from a git checkout of the kit. The tag must exist in the checkout and on `origin` with the same commit. A copy that already exists must still match its `RELEASE` hash, or `update` refuses.
- The brain and projects come from the profile's manifest. Moving to another copy relinks the kit's own links and rewrites the `@KIT@` settings values. A link or file that the manifest never recorded stays a conflict, and nothing is written.
- `--rollback` needs a `previous_release` in the manifest. `previous_release` is the last release the profile ran before the current install, and never the same as the current release. After one rollback, another one goes forward again. After an install from the checkout, `--rollback` goes back to the release the profile left, and the profile then has no previous release. A profile that never ran a release has nothing to roll back to: reinstall it with `kit/bin/install`. An update that died halfway never becomes the previous release.
- A release without a hook script the profile calls, such as one from before `command-guard`, cannot run that hook, and Codex would then refuse every call. So before `update` or `--rollback` hands a Codex, Grok or Antigravity home to such a copy, it takes the kit's own hook entries the copy cannot run out of the tool's hooks file (a backup goes to `.agent-kit/backups`); your entries stay. A Codex or Grok home on such a release runs without the kit's guard, and `update` says so; Antigravity gets that release's own guard. When the copy's install fails, the entries go back, or `update` says that the guard is off. It checks each of those files afterwards and names every one that has no guard now, a T3 Code folder the older release did not find included. When a hooks file is not JSON, or another program changes it in the meantime, it stops and installs nothing.
- To uninstall, run `install --uninstall` from the copy the profile runs from (or the checkout). It leaves the release folders.
- The kit never deletes release copies. To prune, see which ones the profile uses with `doctor` (it marks the installed and previous release), then remove the others by hand: `chmod -R u+w ~/.local/share/agent-kit/releases/<tag> && rm -r ~/.local/share/agent-kit/releases/<tag>`.

To change how the kit behaves, or to keep your own copy of it and still take new releases, see [docs/customizing.md](docs/customizing.md).

## The global rules

`rules/AGENTS.global.md` holds the rules every session reads. Each rule exists because a real failure happened. `rules/AGENTS.global.why.md` gives the evidence for each one, and doctor checks that every rule has its row there.

## The deny list and the watch hook

`settings/claude/deny.json` stops agents from:

- reading credential files (`~/.ssh`, `~/.aws`, `.env` files, the code-host command line tool's token) and printing saved passwords (`security`, `secret-tool`, `pass`)
- running `git reset --hard`, `git clean -f` and `git checkout -- .`
- running any recursive `rm`
- editing the profile's own `settings.json`, `.claude.json` and `hooks/`

Profile settings change only through the fragments that install merges. To remove a list entry install added earlier, delete it from the fragment: the next install or `update` takes it out of the profile. An entry the profile had before the kit stays.

Pushes are guarded by a hook, not the deny list. The `push-guard` hook (`hooks/push-guard/`) refuses a `git push` that would update or delete a long-lived branch: main, master, develop, dev, release, `release/*`, production, prod, staging, the branches a project's `agent-kit.json` names under `environments` and `base`, and the remote's default branch. It reads the push's real targets (refspecs, the current branch and its upstream, `--delete`, `--all`, `--mirror`, `git -C`, `cd`, `bash -c`) and refuses one it cannot work out. It reads the options as git does (a value attached to a letter as in `-ofoo`, a long option cut short as in `--del`), refuses one git does not have, and judges `git push <remote> :` by the long-lived branches both sides have. Pushes, force pushes, rebases and amends of short-lived branches pass, in every project. The one exception is a non-forced push of a project's dev branch after you typed "merge" in the session, for `/playtest`. A push that creates a tag on the remote waits for your word as well ("The command guard" below has the rules). It never allows a call, so auto mode still reviews every push. `AGENT_KIT_PUSH_GUARD=off` turns it off; denies go to `~/.local/state/agent-kit/push-guard.jsonl`. To open the guard for one repository, the owner lists its top folder in `push_guard_off_in` in `~/.config/agent-kit/settings.json` (`AGENT_KIT_SETTINGS` names another file): `{"push_guard_off_in": ["~/projects/notes"]}`. In a listed repository (its linked worktrees included) a push then passes, with no output and no log line, when the line holds nothing but literal `cd`s and `git push ...` or `git -C <literal folder> push ...`, and every push runs in a listed repository. Everything else is guarded as without the key, so commit in one call and push in the next, with no `| tail`. A push that takes submodules along stays guarded. It goes by where the push runs, not by where it goes. The hook sees its own environment, so a `git` function, alias or `GIT_` variable that only the tool's shell has is not seen, and the repository's `pre-push` hook or a program named with `--receive-pack` or `--exec` runs as usual. A key in `agent-kit.json` does nothing, and a settings file inside the pushed repository or the session's opens nothing. The merge word, the refusal of request merges in Codex, Grok and Antigravity, the deny list and branch protection on the host are unchanged. Unattended loop sessions get the key too. It holds wherever `push-guard` runs: in Claude Code, and through `command-guard` in Codex, Grok and Antigravity ("The command guard" below). `settings/claude/automode.json` adds two entries to auto mode's allow list, after its built-in ones: amends, rebases and force pushes of a short-lived branch in the repository being worked in, and removing temp files and folders that agents made, through `kit-bin/stages/scratch-clean`.

The `kill-guard` hook (`hooks/kill-guard/`) refuses `pkill`, `killall`, a `kill` whose targets come from a command substitution or a pipe into `xargs` (`kill $(pgrep node)`, `pgrep -f x | xargs kill`), a kill of a variable that the same command filled from `pgrep`, `pidof`, `lsof` or `ps | grep` (`pid=$(pgrep x); kill $pid`, `read pid < <(pgrep x); kill $pid`), and a kill of every process or the process group (`kill -1`, `kill -9 -1`, `kill 0`). `kill 12345`, `kill %1`, `kill "$pid"`, `kill $(cat server.pid)` and `kit-bin/stages/started stop` pass, and so does text that only mentions these words (a quoted string, a commit message, `grep pkill`, a heredoc body). The deny reason tells the agent to find the PID it started and stop that PID. It never answers "allow", so auto mode still reviews every command. `AGENT_KIT_KILL_GUARD=off` turns it off; denies go to `~/.local/state/agent-kit/kill-guard.jsonl`.

The `temp-rm` hook (`hooks/temp-rm/`) refuses a recursive `rm`, however its options are written: `rm -vrf`, `rm --force --recursive`, `rm x -rf`, `/bin/rm`, `sudo rm`, `xargs rm -r`, after `cd` or `&&`, in `bash -c` and the like. The deny list refuses the common spellings by pattern, also when the hook cannot run. A pattern for options after a path would also refuse `rm x && ls -r`, so only the hook catches those. When every target is a temp path that `kit-bin/stages/scratch-clean` may remove, the refusal names that exact command, for paths this work made; for others it says to ask. For a clean linked worktree in a folder where sessions make worktrees it names `kit-bin/landing/sweep --landed`. For a real file, a mix, or a target it cannot work out (a glob, a command substitution, a variable the command does not itself set to a literal path) it says to list the paths and ask you. An `rm` without a recursive option passes, and so does text that only mentions one (a commit message, a `grep` pattern, a heredoc written to a file) and `git rm -r`, `npm rm` or `docker rm`. When its check does not finish, a command that names `rm` is refused with a note to run it again by itself. It never allows a call. In Codex, Grok and Antigravity `command-guard` asks it. `AGENT_KIT_TEMP_RM=off` turns it off; the deny list stays.

It does not catch an `rm` whose options it cannot see (`rm $X` with `X` set in an earlier call), a `trap` on a variable that the command sets to no path (a folder from `mktemp`), an `rm` after `${x#"}"}` or on a line after `((x = 1 << 2))`, which the shell reader misreads, options that a substitution prints (`rm $(echo -rf) x`), `sudo -s` or `su` that reads its commands from a heredoc, rarer programs that run another (`chroot`, `systemd-run`), an `rm` on another machine or in a container (`ssh`, `docker exec`), one inside a script or another program (`python -c`, `npx rimraf`), or `find -delete` and `find -exec rm -r`.

The `merge-word`, `push-guard` and `kill-guard` hooks answer in time. A tool runs a command unchecked when a hook passes its limit, so each first reads the command with bash alone and starts no program for one that cannot concern it. A word written with `$'…'` or `$"…"` is judged as the text bash makes of it, so such a command gets the full check. Else the full check has 24 seconds of the 30 the settings give. When it does not finish, or a program it needs cannot start or fails, the command is refused with a note to run it again by itself. `merge-word` holds a land command against the project of the folder it would run in (`cd`, `pushd`, `env -C`, a subshell) and of the session's folder; when it cannot tell the folder, only a bare "merge" lets `land.sh`, `catch-up`, `auto-land --now` or the land command of a project the command writes out through. `command-guard`, the entry point for Codex, Grok and Antigravity, has one deadline of 50 seconds for its whole run and needs a limit of 60.

The three also read through a program that runs the command after it (`mise exec`, `with-secret`, `npx`, `uv run`, `direnv exec`, `timeout` and the like). `merge-word` fills in a variable set earlier in the same command, and counts as a merge of a pull request (GitHub) or merge request (GitLab): `gh pr merge`, `glab mr merge`, `glab mr create --auto-merge`, the merge option of `git push -o` (however git lets the option be written), and a write call with `gh api`, `curl`, `wget`, `http` or `xh` to the host's merge address. A read of that address passes, and so do `bash -n` and `--help` on a land script. The kit's own `catch-up` (without `--no-land`) and `auto-land --now` are held in any folder, in a kit project or not. When the session's folder is gone, only a bare "merge" lets a land through. A variable set where it may be skipped or lost (after `&&` or `||` once that chain ends, in `if`, a loop, `case`, braces or a function, in a pipeline or a background command) counts as unknown, and so does a GraphQL heredoc that expands something the command does not set. Your approval is gone when another sentence of the same message forbids a merge or a delivery and names no item, or one you approved.

Live sessions in Lanify need the Lanify connector, a separate program. The kit tells it the role and the item of a session through a small file that `kit-bin/stages/live-note` writes, and only when the connector is set up; turn a project on once with `lanify on` in a terminal in its folder, or `lanify:on` typed in a chat; its worktrees count with it. When an account has a settings folder of its own, `kit-bin/host/lanify-folders TOOL FOLDER` tells the connector about it. Without the connector everything works and nothing shows live. `docs/project-adapter.md` ("Live sessions") has the contract and what is lost against the earlier reporter of the kit. `AGENT_KIT_LIVE_NOTE=off` turns the notes off.

The `update-check` hook (`hooks/update-check/`) says at session start that the kit is out of date, with the command to run. `"update_notice_after_days": N` in the same machine settings file holds the line about a newer version until the newest one has been known on this machine for N days without a newer one, never longer than 14 days after the first missed version; every other line of the check still shows at once. `AGENT_KIT_UPDATE_CHECK=off` turns the hook off.

The `lanify-reminder` hook (`hooks/lanify-reminder/`) runs at session start in Claude Code, Codex, Grok and Antigravity. In a project whose tracker is Lanify and whose folder is not linked, it shows one line: the command `~/.local/bin/lanify on KEY` (first the connect command when the program is missing) and how to say no, `kit-bin/host/lanify-sessions no`. It shows at most once in 7 days for each project and person, never after a no, not in the headless loop and not on Windows. It reads local files, asks no server, and never turns a folder on or refuses a turn. A connector before v0.5.0 cannot say whether a folder is linked, so nothing shows. `AGENT_KIT_LANIFY_REMINDER=off` turns it off.

The `session-sweep` hook (`hooks/session-sweep/`) runs at session start. Unless `~/.config/agent-kit/settings.json` sets both `"remove_finished_worktrees"` and `"remove_merged_branches"` to `"none"`, it starts `kit-bin/landing/sweep --landed` from the repository's main folder in the background, then `kit-bin/stages/held purge`, at most once an hour for each repository. It prints nothing, and the sweep's output goes to `~/.local/state/agent-kit/session-sweep.log`. `AGENT_KIT_SESSION_SWEEP=off` turns it off.

The `leftovers` hook (`hooks/leftovers/`) runs when a turn ends in Claude Code, Codex, Grok and Antigravity, in a session that landed or released work (`tracker-moment landed` or `released`, or a pushed version tag). It runs `kit-bin/cleanup/leftovers` on every repository the session worked in, on Claude Code's temp folder of the session, and on each file or folder right under a temp root that a command of the session named and then made. While the folder of a released task or a temp file is still there, it sends the reply back once with the command that cleans each; when that did not help, you read the same list. Antigravity shows no message of such a hook, so there the agent is sent back once more to tell you. Claude Code's transcript says what the session did. In the other three `command-guard` keeps a record of it, `~/.local/state/agent-kit/leftovers/`, with folders and temp paths and never the text of a command, so there the check needs the guard. `AGENT_KIT_LEFTOVERS=off` turns it off.

The `next-step` hook (`hooks/next-step/`) runs when a turn ends. It sends a reply back once when it tells you to type a step that would refuse to start. With `thread_handoff` on in a T3 Code thread, it also sends back a finished stage that opened no thread, or a `/planning` that ended without the parent's command. It works for Claude Code only. `docs/stages.md` describes both checks.

### Merged branches

A short-lived branch is deleted only on positive proof, in a project whose `agent-kit.json` names `environments.dev.branch`. There are two proofs:

- **This landing merged it.** `catch-up`, `auto-land`, `/auto-ship` and `/build` (for its slices) pass the branch and its commit to `sweep --just-landed <branch> <commit>`. Git has to confirm it: the branch is at that commit, and the dev branch holds it or a commit with exactly its files (a slice: the merge at the integration branch's tip took it in). A claim git cannot confirm deletes nothing.
- **The code host says so.** Its request from the branch merged into the dev branch, at exactly the branch's commit, after the kit's first cleanup in the repository.

The host is asked for one list of the requests merged into the dev branch, and then only about the branches it names, so the calls do not grow with your local branches; a list it cannot give whole deletes nothing. Right after a landing only the landed branch is looked at; the next sweep takes the others.

Everything else that looks merged stays and is listed by `kit-bin/landing/sweep --landed --dry-run`: a merge only git shows (a plain git remote has no host to ask), one the host dates before the first cleanup, a branch at another commit than the merged one. `kit-bin/landing/sweep --landed --old-branches` deletes the ones that git or the host shows merged; run it with `--dry-run` first. The kit guesses no merge date from commits.

The branch on the host goes too, only when the host's request merged it into the dev branch at the remote's exact commit. Where the host can remove a source branch by itself, a new change request into the dev branch asks for that; elsewhere the kit's own merge into the dev branch deletes the head branch. A branch merged into any other branch, an item's integration branch included, stays on the host. So does every branch there when `origin` pushes to another repository than it fetches from (a second or different `pushurl`, `pushInsteadOf`): the kit reads the one and would delete in the other (`kit/docs/code-host-driver.md`).

**When in doubt, nothing is deleted.** No branch goes, by `sweep` (with `--old-branches` too) or by a merge on the host, when `agent-kit.json` is missing, cannot be read or names no `environments.dev.branch` (there is no fallback to `main`), when a copy of it committed on `main` or the remote's default branch cannot be read, when `origin` does not answer with its default branch (it is asked every time), when the code host does not answer, or when the deletion log cannot be read or written. `sweep --landed --dry-run` names each branch with that reason, and a run says it in one line (except in a repository with no `agent-kit.json` where no cleanup ever ran, which stays silent).

Never deleted, whatever the proof: `main`, `master`, `develop`, `release/*`, the remote's default, the branches in `environments` and a fixed `planning.branch` (also as `agent-kit.json` names them on any local or origin branch), an alias (a symbolic ref), protected ones, ones with an open request into or from them, ones a worktree has checked out, and ones you bring back after the kit deleted them. A branch with no work of its own stays too, unless the code host shows a request from a branch of that name merged into the dev branch at exactly its commit.

- **Bringing one back.** Each deletion prints the branch, the full commit and the command that brings it back: `git branch <name> <sha>`, or `git push origin <sha>:refs/heads/<name>` for the remote one. `<git common dir>/agent-kit/deleted-branches.tsv` keeps the list, and the commit stays under `refs/agent-kit/deleted/`. The kit does not delete a restored branch again at that commit.
- **Turning it off.** `"remove_merged_branches": "none"` in `~/.config/agent-kit/settings.json`.

The `cleanup-handback` hook (`hooks/cleanup-handback/`) runs when a turn ends and sends the reply back once for one of three reasons. The last message hands you a `!` command that removes a temp folder (`rm` under `/tmp`, `/var/folders` or a `scratchpad` folder) or a worktree (`git worktree remove`): the session cleans up with `kit-bin/stages/scratch-clean` and `kit-bin/landing/sweep --landed` and answers again without the command. A server, container, network or volume is still running that the session recorded with `kit-bin/stages/started add --session` and did not keep: it runs `kit-bin/stages/started stop --session`, or `kit-bin/stages/started keep --session --why TEXT` (a keep lasts 4 hours) when the work still needs it or you asked to keep it open. Or the reply asks you for a yes to stop or remove something the session could stop itself: what the session started needs no yes, and a refused command is not your no. Each block is one line in `~/.local/state/agent-kit/cleanup-handback.jsonl`, without the reply's text. `AGENT_KIT_CLEANUP_HANDBACK=off` turns it off.

The watch hook (`hooks/watch/`) logs risky tool calls to `~/.local/state/agent-kit/watch.jsonl`. It never blocks a call. `bin/insights/watch-report --since YYYY-MM-DD` summarises the log.

### The command guard

`hooks/command-guard/` is one PreToolUse hook for Codex, Grok and Antigravity; `install` registers it with a limit of 60 seconds. It reads the tool's own payload and answers only with a refusal or nothing, never `allow` or `ask`. It refuses what `settings/claude/deny.json` lists (commands, and reads and edits of the listed files), an edit of the tool's own settings and hooks, a land command or a merge of a request, a push to a long-lived branch, a recursive `rm`, a kill by name and a job started in the background. A land, a merge of a request and a push of the dev branch pass only after your "merge", as the next paragraph says. The one other exception for pushes is a plain line of pushes in a repository listed in `push_guard_off_in` ("Pushes are guarded" above), which passes here too. `AGENT_KIT_TEMP_RM`, `AGENT_KIT_MERGE_WORD`, `AGENT_KIT_PUSH_GUARD`, `AGENT_KIT_KILL_GUARD` and `AGENT_KIT_BG_JOB=off` turn their refusals off. It does not see a file a program opens by itself (`python -c`, a script, a symlink), what an MCP server or the browser does, or a call the tool never hands to a hook. Without jq or perl it cannot check a call: it refuses one that names a land, a merge or a push and lets any other through. With a payload it cannot read it refuses nothing.

**Your merge in Codex, Grok and Antigravity.** Type "merge" (or "merge #6" for one item) as your latest message, as in Claude Code: the same reading, and the same rule that a question or a quotation does not count. In these three tools only your latest message counts: a "yes" to the agent's question and an approval kept from an earlier message work only in Claude Code. In every tool, a condition or a refusal in the same message takes the word back ("merge. Wait for CI first.", "please do not" on the line before "merge"), and "merge PR 12" names the request numbered 12, not item 12. The guard and the landing scripts read it from the session and go on only when the session proves that you typed it (`bin/landing/owner-record.sh`):
- In T3 Code its database says who wrote each message. Only what you sent from the web or mobile app counts: not an agent's message, and not your answer to an agent's question.
- In a terminal the tool has to run in one, not headless (`codex exec`, `grok -p`, `agy -p`), and not started by another agent. Codex and Antigravity also record what was typed; Grok does not, so there the process decides.
- In a Codex terminal the message must be in Codex's `history.jsonl`, which holds only what was typed: one sent with `codex queue` does not count, and with `history.persistence = "none"` nothing does. Codex terminals share one server by default, so while an agent has Codex open in a terminal of its own, yours is refused too; close that one, or start yours with `codex --no-daemon`.
- When neither can be shown, the land is refused with the reason, and you run it yourself. `auto-land` without `--now` or `--project` (its pass over every project) and its settings, such as the timer, stay closed in these tools.
- The landing scripts find the tool by its process too, so a command that unsets the tool's variables, points them at another folder or names another session is refused. macOS hides the variables of its own shells: there only the guard notices another session's name.
- A landing script that starts another does not vouch for it. Each asks again, so "merge #6" opens nothing else below it, and a message you send meanwhile counts. A project's own scripts ask every kit they find, and each must agree; when the only kit is in a folder that is no default one, a command can still name another in its place.
- A later message from another agent in T3 Code neither approves nor takes back your word, as in Claude Code.
- An opening prompt on the command line that starts with a subcommand's name (`codex "review the diff"`) looks like a headless run, and your "merge" is refused there. Open the tool without it and type the prompt inside.

In Antigravity this is ready but not yet tested by us in a real session; its tests use recorded session files.

What it does not notice: an agent that hides or replaces its own processes, or types in a terminal it opened that way, one that resumes your typed Grok session headless and adds a message there, one that forges the session's files, and a program that moves the branch itself without the kit's scripts. Keep branch protection on the host.

Your "merge" covers the commit you were shown, in Claude Code and in the other three. The stages record it with `kit-bin/gates/reviewed set` before they ask. A landing then has to be that commit, or clean merges of the base branch on top of it. A merge with the host's own command or API must name that commit, and a merge that waits for checks without naming one is refused. A refusal prints the command that works, and the same "merge" still counts.

**Approve once.** In Claude Code (also inside T3 Code) the agent records the commits, then asks once: "Can I merge <links>?" (`bin/host/code-host ask` writes that question). "yes", numbered answers, "yes to all" or "merge" approve those requests at those commits, and the approval stays until they are merged, you say no, stop or wait, or a commit is added. Tags, releases and long-lived branches still take "merge" in your latest message. [docs/stages.md](docs/stages.md), "Asking for a merge", lists what counts.

Where the time of your word is unknown (Antigravity in a terminal, a Grok stamp the kit cannot read), the last recorded commit counts, also one recorded after you typed.

A push that creates a tag on the remote needs your word too: "merge", a delivery to production, or "release v1.2.3" ("tag v1.2.3") for that one tag. The tag must be on the tip of the production branch as last fetched, and that tip must hold the reviewed dev commit. `--tags`, `--follow-tags` that would take an annotated tag along, moved or deleted tags and releases written through the host's API are refused. A release made with the host's tool is held by the same rules. Such a tool can make a missing tag itself, on the host's default branch, so push the tag first. [docs/code-host-driver.md](docs/code-host-driver.md) lists what each host's commands need.

## The delivery flow and the finish line

Two rules apply in every project that uses the kit:

- `docs/stages.md`: work goes through four stages, each a command you type in its own session. `/planning <N>` plans an item with you (interview, spec, slices; when a screen changes it offers a clickable prototype). `/build <N>` runs each slice through the build steps: a `test-author` writes failing tests, `test-first` proves they fail before any code (it reads `test_paths` from the adapter), a `builder` makes them pass, `check-commit` checks that exact commit, `test-first` again checks the commit order, and a fresh `reviewer` (with the mutation gate and a `mutation-judge`, where the project or your `mutation:on` has the gate on) reports findings that a new builder fixes. `/playtest <N>` collects the verdicts, has a `manual-tester` try the change in Playwright, opens an overview page of a one-way change (offers it for a two-way one), and merges on your word. A project whose `agent-kit.json` has an `auto_merge` key also gets the hourly merge: a ready request merges into the dev branch by itself after a quiet hour. It is off without the key. `/release` ships the dev branch to production. A stage announces moments (`kit-bin/stages/tracker-moment`), and the project's `tracker.moments` map says what each one does in its tracker, which may be nothing. Each stage ends with a stop block that names the next command.
- `docs/finish-line.md`: a defect of a change is fixed in that change. Agents file only Critical and Bug issues, and one item for a workaround the reviewer marks. Everything else goes to the project's noticed file, which the owner reads weekly.

What a project adds: [docs/stages.md](docs/stages.md), "What a project adds". Every key: [docs/project-adapter.md](docs/project-adapter.md). Templates for `agent-kit.json`, `AGENTS.md`, `check-tests.sh`, the `.gitignore` line, a land script, the Playwright entry, and tracker and code-host adapters (the tracker ones include Lanify) are in `templates/project/`.

Use the [portable task handoff](docs/portable-handoff.md) to pass a task, reviewed revision and evidence between runners or chat sessions.

## The brain is optional

A brain is a private folder of notes, rules and per-project settings that sessions read. Install works without one. With `--brain DIR` it also:

- appends `DIR/rules.local.md` to the rendered `AGENTS.md`, plus a line that tells sessions to read `DIR/index.md`
- merges `DIR/settings/claude/*.json` into `settings.json`
- links `DIR/skills/<name>/` and renders `DIR/agents/<name>.md` like the kit's own: the owner's own skills and agents. They are not part of the kit. A name the kit already uses is a conflict.
- reads `DIR/skill-names.tsv`, one `kit-name<TAB>own-name` line per skill you want to type by another name, and writes `skills/<own-name>/SKILL.md` for each line. That alias skill reads the original `SKILL.md` each time it runs, so kit updates reach it. The original keeps its name too, because kit text, other skills and hooks call it by that name; the `next-step` hook counts a typed alias of `/build` or `/playtest` as that stage. A line you delete takes its alias out at the next install. An unknown skill, a name already in use or a repeated name is a conflict. `docs/skill-aliases.md` has the steps.
- with `--project NAME`, merges `DIR/projects/NAME/settings/claude/*.json`

The `brain-*` skills need a brain. Without one they do nothing. Install remembers `--brain` and `--project` in the manifest, so later runs don't need them again. `--no-brain` forgets the brain.

## Model tiers

Agents and skills name a tier: `light`, `standard`, `strong` or `top`. `tiers.json` maps each tier to a model per tool. An agent may also name a model (`models.json`) that wins while it is available; the tier is its fallback, and the session's model the last resort. `docs/tiers.md` says what each tier is for.

## Folder map

| Folder | What |
|---|---|
| `bin/` | The commands you type sit at the top: `install`, `update`, `doctor` (`--live` also starts one headless session to check that hooks, skills and MCP servers load), `clip`, `with-secret` and `notify` (shows a notification). `lib.sh` is the shared library the scripts source, `machine-settings.sh` reads the machine settings for `update-check` and `doctor`, and `open-repos.pl` reads the repositories the owner opened for pushes, for `push-guard` and `doctor`. The rest sits in group folders. `models/`: `tier` (the model for a tier on the running tool, from `tiers.json`), `model` (a model name first, its tier second, nothing when both are off), `resolve-models` (finds the newest model ID of each Codex and Gemini family; the `update-check` hook runs it weekly), `sol-review` (the second reviewer of a review round, on Sol through the Codex CLI), `ship-roles` (the exact model of each role in `/approve-ship`, and a refusal when one is missing). `report/`: `bug-report` (builds, shows and sends the report of `/report-bug`) and `session-text` (the readable text of a session, for its attachment). `windows/`: `run` (starts a hook or script with the right folders on Windows) and `shims/` with `jq` and `shasum` (what Git for Windows lacks or does differently). `stages/` (the delivery flow): `loop` and `autoloop-on` (the autoloop), `thread-handoff` (whether a finished stage opens the next stage's thread in T3 Code), `stage-log`, `tracker-moment`, `live-note` (writes the note that the Lanify connector reads, so a session shows live in Lanify), `started` (processes a stage started), `feature-docs` (publishes, resumes and cleans up a spec and plan the team shares), `feature-files` (their format) and `feature-slices` (whether every slice was reviewed and merged), `project-config`, `wait` (block until a process ends or a log line appears, instead of a fixed sleep), `scratch-clean`, `held` (the holding folder: what a cleanup could lose waits there 3 days, 30 for files from a worktree). `gates/` (what a stage checks): `next-step`, `spec-approved`, `playtest-handoff`, `playtest-verdict`, `may-merge` (whether an item waits for another one before its merge), `reviewed` (the record of the commit you were shown, which every landing is checked against), `build-ended`, `ship-plan` (whether a plan file is complete enough to ship), `brief-ready` (owner questions left in a brief or handoff), `test-first`, `mutation-gate`, `affected-tests` (the test files a change can break), `untested-exits`, `door-candidates` and `touched-features` (what a change touches). `slices/` (the slices of an item): `slice-run` (starts, watches and merges them, and hands a slice to a `/build` session; its parts are `state.sh`, `workers.sh`, `merge.sh`, `sessions.sh` and `session-ids.sh`), `session-lib.sh` (the process handling it shares with `loop`), `build-order` (the slices in build order, read from the planning handoff), `children-snapshot` (an item's subtasks from the tracker, with their order and each one's text read safely), `parent-command` (the closing lines that name the command for the parent item), `loop-branch` (marks a branch as the autoloop's). `reader/` (text written by others): `read-item` and `read-talk` (give a card or comment that is not the owner's to a reader with no tools and print fixed fields; `outside-reader.sh` and `talk-entry.jq` are what they share). `ship/` (what the ship commands ask): `item-size` (an item's size and whether they may build it), `prerequisites` (what a feature needs from other repositories, and what of it has landed; `prerequisites.sh` is what it shares with `may-merge`), `related-repo` (where another repository of the project lies on this machine, checked by its origin), `one-way-ask` (whether `/auto-ship` may merge a change without asking). `checks/`: `check-commit`, `check-ledger`, `machine-load` (load average and CPUs for the check logs), `project-checks`, `commit-hooks` (git's commit-msg and pre-push hooks), `check-skill.mjs` (skill lint), `check-lock.pl` (the machine-wide check lock), `scan-text` (secrets and your private phrases in a text before it is posted; the Lanify adapter runs it before every write). `host/` (the code host): `code-host` (the per-host drivers `code-host-*` are loaded by it), `cr-watch`, `feature-approval` (whether an approver accepted the exact head of a docs request), `feature-link` (the spec link on a card), `lanify` (runs the Lanify tracker adapter with the token from the password store), `lanify-setup` (connects this computer to Lanify, in your terminal), `lanify-folders` (tells the Lanify connector which settings folder each account uses), `lanify-sessions` (whether a project's sessions show in Lanify, turns that on, records a no and runs the connect command; what it shares with the other Lanify tools is in `host/lanify-shared/`), `cr-record` (which session opened a change request, and what that session did last), `open-request` (opens a change request into the dev branch from the item's branch: check pass, task id on the title, record, and what still blocks the merge). `cleanup/`: `leftovers` (says what finished work left behind, with the command that cleans it). `landing/`: `catch-up`, `owner-word` (says whether the owner approved a land in a Codex, Grok or Antigravity session; the landing commands ask it), `auto-land` (merges a ready change request into the dev branch after a quiet hour, in a project with an `auto_merge` key), `landing-message` (the squash message of a landing, from the change request), `landed-refs`, `release-items` (what ships; `--one-way` for what cannot be undone), `next-version` (the next release tag from the commits), `task-files` (cleans the task folder of a landed item, restores it, and scans for old ones), `handoff-archive`, `retire-worktree` (the one way scripts remove a worktree; its ignored files that exist only there go to the holding folder first), `sweep` (worktrees a stage left; `--landed` also cleans old task folders, and lists every finished worktree merged into the dev branch, and removes them where the machine setting below says `all`). `outcomes/`: `outcome`, `revert`, `revert-audit`, `revert-rate`, `later-fixes` (landed items that needed a fix afterwards). `projects/`: `refresh-merge-script` (opens a change request with the kit's current release merge script in each project of the hourly merge; `agent-kit update` runs it). `insights/` (read-only transcript and note reports): `watch-report`, `skill-usage`, `tool-errors`, `repeats`, `check-history`, `vault-note` (one note of the owner's notes folder, printed as data) and `digest-notes` (which notes of a digest topic exist; digests live in `docs/digests/`). The `.mjs` files are loaded by their shim scripts and not run on their own |
| `skills/` | one folder per skill, each with `SKILL.md` and its metadata |
| `agents/` | stage agents and `researcher` |
| `rules/` | the global rules and their evidence |
| `settings/claude/` | settings fragments: the deny list, the hooks, one allow rule for the plain call of `bin/stages/scratch-clean`, and `cleanupPeriodDays` 90 when you have set none (Claude Code deletes transcripts after 30 days by default; `stage-log` and `retro` read them) |
| `hooks/` | one folder per hook, such as `watch`, `update-check` (says at session start when the kit is out of date), `lanify-reminder` (says at session start that a folder is not linked to Lanify), `session-sweep` (removes finished worktrees and merged branches in the background) `cleanup-handback` (sends back a reply that hands you a removal) and `leftovers` (sends back a finished session that did not clean up) |
| `project-checks/` | one script per manual project step a release asked for; see `project-checks/README.md` |
| `docs/` | stages, finish line, project adapter, tiers, budgets, skill lint, vetting checks, metadata rules |
| `templates/project/` | files a project copies to use the delivery flow |
| `budgets.json` | limits doctor checks: rule size, skill description bytes, plugins, MCP servers |

## Extras

- `bin/with-secret VAR=ITEM -- COMMAND` runs a command with one saved password in an environment variable: a Keychain item, or on Linux an item of `secret-tool` or `pass`. It reads only items named in `~/.config/agent-kit/secrets.txt`.
- `bin/clip <<'CLIP'` copies the heredoc's text to the clipboard (Linux: `wl-copy`, `xclip` or `xsel`). It refuses tokens, signed URLs, hidden characters, look-alike hosts and local paths, and says why. When it copies nothing, its message tells the agent to show the text in its reply for you to copy by hand, except when the reason is a secret.
- `bin/stages/scratch-clean [--dry-run] PATH...` removes files and folders an agent made in a temp folder (`/tmp`, `$TMPDIR`), recursively, from a `mktemp -d` folder down. It also takes `getconf DARWIN_USER_TEMP_DIR` as a root. A `$TMPDIR` outside the system's temp folders counts only when its name says temp (`tmp`, `.tmp`, `temp`), and never when it is your home folder or a folder above it. `--in-temp` removes nothing and exits 0 when every path is one it may remove. It refuses a path outside them (`/var/folders` caches included), a temp folder itself, the session folders of agents (`claude-*`) except what lies inside their `scratchpad`, a `scratchpad` itself (that is emptied and stays) and the direct children of a `claude-*` folder that hold no `scratchpad` or `tasks` folder (those go), a locked worktree, and a folder that holds a linked worktree. A path that does not exist is done. A repository made inside the roots with uncommitted files or commits that no remote has (with no remote: any commit), a bare one too, and a linked worktree with uncommitted files, are moved to the holding folder (`bin/stages/held`, 3 days) instead of refused; a clean linked worktree goes through `retire-worktree`. It prints `removed`, `would remove` or `refused` per path, and exits 1 when it refused any.
- Some things are off until you turn them on. The hourly merge: add `"auto_merge": {"after_minutes": 60}` to a project's `agent-kit.json`. Pushing and opening change requests on short-lived branches unasked: say so in your own rules (`rules.local.md` in your brain folder). Finished worktrees in the folders where sessions make them are removed by default; to turn that off put `{"remove_finished_worktrees": "none"}` in `~/.config/agent-kit/settings.json`. Merged short-lived branches are deleted by default too, locally and on the host, in a project whose `agent-kit.json` names a dev branch ([below](#merged-branches)); `"remove_merged_branches": "none"` in the same file turns that off. The thread handoff is off too: with `{"thread_handoff": true}` in the same file, a stage that ends in T3 Code opens the next stage's thread itself (`docs/t3-handoff.md`). On a machine where it is neither `true` nor `false`, the first stage in T3 Code asks you before it starts and stores your answer. The working files of a landed task leave its folder for 30 days in the holding folder, on by default; `kit-bin/landing/task-files restore N` brings them back, and `"clean_task_files": "none"` in the same file turns that off.
- Doctor reads two optional lists if they exist: `~/.config/agent-kit/name-denylist.txt` and `$BRAIN_DIR/lint/project-names.txt`. They hold names that must not appear in shared files.
- [docs/new-machine.md](docs/new-machine.md) sets up a new machine step by step and explains who owns each file in a profile, with a table to fill in.
- `install --target codex`, `--target grok` and `--target antigravity` install a part of the kit (see A Codex home, A Grok home, An Antigravity home). `--target cursor` and `--target grok-build` are refused and write nothing.
- `kit-bin/models/tier TIER [--tool claude|codex|gemini|grok] [--effort]` prints the model for a tier from `kit/tiers.json` (`docs/tiers.md`).
- `kit-bin/models/model NAME --tier TIER [--tool T] [--effort]` prints the model `kit/models.json` names for NAME, else the tier's model; empty when neither is available (the caller leaves the model out). `~/.config/agent-kit/models-off` lists models to skip.

## Sharing

Every skill, agent and hook carries `origin`, `licence` and `share` in its metadata (`docs/metadata.md`).
