# Refusals

A rule can be forgotten, so small programs also look at each command before it runs, and in Claude Code at some replies before you get them. This page lists all of them.

They catch habits and accidents. They are not a security wall: an agent that runs a script can still get around them.

When a command is refused, the agent sees the reason and what to do instead. You don't have to do anything unless it asks you.

## In your tool

- **Claude Code** has everything on this page.
- **Antigravity, Codex and Grok** have `merge-word`, `push-guard`, `kill-guard`, `check-guard`, `bg-job`, `temp-rm`, `spec-guard` and the blocked files and commands. One check, `command-guard`, runs them all. In Codex and Grok you have to [turn it on](tools.md#turn-the-check-on).

## Merging

An agent can't merge a pull or merge request, or push to the development branch, before you say so. The one exception for pushes is a repository you [opened yourself](commands.md#let-agents-push-in-one-repository). This covers the kit's own merge command, `gh pr merge`, `glab mr merge` and the same request sent to GitHub or GitLab another way.

Type "merge". "merge #6" or "merge PR 12" allows only that one. The whole message has to be an approval: yes or "merge", with thanks, "all green" and at most one short everyday order ("Merge and run the tests"). Beside "merge" it may also hold the commit you approve ("I approve 9cb74e14, merge") and a yes to another review ("second review yes, merge"). With another commit than the one named, the merge is refused. Anything else in it, such as a condition ("merge when CI is green") or a second remark ("yes. Also close 9"), and it approves nothing.

In Claude Code, also inside T3 Code, you approve once. When the agent asks "Can I merge these?" with links, "yes" or numbered answers approve those requests at the commits shown. The approval stays until the requests are merged, and a new commit needs a new one. Four rules:

1. A stop word anywhere in a later message cancels every approval, also "stop the dev server" or "why did it stop?": stop, wait, hold, pause, halt, hang on, cancel, abort, revert, undo, roll back, withdraw, revoke, retract, rescind, withhold, suspend, freeze, never mind, not yet, not now, not today, hang tight, skip the merge, scratch that, forget it, call it off, take it back, second thoughts, changed my mind. A "no", "don't merge" or "merge later" cancels too. **"stop" is the sure way.**
2. "only", "just", "except", "but not" or "alone" beside a request number or link cancels every approval.
3. An approval counts only when the whole message is one.
4. "merge" after a stop approves the requests the agent named last, and lasts like any other approval.

A bare "merge" never covers more than the requests the agent named last, at the commits they had then, and leaves out what you refused since. A number without a link counts in the repository the agent asked from; from outside one, it has to give the link.

A message that only names a request takes that one back ("close #9"). Other messages keep the approval: after "tests are red" the hook does not stop the merge, the agent has to. In Codex, Grok and Antigravity only your latest message counts, and it has to say "merge". Tags, releases and pushes to long-lived branches need the word in your latest message in every tool. For a new tag that is "merge", "release v1.2.3", or only "release" when one version tag waits on the reviewed release. A typed `/auto-ship` (in Codex `$auto-ship`) is the one exception: it merges its own change while it runs.

In Antigravity, Codex and Grok the session must also prove that you typed the word:

- **In T3 Code** a message counts when you sent it from the web or mobile app. A message from another agent does not count, and neither does your answer to an agent's question.
- **In a terminal** it must be a session you typed in. A run without a screen, such as `codex exec` or `grok -p`, does not count, and neither does a session that another agent started.
- **In a Codex terminal** the message must also be in Codex's own history file, `history.jsonl`, which holds only what was typed. A message sent with `codex queue` does not count. If you set `history.persistence = "none"`, nothing counts there.

Without that proof the kit refuses and says why. The agent then gives you the command, and you run it in your own terminal. `autoloop` never merges.

**Two Codex terminals.** Codex terminals share one server by default. While an agent has Codex open in a terminal of its own, a merge in yours is refused too. Close that one, or start yours with `codex --no-daemon`.

**Automatic merging.** From Antigravity, Codex and Grok an agent can't start the pass that merges the ready changes of all your projects, and can't change its timer. Set the timer up [in your own terminal](commands.md#settings-for-a-project).

Merging on your word is ready in Antigravity, but we have not tested it in a real session yet.

The kit does not notice everything:

- an agent that hides its own processes
- an agent that forges the files of your session
- in Grok, an agent that reopens your session without a screen and adds a message to it
- a program that moves the branch itself, without the kit's scripts

So keep the branch protection of GitHub or GitLab on.

## When a check can't finish

`merge-word`, `push-guard`, `kill-guard`, `check-guard`, `temp-rm` and `command-guard` refuse the command when they run out of time or a program they use fails. The agent then runs the command again by itself, as a separate call.

What happens when a program is missing depends on the tool:

- **Claude Code:** without `jq` or `perl` the command runs unchecked. For `push-guard` the same is true without `git`.
- **Antigravity, Codex and Grok:** without `jq` or `perl`, `command-guard` refuses every call that contains the words "land", "merge" or "push". Everything else runs unchecked.

In every tool a command also runs unchecked when the check can't read the tool's message.

When one of the other checks breaks, the command runs.

## All refusals

The lists are made from the kit's own files.

<!-- generated: hooks -->

### Refuses

| Name | What it does | Turn it off |
| --- | --- | --- |
| `merge-word` | Merging a pull or merge request, with the code host's own tools or the kit's merge command, until you approve it, and then only the commit you were shown. A question or a condition approves nothing. | `AGENT_KIT_MERGE_WORD=off` |
| `push-guard` | A push straight to a branch that others rely on: `main`, `master`, `develop`, `dev`, `staging`, `prod`, `production`, `release`, `release/*` and the ones your project names. After your "merge" the development branch may be pushed, never forced. A new tag needs your word too. | `AGENT_KIT_PUSH_GUARD=off` |
| `kill-guard` | Stopping programs by name or by a search, which could also stop yours. Stopping one program by its number is allowed. | `AGENT_KIT_KILL_GUARD=off` |
| `check-guard` | Starting your project's full check on this computer when `check_pipeline` in `agent-kit.json` says that the pipeline runs it. | - |
| `temp-rm` | A recursive `rm`, however its options are written. For temporary files or a finished worktree the refusal names the command that removes them. | `AGENT_KIT_TEMP_RM=off` |
| `round-limit` | A third review of the same change without your yes, or a second one for a small change. | `AGENT_KIT_ROUND_LIMIT=off` |
| `command-guard` | In Antigravity, Codex and Grok: one check that runs `merge-word`, `push-guard`, `kill-guard`, `check-guard`, `bg-job`, `temp-rm` and `spec-guard` and blocks the files and commands listed below. | - |
| `bg-job` | Starting a command in the background in a way that never tells the agent when it ends. | `AGENT_KIT_BG_JOB=off` |
| `spec-guard` | In a project with shared feature docs, a commit or a change request for a task whose spec or plan is only on your computer. Docs-only changes pass. | `AGENT_KIT_SPEC_GUARD=off` |

### Sends a reply back

| Name | What it does | Turn it off |
| --- | --- | --- |
| `next-step` | A reply that tells you to type a step that would refuse to start. With the thread handoff turned on in T3 Code, also a finished stage that opened no thread for the next one. | `AGENT_KIT_NEXT_STEP=off` |
| `cleanup-handback` | A reply that hands you a command to delete temporary files, that asks you for a yes to stop something the agent started, or that leaves a server or container it recorded still running. | `AGENT_KIT_CLEANUP_HANDBACK=off` |
| `leftovers` | Sends a finished session back once when the files of a released task or its temporary files are still there, and tells you when they stay. | `AGENT_KIT_LEFTOVERS=off` |

### Tells the agent

| Name | What it does | Turn it off |
| --- | --- | --- |
| `empty-search` | That a search with no results may have skipped hidden, ignored or linked files. | `AGENT_KIT_EMPTY_SEARCH=off` |
| `update-check` | At the start of a session, that a newer version of the kit is out or that an update needs a step from you. Turning it off also hides the line `agent-kit` shows. | `AGENT_KIT_UPDATE_CHECK=off` |
| `lanify-reminder` | At the start of a session, that this folder of a Lanify project is not linked to its board, with the command that links it. At most once a week, until you link it or say no. | `AGENT_KIT_LANIFY_REMINDER=off` |

### Works in the background

| Name | What it does | Turn it off |
| --- | --- | --- |
| `thread-leave` | After a session opens a T3 Code thread with a planning, build or playtest command for a task, tells the Lanify connector to take that session off the task when its turn ends. | `AGENT_KIT_LIVE_NOTE=off` |
| `session-sweep` | Removes finished working copies of your project (Git worktrees) whose changes are already merged, and branches whose change request the code host shows as merged. | `AGENT_KIT_SESSION_SWEEP=off` |
| `watch` | Writes risky commands and reads of private files to a log on your computer. Blocks nothing. | - |

<!-- end generated -->

## Turn one off

Write the line from the last column before the command that starts the session:

```sh
AGENT_KIT_KILL_GUARD=off agent-kit claude-main
```

It holds for that session only. To allow pushes in one repository for good, use the setting [`push_guard_off_in`](commands.md#let-agents-push-in-one-repository).

## Files and commands that are always blocked

The coding tool itself blocks these, because the kit adds them to the account's settings. In Antigravity, Codex and Grok, `command-guard` blocks them too, because those settings can't express every line. A `*` stands for any text. The list covers both systems: `security`, `pbcopy` and `pbpaste` are Mac commands, and `secret-tool`, `wl-copy`, `wl-paste`, `xclip` and `xsel` are the Linux ones.

<!-- generated: denied -->

### Files it can't read

- `~/.ssh/**`
- `~/.aws/**`
- `~/.netrc`
- `~/.npmrc`
- `~/.config/gh/hosts.yml`
- `.env`
- `.env.local`
- `.env.*.local`
- `.env.production`
- `~/.password-store/**`
- `~/.local/share/keyrings/**`
- `<settings folder>/.claude.json`

### Commands it can't run

- `security find-generic-password * -w*`
- `security find-generic-password -w*`
- `security find-internet-password * -w*`
- `security find-internet-password -w*`
- `security dump-keychain*`
- `secret-tool lookup*`
- `/usr/bin/secret-tool lookup*`
- `secret-tool search*`
- `/usr/bin/secret-tool search*`
- `pass show*`
- `/usr/bin/pass show*`
- `pass -c*`
- `/usr/bin/pass -c*`
- `pass --clip*`
- `/usr/bin/pass --clip*`
- `pass otp*`
- `/usr/bin/pass otp*`
- `pass grep*`
- `/usr/bin/pass grep*`
- `pass ls *`
- `/usr/bin/pass ls *`
- `pass list *`
- `/usr/bin/pass list *`
- `pass generate*`
- `/usr/bin/pass generate*`
- `pass edit*`
- `/usr/bin/pass edit*`
- `pass git*`
- `/usr/bin/pass git*`
- `pass -q*`
- `/usr/bin/pass -q*`
- `pass --qrcode*`
- `/usr/bin/pass --qrcode*`
- `git reset --hard*`
- `git clean -f*`
- `git clean -fd*`
- `git clean -fdx*`
- `git clean -fx*`
- `git checkout -- .`
- `rm -r*`
- `rm -rf*`
- `rm -fr*`
- `rm -R*`
- `rm -Rf*`
- `rm -f -r*`
- `rm --recursive*`
- `rm -fR*`
- `rm -rv*`
- `rm -Rv*`
- `rm -vr*`
- `rm -vR*`
- `rm -rfv*`
- `rm -Rfv*`
- `rm -rvf*`
- `rm -Rvf*`
- `rm -frv*`
- `rm -fRv*`
- `rm -fvr*`
- `rm -fvR*`
- `rm -vrf*`
- `rm -vRf*`
- `rm -vfr*`
- `rm -vfR*`
- `rm -ri*`
- `rm -Ri*`
- `rm -ir*`
- `rm -iR*`
- `rm -dr*`
- `rm -dR*`
- `rm -r -f*`
- `rm -R -f*`
- `rm -f -R*`
- `rm -v -r*`
- `rm -v -R*`
- `rm --r*`
- `rm --rec*`
- `rm --recursive --force*`
- `rm --force -r*`
- `rm --force -R*`
- `rm --force -rf*`
- `rm --force --r*`
- `rm --force --recursive*`
- `/bin/rm -r*`
- `/bin/rm -R*`
- `/bin/rm -rf*`
- `/bin/rm -Rf*`
- `/bin/rm -fr*`
- `/bin/rm -fR*`
- `/bin/rm --recursive*`
- `/usr/bin/rm -r*`
- `/usr/bin/rm -R*`
- `/usr/bin/rm -rf*`
- `/usr/bin/rm -Rf*`
- `/usr/bin/rm -fr*`
- `/usr/bin/rm -fR*`
- `/usr/bin/rm --recursive*`
- `sudo rm -r*`
- `sudo rm -R*`
- `sudo rm -rf*`
- `sudo rm -Rf*`
- `sudo rm -fr*`
- `sudo rm -fR*`
- `sudo rm --recursive*`
- `pbcopy*`
- `/usr/bin/pbcopy*`
- `pbpaste*`
- `/usr/bin/pbpaste*`
- `wl-copy*`
- `/usr/bin/wl-copy*`
- `wl-paste*`
- `/usr/bin/wl-paste*`
- `xclip*`
- `/usr/bin/xclip*`
- `xsel*`
- `/usr/bin/xsel*`

### Files it can't change

- `<settings folder>/settings.json`
- `<settings folder>/.claude.json`
- `<settings folder>/hooks/**`

<!-- end generated -->

The files in this last list are the ones of Claude Code. In the other tools the agent can't change that tool's own settings and hooks files either.
