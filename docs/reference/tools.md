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

## Shared specs and plans

Sharing specs and plans through Git (`feature_docs: shared`) works the same in every tool, because the checks are scripts. It needs GitHub or GitLab, `python3` and `gitleaks`. On GitLab, and for a request the approver opened, the owner also says yes in the chat, because the host can't name the commit that was approved. It has not been tried on Windows.

## Systems

<!-- generated: systems -->

Mac and Linux are supported. Windows is experimental.

<!-- end generated -->

The folders and the commands are the same on Mac and Linux. These parts use what the system has:

| Part | Mac | Linux |
|---|---|---|
| Saved passwords | Keychain | `secret-tool`, then `pass` |
| Timer for automatic merging | launchd | systemd, or cron without it |
| Copying to the clipboard | `pbcopy` | `wl-copy`, `xclip` or `xsel` |
| Notifications | Built in | `notify-send`, in the package `libnotify-bin` or `libnotify` |

The Linux parts were tested in Debian containers. Copying with `wl-copy` and the notifications have not been tried on a real Linux desktop yet.

### The Linux package

The Linux package is made for x86_64 and aarch64 on these systems:

- Ubuntu 24.04 and 26.04
- Debian 12 and 13
- Fedora 44 and 45
- RHEL 10 and its relatives, such as AlmaLinux 10 and Rocky Linux 10
- openSUSE Leap 16
- Alpine 3.22 and later

With the package, the programs the kit needs come along, gitleaks included. Your coding tool is not part of it, and neither is `gh` or `glab`.

The programs for the clipboard, saved passwords, notifications and cron are recommended and not required. On Alpine they are not installed.

Debian 12 has git 2.39. Undoing a release needs 2.40 or newer. Everything else works.

### Windows

Windows support is new and experimental. The kit runs in the Bash that comes with Git for Windows, and `install.ps1` calls it by its full path, so the Bash of WSL is never used. Not every part works yet:

| Part | On Windows |
|---|---|
| Codex, Claude Code, Grok | Can be set up. On a Windows test computer the kit's check refused and allowed the right commands in all three, with made-up calls. Nobody has tried a real session there yet |
| Antigravity | Not offered. It ignores a check that fails, so the refusals would not be safe |
| The refusals | Read PowerShell as well as Bash. A command they can't read for certain, such as an encoded one, is refused |
| Merging after your "merge", also with `/auto-ship` | Refused, because the kit can't yet prove there that you typed it. Merge on the website of your code host |
| Automatic merging, saved passwords, copying to the clipboard, notifications | Missing |
| Cleaning up finished working copies | Off, because the kit can't tell whether a program still uses them |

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

The kit works in the folders you already have, and a new account gets a folder of its own, such as `~/.claude-work`. Antigravity can't use another folder. The kit goes into the usual one, so plain `agy` has the kit too.

Claude Code, Codex and Grok ask you to log in once in each new folder. Antigravity keeps your login.

## Gaps

These skills are missing in a tool today:

<!-- generated: skill-gaps -->

- Antigravity: `check-update`, `fresh-review`, `retro`, `sup`
- Claude Code: none
- Codex: `check-update`, `fresh-review`, `retro`, `sup`
- Grok: `check-update`, `fresh-review`, `retro`, `sup`

<!-- end generated -->

These parts work in some tools only:

