---
name: brainstorm
description: Talk topics through in question rounds, in chat only. Use when the user types /brainstorm to go over several topics, clear up open points or have their reasoning challenged, with no document as the result. Asks the same rounds as the interview skill and writes nothing; a saved summary or a handoff document comes only when the user asks for one or says yes to the one offer at the end. To have the answers recorded in the brief, glossary and ADRs, the user types /interview.
disable-model-invocation: true
metadata:
  origin: own
  licence: MIT
  share: yes
  tools: [claude, codex, antigravity, grok]
  reviewed: 2026-12-11
---
# Brainstorm

An interview that stays in the chat.

1. **Read `kit-docs/rounds.md`** in the agent config folder and run the session by it, from the reading before round 1 to the playback. Read only that file from the interview skill. Its `SKILL.md` holds the write steps, and they do not apply here.

2. **List the topics** in your first message when the user brought more than one, numbered in the order they gave. Each topic has its own list of decisions. Work one topic until nothing on its list is open or the user moves on, then take the next. Question and call numbers run on across topics.

3. **Write nothing.** No file, no glossary entry, no ADR, no notes file, no memory, no brain note, no tracker item or comment, no commit, no published page. This holds in a project folder too. Every lookup goes to a read-only sub-agent. Set no size and start no follow-up skill.

4. **Play it back per topic**, as `rounds.md` says, in the chat. When the user stops a topic early, list what stayed open under its decisions.

5. **Offer to save once.** After the last playback is accepted, or when the user ends the session, add one line: "Do you want this saved: a summary for you, a handoff document for the next session, or both?" On a no, or no answer, write nothing and do not ask again.

6. **Write only on the user's word:** an answer to that offer that names what to save, or a request at any point in the session. Write what they named and nothing more.
   - **A summary** is for the user to read later. It holds every accepted playback (each decision, your calls, the answers that differ from your recommendation, what is out of scope, what stayed open) and, under each decision, the details the playback line leaves out: the reason, the facts a lookup found, the options turned down. Save it where the user says. When they name no place, ask where before you write.
   - **A handoff document** is for the agent that continues the work. Read `skills/handoff/SKILL.md` in the agent config folder and follow it. The document carries every accepted playback.

## Gotchas

- A request to save one thing ("put that in the brain", "add this to the glossary") covers that one thing. Write it, and keep step 3 for everything else.
- The user's yes to a playback is not a yes to a summary or a document. Only step 6 counts.
- A bare "yes" to the offer in step 5 does not say which. Ask "The summary, the handoff document, or both?" and write nothing until they answer.
- A finding that looks worth keeping is not a reason to write. Say it in the chat and let the offer in step 5 cover it.
- A lookup that needs a command that changes something waits: tell the user what it would change and ask.

## Done when

- Every topic has an accepted playback or a list of what stayed open.
- `git status` shows no change from this session, apart from what the user asked for by name.
- The offer to save was made at most once, and every file written is one the user named.
