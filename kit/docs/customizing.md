# Make the kit behave your way

A new release can conflict with any kit file you edit, so first look for your case in the table.

## Change it without touching a kit file

In the table, `PROFILE` is the folder you install into, such as `~/my-profile`.

| What you want to change | Where it lives | What install, update and doctor do with it |
|---|---|---|
| Your own rules | `AGENTS.own.md` in `PROFILE` | Add it to the end of `AGENTS.md` |
| One project's commands and paths | `agent-kit.json` in the project | Install and update never write it |
| Guard, notice and thread handoff settings for this machine | `~/.config/agent-kit/settings.json` | Never written by install or update |
| Switch off one hook | An `AGENT_KIT_...=off` variable | Do not touch it |
| Your own skills | `PROFILE/skills/<name>` | Leave them alone |
| Your own agents, in Claude Code | `PROFILE/agents/<name>.md` | Leave them alone |
| Your own hooks and settings, in Claude Code | `PROFILE/settings.json` | Keep what you added |
| Models this machine lacks | `~/.config/agent-kit/models-off` | Render agents without them |
| Your own project checks | `~/.config/agent-kit/project-checks/NAME.sh` | `doctor --project DIR` runs them |
| Files copied from the kit's templates | The project | Update never changes them |

### Own rules

Your text lives in `AGENTS.own.md`, beside `AGENTS.md`. The `--keep-own-rules` flag moves a rules file you already have into it. After you edit it, run `install` or `update` again. See [Your own rules file](../README.md#your-own-rules-file).

A brain folder can also carry your rules, skills and settings. See [The brain is optional](../README.md#the-brain-is-optional). With a brain, Claude Code can also call a kit skill by [a second name of your own](skill-aliases.md).

### Skills, agents, hooks and settings

Give your own items names the kit does not use. A skill or agent with a kit name stops install before it writes anything.

Install also stops if `settings.json` holds a plain value that differs from the one the kit sets, such as another `BRAIN_DIR` when you use a brain. `cleanupPeriodDays` is the exception: the kit suggests 90, your own value stays, and install says so in one line. Your own additional entries stay. A deny entry or hook entry of the kit that you delete comes back at the next install or update. Turn a hook off with its switch. For a deny entry, accept the kit's, or change `kit/settings/claude/deny.json` in your own copy.

### Switches

Set any of these to `off` in the environment your tool starts from:

`AGENT_KIT_PUSH_GUARD`, `AGENT_KIT_KILL_GUARD`, `AGENT_KIT_MERGE_WORD`, `AGENT_KIT_BG_JOB`, `AGENT_KIT_SPEC_GUARD`, `AGENT_KIT_EMPTY_SEARCH`, `AGENT_KIT_NEXT_STEP`, `AGENT_KIT_ROUND_LIMIT`, `AGENT_KIT_CLEANUP_HANDBACK`, `AGENT_KIT_SESSION_SWEEP`, `AGENT_KIT_UPDATE_CHECK`, `AGENT_KIT_MODEL_REFRESH` and `AGENT_KIT_LIVE_NOTE`.

The `watch` hook only logs and has no switch. The unattended loop ignores your `AGENT_KIT_PUSH_GUARD` and `AGENT_KIT_MERGE_WORD` in the sessions it starts. [The kit README](../README.md#the-deny-list-and-the-watch-hook) says what each hook does.

### Machine settings

This file sits outside every repository and profile. Its key `push_guard_off_in` [opens the push guard](../README.md#the-deny-list-and-the-watch-hook) for the repositories you list. `update_notice_after_days` delays the notice about a newer version, which only Claude Code shows. `thread_handoff` lets a finished stage in T3 Code [open the next stage's thread](t3-handoff.md). See [machine-local files](new-machine.md#3-machine-local-files).

### Projects and models

[The project adapter](project-adapter.md) lists every key of `agent-kit.json`. A new kit version does not reach template files you copied into a project. A project check says when a known old form needs an edit.

A check of your own follows the [project checks contract](../project-checks/README.md). If it has the same name as a kit check, the kit's check wins.

For `models-off`, see [model tiers](tiers.md). After you change the file in Claude Code, run install again, because the agent files are rendered from it. In Codex, Grok and Antigravity the kit's model commands read it when they run.

### Differences between tools

- Claude Code gets everything in the table.
- Codex keeps `AGENTS.own.md` in the Codex home and your skills in its `skills/` folder. Your own hooks go in `hooks.json`. Install leaves `config.toml` alone.
- Grok keeps `AGENTS.own.md` in the Grok home and your skills in its `skills/` folder. Your own hooks go in a file of their own in `hooks/`, beside the kit's `hooks/agent-kit.json`. Your own settings and deny rules go in `config.toml`, where install only adds the kit's entries.
- Antigravity keeps `config/AGENTS.own.md` and your skills in `config/skills/<name>`. Your own hooks go in `config/hooks.json` and your own permissions in `antigravity-cli/settings.json`, where install only adds the kit's entries. Install leaves `~/.gemini/GEMINI.md` alone.

In Codex, Grok and Antigravity install renders no agents and refuses `--project`. It registers one hook there, [the command guard](../README.md#the-command-guard). Of the hook switches, only `AGENT_KIT_PUSH_GUARD`, `AGENT_KIT_KILL_GUARD`, `AGENT_KIT_MERGE_WORD` and `AGENT_KIT_BG_JOB` change what it refuses. With `AGENT_KIT_MERGE_WORD` off, the kit's landing scripts there still ask for your typed "merge". `push_guard_off_in` works there too. `AGENT_KIT_LIVE_NOTE` belongs to a script and applies in every tool.

Codex skips the guard until you trust it once with `/hooks`. An interactive Grok session runs it only in a folder you have trusted.

## What not to edit

A release copy under `~/.local/share/agent-kit/releases/<tag>/` is read-only. If you force an edit into it, `doctor --profile` fails and says the copy changed. `update` refuses the same tag, and another tag builds a new copy without your edit.

The kit writes `AGENTS.md`, `CLAUDE.md`, its agent files and, in a Codex home, `rules/kit.rules`. After a hand edit, `doctor` fails that file, and `install` and `update` stop and leave the profile unchanged, though `update` may already have built the release copy. Move the edited file away and run `update` again. Keep your own rules in `AGENTS.own.md`.

`kit-bin`, `kit-docs` and the kit's skills in a profile are links into the kit folder. An edit through them edits the kit.

## If you must change a kit file

Keep your own copy of the repository: a fork, or an empty repository of yours that you push the kit's history to. Your copy is `origin` and the kit's repository is `upstream`. If your edits sit in a clone whose `origin` is the kit, change that remote to your copy.

```
git clone <address of your copy> my-kit && cd my-kit
git remote add upstream https://github.com/AI-Crew-team/agent-kit.git
```

Make one small commit per change. Keep a list of the files you changed and why, for example in `MY-CHANGES.md` at the top of the repository, outside `kit/`.

### Install from your copy

The profile folder must exist. For a [Codex](../README.md#a-codex-home), [Grok](../README.md#a-grok-home) or [Antigravity](../README.md#an-antigravity-home) home, add `--target codex`, `--target grok` or `--target antigravity` to every `install` and to a first `update`. Later updates read it from the profile.

You can install from the working tree:

```
kit/bin/install --profile ~/my-profile
```

Edits to existing skills, `kit-bin`, `kit-docs` and hook scripts then work at once, but `doctor` fails each changed item until you run `install` again. In Claude Code, edits to agents take effect only after `install`. So do `AGENTS.md`, settings fragments such as the deny list, and new skills or hooks. In a Codex, Grok or Antigravity home `kit-agents` is a link, so edits to existing agents work there at once. The command guard in those homes also reads the deny list each time it runs, so a new entry can apply before `install`. Still run `install` after every change. `doctor` also warns that the profile runs from a working checkout.

For a fixed copy, tag your commit and update to it:

```
git tag v0.0.4.1 && git push origin v0.0.4.1
kit/bin/update --profile ~/my-profile --tag v0.0.4.1
```

Name your tag after the release it is based on, plus a fourth number. `v0.0.4.1` counts as newer than `v0.0.4` and older than `v0.0.5`. A suffix such as `v0.0.4-mine` counts as older than `v0.0.4`, so the kit would keep offering you `v0.0.4`.

Rollback works only once the profile has run an earlier release copy, so a first tagged install has nothing to go back to.

Pushing your `main` branch is up to you. The kit's push guard refuses an agent that tries, in every tool, unless you listed the repository in `push_guard_off_in`. In Codex, and in interactive Grok sessions, it runs only once trusted, as [above](#differences-between-tools).

### Take in a new release

Here your copy is based on `v0.0.4` and the new release is `v0.0.5`. First fetch it and list what you changed:

```
git fetch upstream
git diff --stat v0.0.4 HEAD -- kit
git merge v0.0.5
```

Conflicts appear where both sides changed the same lines, or where one side deleted a file the other changed. Resolve each one, run `git add <file>` for it, then `git commit`.

Now see what is still yours:

```
git diff --stat v0.0.5 HEAD -- kit
```

A file on your list that is missing from this output is now the same as the kit's. Either the kit covers your change, or you lost it while resolving a conflict. Check that the kit's version does what your list entry wanted. If it does, take the file off your list. If it does not, put your change back and commit. For each file that remains, compare the two versions. Where the kit now does the same thing, take its version with `git checkout v0.0.5 -- <file>` and commit.

Then tag, check the plan, install and verify:

```
git tag v0.0.5.1 && git push origin v0.0.5.1
kit/bin/update --profile ~/my-profile --tag v0.0.5.1 --dry-run
kit/bin/update --profile ~/my-profile --tag v0.0.5.1
kit/bin/doctor --profile ~/my-profile
```

The dry run shows conflicts and writes nothing. `doctor` also runs the hook tests and should report 0 failed. In a Codex home it fails until you have trusted the guard. To go back to the release before, see [Update and roll back](../README.md#update-and-roll-back).

Between the fetch and your new tag, do not follow what the kit says about `v0.0.5`. The session-start check tells you to run `update --tag v0.0.5`, which refuses because the tag is not on your copy. Do not push the kit's tag there to get past it, because your profile would then run the release without your changes. `doctor` names an `install` from your checkout instead, which would only move the profile off its fixed copy. Merge, tag your own version and update to that. The kit only hears of a kit release after you fetch `upstream`.

## Propose your change to the kit

To propose your change to the kit, follow [CONTRIBUTING.md](https://github.com/AI-Crew-team/agent-kit/blob/main/CONTRIBUTING.md) at the top of the kit's repository.