| Part | Works in | In the others |
|---|---|---|
| Merging and releasing after your "merge" | Claude Code, Codex and Grok | Antigravity: ready, not yet tested by us in a real Antigravity session. [What counts as your word](refusals.md#merging) |
| The reader with no tools that `/approve-ship` and `/auto-ship` give other people's cards and comments to (`read-item`, `read-talk`) | Claude Code and Codex, each through its own command | Grok and Antigravity need the `claude` command, else the run stops. Codex needs a version that can turn its shell off. With `tracker.show` as an `agent:` line the reader is an agent with one tool, the tracker's read tool |
| Approving once: "yes" to the agent's question, and an approval that stays after a later message | Claude Code, also inside T3 Code | Codex, Grok and Antigravity: only your latest message counts. Their records hold your messages, not the question before them |
| `round-limit`, `next-step`, `cleanup-handback`, `empty-search`, `session-sweep`, `watch` | Claude Code | Missing. The other [refusals](refusals.md) work in every tool |
| `leftovers`: a session that released work does not end while its files are still there | All four. In Codex only after you trust its hook and the guard in `/hooks` | Antigravity cannot show you the list itself, so the agent tells you. Tested by us with each tool's own input, not yet in real Codex, Grok and Antigravity sessions |
| The reminder that a folder's sessions do not show in Lanify | All four. In Codex only after you trust its hook in `/hooks`, in Grok only in a folder you trust | Not on Windows |
| A session that opens a thread with a stage command for a task leaves that task's card in Lanify | All four (`thread-leave`). In Codex only after you trust its hook in `/hooks` | [What each tool gives the hook](#what-the-thread-leave-hook-reads) |
| `temp-rm`: a recursive `rm` is refused however its options are written, and for temporary files the refusal names the command that removes them | All four, for Bash commands. In Codex and Grok only with [the check turned on](#turn-the-check-on) | A PowerShell command on Windows is refused by the list of blocked commands, without the hint |
| `spec-guard`: no commit or request while a shared project's spec is only on your computer | All four, for `git commit`, `gh pr create` and `glab mr create`. In Codex and Grok only with [the check turned on](#turn-the-check-on). T3 Code's own button or tool for a request: Claude Code | A commit you type yourself, a script that commits, a git alias and `git push -o merge_request.create` pass, and so does a file that one command creates and adds by its folder (the request is still refused) |
| The note that a project has no `feature_docs` setting, so specs stay on your computer | Claude Code, at the start of a session | `kit-bin/doctor --project` says it |
| The message that a newer version is out | Claude Code | Run `agent-kit update` now and then |
| A finished step opens the next step's thread in T3 Code, and the question about it on a new computer | Claude Code | The same steps, not yet tested by us in T3 Code. If the tool doesn't tell its commands the thread, nothing is asked and the step prints the next command |
| Your own names for skills | Claude Code | Type the kit's name |
| Private project files | Claude Code is sure to read them | The kit writes its section to `CLAUDE.local.md` in every tool. Choose committed files in `/scaffold` instead, so the section is in `AGENTS.md` |
| Limited helpers | Claude Code | Some helpers, such as the one that looks things up, can only read in Claude Code. Elsewhere a helper gets the same instructions but not the limit |
| A parent's slices built by their own workers in `/approve-ship` and `/auto-ship` (`slice-run`) | Claude Code, and T3 Code | Codex outside T3 Code, Grok and Antigravity build the slices one after the other in one session |
| Text written by others stays out of a ship run after the change request is watched | Claude Code, Codex, Grok and Antigravity outside T3 Code | In T3 Code the wake message may quote comments of the change request. The session acts only on `read-talk`'s fields, but the quoted text still reaches it |
| `autoloop` | Claude Code and Codex | Type `/build` and `/playtest` yourself |
| The autoloop building each slice on its own | Claude Code sessions, and Codex when the loop is started inside T3 Code | Codex outside T3 Code builds all slices in one session. Codex elsewhere, Grok and Antigravity refuse `/build <N> slice:<id>` with one line. The T3 Code workers are not yet tested by us in real T3 Code |
| Slices of an item that run by themselves (`kit-bin/slices/slice-run`) | Claude Code sessions, and T3 Code threads with the provider you name. The T3 runner and workers on other providers are not yet tested by us in real T3 Code | Grok, Antigravity and Codex outside T3 Code have no runner of their own. Build the slices with `/build` |
| One slice per `/build` session with the autoloop off (`/build <N> slice:<id>`) | Claude Code (terminal and T3 Code), and Codex inside T3 Code | Codex outside T3 Code, Grok and Antigravity build every slice in one session and refuse `slice:<id>` |
| The closing lines for an item with two or more slices (`kit-bin/slices/parent-command`): the ship command, and `/build <N> slice:<id>` for the first slice | Claude Code, and Codex inside T3 Code | Codex outside T3 Code gets the ship command alone. Grok and Antigravity get `/build <N>` for the full scope: they have no ship lead and no one-slice build |
| `/build` stopping to ask when its session runs on a model above the middle tier | Claude Code. In Codex only for a higher model, not for a higher effort | Grok has one model for both tiers. In Antigravity this is untested |

`autoloop` in Codex can't use a task tracker that your agent reaches through an MCP server. Run `$build` and `$playtest` yourself for such a project.

## Models for the two ship commands

`/approve-ship` and `/auto-ship` name the model for each job and never swap one for another in silence. In T3 Code they use the models of every provider you have set up. Outside T3 Code it depends on the tool you are in:

| Job | Model | Claude Code | Codex, Grok and Antigravity |
|---|---|---|---|
| Tests and code | Sonnet | Its own helpers | Needs the `claude` command |
| Screens | Neon, else Sonnet | Needs the `agy` command for Neon | The same |
| Review | Opus | Its own helpers | Needs the `claude` command. Without it the work stops and asks you |
| Second review | Sol | Needs the `codex` command | The same. Without it Opus reviews alone |

## What the thread-leave hook reads

The hook runs after a tool call and reads the call from each tool's payload:

| Tool | Call and arguments | Session id | A failed call |
|---|---|---|---|
| Claude Code | `tool_name` (`mcp__<server>__<tool>`), `tool_input` | `session_id` | `PostToolUseFailure`, which the hook is not registered for |
| Codex | the same two; T3 Code's server is `t3_code` | `session_id` | `tool_response.isError` |
| Grok | `tool_name` (`<server>__<tool>`), the arguments in `tool_input.tool_input` | `session_id` | `PostToolUseFailure` |
| Antigravity | `toolCall.name` `call_mcp_tool`, with `ToolName` and `Arguments` in its `args` | `rootConversationId` | `error` is filled |

The payloads were recorded from each tool with a local fake model and a stub `t3-code` server, and the installed hook command is tested with those shapes. All four tools were also run with the installed hook against the same stand-ins: each wrote the note, and a refused launch wrote none. Not checked: a run with a real model, the responses of the real T3 Code server, and Antigravity's other form of tool name (`mcp_<server>_<tool>`).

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
