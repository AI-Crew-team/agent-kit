# Tools

<!-- generated: tools -->

| Tool | Status | You type |
| --- | --- | --- |
| Antigravity | Ready, not tested by us in a real session | `/planning` |
| Claude Code | Supported | `/planning` |
| Codex | Supported | `$planning` |
| Grok | Supported | `/planning` |
| Muse | Coming | - |

<!-- end generated -->

"Supported" means that the kit installs there and its automatic tests pass. We have not run all four steps in every tool yet.

Claude Code has all of the kit. This page lists what is different or missing in the other tools.

## Systems

<!-- generated: systems -->

Mac and Linux are supported. Windows is coming.

<!-- end generated -->

The folders and the commands are the same on both. These parts use what the system has:

| Part | Mac | Linux |
|---|---|---|
| Saved passwords | Keychain | `secret-tool`, then `pass` |
| Timer for automatic merging | launchd | systemd, or cron without it |
| Copying to the clipboard | `pbcopy` | `wl-copy`, `xclip` or `xsel` |
| Notifications | Built in | `notify-send`, in the package `libnotify-bin` or `libnotify` |

The Linux parts were tested in Debian containers. Copying with `wl-copy` and the notifications have not been tried on a real Linux desktop yet.

## How you type a command

The docs write `/planning`. That is what you type in Antigravity, Claude Code and Grok. In Codex you type `$planning`, with the same words after it.

## Accounts and settings folders

<!-- generated: accounts -->

| Tool | Command | Usual settings folder | Accounts |
| --- | --- | --- | --- |
| Antigravity | `agy` | `~/.gemini` | One |
| Claude Code | `claude` | `~/.claude` | As many as you like |
| Codex | `codex` | `~/.codex` | As many as you like |
| Grok | `grok` | `~/.grok` | As many as you like |

<!-- end generated -->

The kit makes a new folder for each account, such as `~/.claude-work`, and leaves the usual folder alone unless you add it yourself. Antigravity can't use another folder. The kit goes into the usual one, so plain `agy` has the kit too.

Claude Code, Codex and Grok ask you to log in once in each new folder. Antigravity keeps your login.

## Gaps

These skills are missing in a tool today:

<!-- generated: skill-gaps -->

- Antigravity: `approve-ship`, `auto-ship`, `check-update`, `fresh-review`, `retro`, `sup`
- Claude Code: none
- Codex: `approve-ship`, `auto-ship`, `check-update`, `fresh-review`, `retro`, `sup`
- Grok: `approve-ship`, `auto-ship`, `brain-ask`, `brain-capture`, `brain-lint`, `brain-triage`, `check-update`, `fresh-review`, `retro`, `sup`

<!-- end generated -->

These parts work in some tools only:

| Part | Works in | In the others |
|---|---|---|
| Merging and releasing after your "merge" | Claude Code, Codex and Grok | Antigravity: ready, not yet tested by us in a real Antigravity session. [What counts as your word](refusals.md#merging) |
| `round-limit`, `next-step`, `cleanup-handback`, `empty-search`, `session-sweep`, `watch` | Claude Code | Missing. The other [refusals](refusals.md) work in every tool |
| The message that a newer version is out | Claude Code | Run `agent-kit update` now and then |
| Your own names for skills | Claude Code | Type the kit's name |
| Private project files | Claude Code is sure to read them | The kit writes its section to `CLAUDE.local.md` in every tool. Choose committed files in `/scaffold` instead, so the section is in `AGENTS.md` |
| Limited helpers | Claude Code | Some helpers, such as the one that looks things up, can only read in Claude Code. Elsewhere a helper gets the same instructions but not the limit |
| `autoloop` | Claude Code and Codex | Type `/build` and `/playtest` yourself |

`autoloop` in Codex can't use a task tracker that your agent reaches through an MCP server. Run `$build` and `$playtest` yourself for such a project.

## Turn the check on

In Antigravity, Codex and Grok all refusals go through one check, `command-guard`. The kit installs it, but two tools run it only after you trust something.

<!-- one tool: codex -->
**Codex.** Start a session, type `/hooks` and trust the entry with `command-guard`. Until then Codex skips it, and `agent-kit check` says so. If a later check says that the entry changed, trust it again the same way.
<!-- end one tool -->

<!-- one tool: grok -->
**Grok.** An open session runs the check only in a folder you have trusted in Grok. Grok asks about a new folder, and your home folder counts as trusted. `grok -p` runs the check everywhere.
<!-- end one tool -->

## Grok next to Claude Code

Grok also reads the folder `~/.claude`. If you added that folder to the kit as a Claude Code account, Grok gets the kit's rules twice, which costs tokens. To stop that, add this to `config.toml` in the folder of your Grok account. Grok then reads none of the rules in `~/.claude`, your own included:

```toml
[compat.claude]
agents = false
```
