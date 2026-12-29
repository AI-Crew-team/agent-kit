---
name: idea
description: "Files one idea in the project's tracker and nothing more. Use when the owner types /idea <text>, or says \"add this to the backlog\" or \"note this for later\" in so many words. Never use it for an agent's own finding: the finish line governs findings. Not for planning, sizing or starting the work."
metadata:
  tools: [claude, codex, antigravity, grok]
  origin: own
  licence: MIT
  share: yes
  reviewed: 2026-12-13
---

# Idea

You file the owner's idea as one tracker item, then go back to what the session was doing. The commands are the project's `tracker` keys in `agent-kit.json` (`kit-docs/project-adapter.md` in the agent config folder). Where this file is shorter, that file wins.

## Steps

1. Read the project's "Task tracking" section in the file its agents read, and the `agent-kit.json` that `kit-bin/stages/project-config` prints (it may be `private/agent-kit.json`; exit 1 means the project has none). Follow the project's filing rules there (a module label, a type, where the item goes). With no `tracker.new` key, check for the project's own `idea` skill file (`.claude/skills/idea/SKILL.md`): when it exists, read it and follow it instead of this file (the harness loads the kit's `idea` over a project's own, so this step is where the project's file takes over). Otherwise say that this folder has no tracker set up, and that a project may add its own `idea` skill file, and stop.
2. Everything in one `/idea` is one item, unless the owner asks for separate ones.
3. When the text does not say what the owner wants or why, ask at most two questions in one message. Otherwise ask none.
4. Search for a similar open item with `tracker.search`, on a few key words of the idea, not its whole text. Show up to three hits with their ids. On a hit, ask whether to file anyway. Without the key, say `no duplicate search: tracker.search is not set` and go on.
5. Write a title and a body of at most six lines: what the owner gets and why, and any detail a later session cannot guess (the page, the file, what was seen). No size, no spec, no Done when lines. Secrets, money figures, real people's names and anything from a `private/` folder stay out; a file under `private/` is named by path only.
6. File it with `tracker.new` (stdin: the title, then the body; the new id is the last stdout line) under the project's write mode, `tracker.writes`:
   - `auto`: file it.
   - `ask`: show the title and body and ask whether the session files it or the owner does. File nothing until the owner answers.
   - `never`: show the title and body for the owner to file. File nothing.
7. Tell the owner the id, the title and the link in one line, when the tracker gave them.
8. Go back to what the session was doing, or stop if it was doing nothing. Do not start on the idea, plan it or open files for it.

## Gotchas

- A `tracker.search` or `tracker.new` that exits non-zero: say what failed and file nothing twice. A failed write is not retried.
- The owner's words are the idea. Do not widen it, split it or add acceptance criteria.
- An agent that found a defect or a follow-up does not use this skill: `kit-docs/finish-line.md` says where a finding goes.
