---
name: sup
description: Catch up after time away from this chat: what changed since your last message, what hangs, and every open decision with its effect, risk and a recommendation.
disable-model-invocation: true
metadata:
  origin: own
  licence: MIT
  share: yes
---

# Sup

The reader left, and has forgotten the details. They have a few minutes and may be on a phone. Give them what they need to decide, in words they would use themselves.

Two requests do not need this format. If the chat has no history, say there is nothing to report. If they ask about one named item, answer that question and stop.

## 1. Find where they left off

Go back to the last message the person typed before this request. They know everything up to it and nothing after it. Notices from the harness, results from helper agents and messages from other agents can look like user messages. They do not count.

After a compaction that message may survive only in the summary. Work from the summary and say in the update that you did. Open the raw transcript only if they ask for it.

## 2. Pick the length

| Situation | Form |
|---|---|
| They typed `/sup`, asked for detail, or two or more decisions are open | Long |
| They asked in passing later in the chat, or typed `/sup` and asked for a quick answer, and at most one decision is open | Short |

**Short** is three lines at most: what needs them (or that nothing does), where the work stands, what happens next. Check only the facts those lines state, and still do step 4. A hung or abandoned process counts as something that needs them; when there is none, leave it out. If you left something out, use the last line to say that typing `/sup` gives the full version.

**Long** follows steps 3 to 6. It shrinks when little happened: with no events and no decisions, its opening sentence is the whole answer.

## 3. Check the facts

This turn is read-only: no edits, no starting an app or a job, no posting. Step 4 has the only exception.

Start from your own work since they left and from what your helper agents reported. Both go out of date, so:

- Look up the state now of every change request, pipeline run and agent you will mention. Use the commands in the project's `AGENTS.md`.
- Trace each number back to its source. If an earlier message gave a wrong one, say what it was and what it is now.
- When a lookup fails (no network, an expired login), give the last state you saw, how old it is, and the word "unverified". Label anything you did not look up the same way.

## 4. Look for hung and abandoned processes

From the project folder, run [scripts/leftovers.sh](scripts/leftovers.sh) in this turn (`"${CLAUDE_SKILL_DIR}/scripts/leftovers.sh"`). It only reads. Each line has six fields separated by tabs: type, PID, age, CPU %, ports (`-` for none) and command.

- `running`: a shell that this session's agents started.
- `inside`: a process within the `running` shell listed above it.
- `orphan`: its parent has exited, and its working folder is in the project.
- `none` on its own means nothing was found.

Add your own background jobs and any helper agent that has not answered. If the harness can list agents, call that tool as well (`ListAgents` in Claude Code). The script recognises a session by a process named `claude`. Under another harness it finds orphans only, so take the running jobs from that harness's own tools.

Something hangs when its age makes no sense for its job, when it uses no CPU while it should be working, or when the agent that owns it has already finished. Take the age from the `running` line. In a polling loop the `inside` process is always a few seconds old, even if the loop has waited since morning.

| What you found | What you do |
|---|---|
| A server someone started on purpose and still uses | Leave it out of the update |
| An orphan that you can trace to finished work | End it by PID and mention it in one line |
| An orphan that you cannot trace | Do not touch it. List it as a decision |
| A hung process, whoever started it | Do not touch it. List it as a decision |

**What counts as tracing.** This session recorded the PID when it started the process, or you ran that exact command yourself, and the work it served is done. A familiar command or the right folder is not enough, because a server that another live session detached looks identical.

**Ending it.** PIDs are reused. Immediately before, run `ps -o pid=,lstart=,command= -p <PID>` and compare the command and start time with what you traced. Then use `kill <PID>`, and check that it exited. If it survives, do not force it: list it as a decision. If permissions block you, give the person the `!` command.

**Listing it.** Say what it is, who started it (or that you do not know), its age, port and PID, and give the command that ends it, such as `! kill 48213`.

## 5. Sort out what is theirs

Theirs are product choices, approvals, steps that cannot be undone, and access you do not have. Look before the period too: a question they never answered is still open.

Work you could do yourself is not a decision, so do not hand it over or invent a question to fill the list. Leave out optional steps nobody asked for. The exception is a step that cannot be undone and is waiting on them: give it one line.

For each decision collect the link, what users will notice, the grounds for your recommendation, the risk, and the recommendation. Write "not known" for a fact you could not find.

## 6. Write the long form

Spend the words on the decisions. The events get under 100 words in total. A decision gets about 30, and more if it would otherwise be unclear. Never drop or squeeze a decision to meet a limit.

1. **Opening.** One sentence: what needs them, or that nothing does.
2. **Events.** A useful picture goes first. Then one bullet for each thing they asked for, with its result and one state: finished, in progress, failed or unverified. For work in progress, say what it waits for and when you will check again. Mention defects you found and fixed on the way. If something still needs them, it is not finished.
3. **Short lines.** Up to three facts that change what they know or must do. Then one line on work you can still do without them, and one on processes: none hung, or how many.
4. **Decisions.** Put first whatever blocks other work or has a date. Ask the question, recommend an answer, and state any precondition and anything that cannot be undone. Identify each item by its number or link so they can answer "yes to 2".

Read [references/calls.md](references/calls.md) when one decision covers several items or they must choose between alternatives. Read [references/visuals.md](references/visuals.md) when screenshots exist or a picture would explain a change faster than text.

**Words.** Follow `kit-docs/unslop.md`. Describe what is different for users, not how you got there. Leave out commit ids, build numbers, paths, commands and test totals unless they need one to act. Name a branch, change request or agent by what it does, never by a nickname you made up while they were away.

> Weak: "Agent B rebased the retry branch, 212 tests green, a41f9c pushed."
>
> Better: "Failed card payments now retry by themselves. Finished, but not live: it needs your approval (decision 1)."

## Gotchas

- "Waiting for CI" is a claim about now. The run may have failed an hour ago, so look.
- An answer they gave in passing closes a decision. Search their messages before you list it as open.
- A helper agent's "done" is what it reported, not what you checked. Check it or mark it unverified.
- With ten or more decisions, the order matters more than the wording. Group those with the same answer into one, as `references/calls.md` shows.

## Done when

- The period starts at the right message, and every state and number was looked up in this turn or is marked unverified.
- The process check ran. The long form gives its result, the short form only when it found something.
- Every open decision is listed, including older ones, and the person can answer each without opening anything.
- Nothing was changed, except abandoned processes that you traced, ended by PID and mentioned.
