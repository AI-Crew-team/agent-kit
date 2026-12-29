---
name: interview
description: Question the user in rounds until every choice that matters in their plan is made, and record the result; in a project the glossary and ADRs are updated too. Use when the user wants a plan, a choice or an early idea tested with hard questions and the answers kept, or says "ama", "ask me anything" or "interview me". For the same questions with nothing written, the user types /brainstorm.
disable-model-invocation: true
metadata:
  origin: own
  licence: MIT
  share: yes
  tools: [claude, codex, antigravity, grok]
  reviewed: 2026-12-12
---
# Interview

**In a project folder** (a repo or a working directory with docs), also call the Skill tool for `domain-modeling` first and follow it throughout: sharpen terms into the glossary and record hard-to-reverse decisions as ADRs as they settle.
With no project under you, skip it and save nothing.

**Run the interview by `kit-docs/rounds.md`** in the agent config folder. Read it now. It says what to read first, which decisions to ask now, how to send a round and read the reply, what goes under My calls, how to look up facts and how to close with the playback.

**In the playback, add the size** when the project sizes work: the size you propose, with the sign that decides it. After the user accepts the playback, set the size the way the project's rules say.

**The size.** Compare what was settled with the work's size, by the project's own definitions. Signs it is bigger: a new module, a new API or contract, a data migration, a break for any consumer (stored data and other apps count), or an unknown the interview could not close. Volume (lines, number of PRs) is not a sign. With none of these and nothing unknown left, it may be smaller. Between two sizes, propose the larger: a size too small skips the checks that come next.

**Then write every settled answer down**, your calls included, and every term with the owner's own word for it into the glossary (`domain-modeling`) before the session ends, where the work's brief keeps its decisions (the project's rules say where, for example a decisions list in the issue or spec). With no brief yet, write them to a notes file the user names, or that sits next to where the brief will live. A later session, and the `clarify` check, can then compare the brief with what was settled; an answer left only in this chat is lost when the session ends.

**Then hand over to `clarify`** when the interview was about work that will be built from a written brief and the work is of medium size or larger (M, L or XL when the project sizes work). Do it in this session, since `clarify` checks the brief against what this interview settled. It is typed only, so read `skills/clarify/SKILL.md` in the agent config folder and follow it. Smaller work, or an interview about a decision with no build: skip it unless the user asks.

## Gotchas

- An answer that stays only in the chat is gone when the session ends. A yes to the playback does not save it: write it down first.
- `rounds.md` covers the talk and forbids writing. The write steps are here, and they start after the playback is accepted. Written earlier, as they settle: glossary terms, ADRs, and the handoff file when a skill that started this interview keeps one (`planning` does).

## Done when

- The user accepted the playback.
- Every settled answer and every call of yours stands in the brief or the notes file, and each new term in the glossary. With no project under you, nothing was saved.
- `clarify` ran, or the work is too small for it, has no build, or has no written brief.
