---
name: writing-for-agents
description: "Write or repair text agents act on: AGENTS.md, CLAUDE.md, a README agents use, or a file these link to. Use when creating, reorganising or rewording one, or when an agent ignores or misreads part of it. Not for skills, including one that never triggers (write-great-skill), or text for customers."
metadata:
  origin: own
  licence: MIT
  share: yes
  tools: [claude, codex, antigravity, grok]
---

# Writing for agents

The agent that reads your text was not in the conversation that produced it. It has the text that was loaded, the files it chooses to open, and its tools.
- One instruction is ignored or misread: start at "Repair an instruction".
- A new file, or one that needs reorganising: start at "Write or reorganise a file".
- The text is a skill: use `write-great-skill`. Open [SKILL-MECHANICS.md](SKILL-MECHANICS.md) when you must decide whether an agent may start a skill, where skills keep shared facts, or whether to split one.

Before any edit, read the whole file and the files it links to.
## Repair an instruction

Get the request that failed, the folder it ran in and what the agent did. Check these in order and stop at the first cause you can show. Rewording comes fourth because it repairs none of the first three.

1. **Was it loaded?** Check that session, tool and folder against "How each tool finds files". If the rule sits behind a link, check whether the agent opened the link.
2. **Is it contradicted?** Search the user, repo and subfolder files for the same subject, then the later messages. Keep one version and delete the others.
3. **Is it buried?** Look for a rule in the middle of background text, or an exception far from its rule. Move it beside the work it governs and cut what surrounds it.
4. **Can it be acted on?** Ask what command, path or result would show that it was obeyed. If you cannot say, neither can the agent.
5. **Could the agent comply?** A rule to check the staging log fails when the agent has no access to staging. Grant the access, or say what to do without it.

For a misreading, also write down the reading the agent took. If the words allow it, change the words until they do not. An added "this is important" leaves both readings open.

## Write or reorganise a file

1. **List what the agent must do or know.** Take it from real tasks, corrections and incidents. Leave out what it can cheaply look up: scripts, configuration, folder listings, command help. Keep what the project cannot show: habits, reasons and traps.
2. **Place each item by who needs it.** If a mistake is possible in any session, put it in the file that always loads. If only one task needs it, put it in that task's file. If only one situation within the task needs it, link to it. Too much up front hides the main actions; too much behind links leaves needed facts unread.
3. **Give each rule one home.** Keep its meaning, reason and exceptions together there, and link from elsewhere.
4. **Choose the form.** Number actions that have an order. Use a table or list for facts to look up. A file may hold both, and a flat list of equal rules is fine as it is.
5. **Give each action an end test** the agent can run, covering every item. "Update the callers" invites stopping at three; "`rg oldName src` prints nothing" does not. Rules without steps can have one too: "check each changed file against every rule below".
6. **Say what to do.** Keep bans for real safety limits and put the allowed action beside each. Use the established term where one exists, spell it the same in files, prompts and code, and define any term of your own.
7. **Cut.** Remove what is out of date or off the subject. If a line is too weak to change anything, make it exact or delete it. If only true, useful lines remain and the file is still too long, move or divide it.

If an agent rushes one stage to reach the next, tighten that stage's end test first. If that fails, run the later stages in a separate session or subagent.

### Links

The words around a link decide whether it is opened. Name the situation once, then what the file gives. If a needed file stays unopened, repair those words first; copy the content in only when that fails.

## Repairs

**Too general to check**

> Before: Handle API errors consistently.
>
> After: Every failed request in `src/api/` returns `toProblem(error)`. The mobile app reads its `code` field, so a hand-built body breaks the app. Done when `rg 'status\((4|5)' src/api` matches only `problem.ts`.

**A link with no reason to open it**

> Before: See `docs/images.md` for more information.
>
> After: Before you add or replace a file in `public/img/`, read `docs/images.md`: size limits and the command that makes the small copies. The build checks neither.

**A trap hidden among facts the project already shows**

> Before: We use TypeScript. `npm run dev` starts the app and `npm run lint` lints it. Don't touch the client code.
>
> After: `src/client/` is generated. To change it, edit `openapi.yaml` and run `npm run client`; the next run erases hand edits.

## When text is the wrong tool

An instruction shapes a decision; it cannot guarantee a result. If one breach is unacceptable, or you are correcting the same thing a second time, propose a hook, lint rule, type, test or permission setting. Keep text for judgement: which of two designs fits, when to ask. Once a check exists, cut the text to what its error message leaves out.

## Prove the change

1. Start a fresh session in the same tool and folder. Give it the original kind of request, without mentioning the rule.
2. Do this at least three times with the old text and three with the new, from the same starting files. Compare what was done, not what the agent says it would do.
3. Test a deletion the same way: if behaviour holds without the line, leave it out.

Report the counts. If you did not run this, write "not tested in a fresh session".

## How each tool finds files

From vendor docs, December 2026. Check again if a session disagrees.

| | [Claude Code](https://code.claude.com/docs/en/memory) | [Codex](https://learn.chatgpt.com/docs/agent-configuration/agents-md) | [Antigravity](https://antigravity.google/docs/rules/) | [Grok Build](https://docs.x.ai/build/overview) |
|---|---|---|---|---|
| User | `~/.claude/CLAUDE.md` | `~/.codex/AGENTS.md` | `AGENTS.md` or `GEMINI.md` in `~/.gemini/` | `~/.grok/AGENTS.md`; also the Claude Code files under `~/.claude/` |
| Repo | `CLAUDE.md` from the working folder and those above; by default `AGENTS.md` only if none has a `CLAUDE.md` or `CLAUDE.local.md` | `AGENTS.md` from the repo root down to the working folder; `AGENTS.override.md` replaces it in its folder | `AGENTS.md`, `GEMINI.md` and `.agents/rules/*.md`, from the working folder up to the repo root | `AGENTS.md`, `CLAUDE.md` and `CLAUDE.local.md`, from the repo root down to the working folder, each of them |
| Subfolders below | When it works on a file there | Not loaded | Not loaded | When it reads, lists or edits a file there |
| Imports | `@path`, loaded in full with the file | None documented | `@[label](path)` inserts the file; `@path` only names it | None documented |
| Size | Aim for under 200 lines | 32 KiB in total by default | Cut after 24,000 bytes a file | No cap, nothing cut |
| See what loaded | `/context all` | Ask for a summary of its instructions | App: Plugins, Installed, Skills & Rules | `grok inspect` |

## Gotchas

- An import tidies a long file but saves no room, because it loads in full.
- A shorter wording can drop a condition. Copy commands, paths and safety limits exactly.
- An example is often copied whole, so every detail in it must be one you want repeated.

## Done when

- Each request in the task maps to a changed line, or to a cause outside the text that you reported.
- Every path, link and command in the edited text resolves or runs; one unsafe to run is checked against its source.
- A search for each rule's subject finds one home and no contradiction.
- Your report lists every rule removed or weakened, with its old wording, so the owner can object.
- Your report gives the fresh-session counts, or says the test was not run.
