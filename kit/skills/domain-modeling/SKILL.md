---
name: domain-modeling
description: Settle what a project's words mean and keep its glossary and decision records true. Use when the talk turns to what a term means, when one concept goes by several names or one word covers several concepts, when writing or changing GLOSSARY.md, or when recording, changing or replacing an ADR (architecture decision record). Not for database migrations or plain code renames.
metadata:
  origin: own
  licence: MIT
  share: yes
  tools: [claude, codex, antigravity, grok]
---

# Domain modeling

Agree with the owner on one exact meaning per project word, and write it down during the talk. Do the same for the few decisions that a later reader could not work out alone.

Use this to change the vocabulary or the recorded decisions. If you only need a word's meaning, read the glossary and go on with your task.

The examples here and in the two format files come from one invented project, software for an animal shelter.

## Why it goes in a file

The next session starts without this talk. Chat history is no archive in any tool. Claude Code, for one, deletes most transcripts without a message once they are older than `cleanupPeriodDays`, 30 days by default. A meaning that exists only in chat will be asked for again, or guessed.

## Where things live

Read the project's `AGENTS.md` first. If it names a place for the glossary or the decision records, use that place. If it is silent:

| The repo root has | Glossary | Decision records |
|---|---|---|
| `GLOSSARY-MAP.md` | the area's own file, linked from the map | `<area folder>/docs/adr/`; root `docs/adr/` for decisions that bind the whole system |
| no map | `GLOSSARY.md` at the root | `docs/adr/` at the root |

- Create a file or folder when you have its first entry to write, never in advance.
- In a git worktree, edit the copy in that worktree. The main checkout may be on another branch or in use by another session.
- Commit as the project's instructions say. If they are silent, commit without asking on a short-lived branch, and push only as the user's rules say. On a long-lived branch, wait until the owner asks.

## Working order

1. **Read what is recorded.** Read the whole glossary for the area, including the `_Avoid_` lines, and list the titles in the records folder. Open each record that touches the subject.
2. **List the words in play.** Collect the nouns, states and events that the owner, the docs and the code use for this subject. Mark each word that has no entry, differs from its entry, or shares its meaning with another word.
3. **Settle one word at a time.** Start with the word that other meanings depend on. See the next section.
4. **Write the entry now,** before you raise the next word. Use [GLOSSARY-FORMAT.md](GLOSSARY-FORMAT.md). If the owner speaks another language than the code's, put the owner's own word in the entry too.
5. **Follow the old word.** After a rename, put the old word on the `_Avoid_` line and search for it with `git grep -n -i -F -- "<old word>"`. Read each hit, because the same letters may carry an ordinary meaning. Correct the living docs that mean this concept, and leave accepted decision records as they were written. Report the places in code, and change them only if your task includes that.
6. **Look back for decisions.** Put each choice made in the talk through the test in [ADR-FORMAT.md](ADR-FORMAT.md). Most fail it, and then you write nothing.

## Settling a word

Look for these four problems:

- **The owner contradicts the glossary.** Say so at once. Give the recorded meaning and the one you just heard, and ask which holds. Do not wait for the end of the talk, since later answers build on the word.
- **The word is vague or does several jobs.** Name the concepts it may stand for, and recommend one exact word for the one meant here.
- **Two concepts touch.** Invent a specific situation that sits on the line between them. The answer shows where one stops.
- **The code disagrees with the owner.** Show the file and line next to what the owner said, and ask which is right. The code may have a bug, or the owner may remember an older rule. Never pick a side silently.

Ask so that one word can answer. Recommend a meaning, then give a situation that would come out differently under the other meaning:

> I suggest **Resident** means any animal the shelter is responsible for, wherever it sleeps. A kitten spends three weeks in a volunteer's home. Is it still a Resident? I recommend yes, because the shelter still pays its vet.

"What do you mean by resident?" is the weak form. It makes the owner write the definition and leaves the border unseen.

During an `interview`, `kit-docs/rounds.md` decides how questions are grouped and asked. The rest of this file still applies.

**Never invent a meaning.** If the owner is absent or unsure, write no entry. Name the open term in your reply, with the meanings it could have and what depends on the answer. How the code behaves is evidence to show the owner, not a settled meaning.

**One word may be right twice.** Two areas can each need the same word with its own meaning. Keep both, give each area its entry, and state the translation in the map. Splitting a repo into areas changes how people work in it, so propose that to the owner and never do it as a tidy-up.

## Recording a decision

- The owner made the decision in this talk and it passes the test: write the record, and tell the owner its number and title.
- You noticed an older decision, or one that is only implied by the code: ask first. You can see what was chosen, but you may be guessing why.
- The owner asks for a record that fails the test: say which condition fails, then do as the owner decides.

## Gotchas

- **A second glossary.** You found no `GLOSSARY.md` at the root and created one, while `AGENTS.md` named another path. Check there first.
- **A design document in disguise.** Table names, endpoints, requirements, open notes and build choices creep into entries. A glossary holds meanings only. Put the rest in the spec, the code or the tracker.
- **A record for a cheap choice.** If an afternoon's work would undo it, a record only adds reading.
- **Edits in the main checkout.** An absolute path copied from earlier output can point outside your worktree. Compare it with `git rev-parse --show-toplevel`.
- **A batch at the end.** By then the session may be cut off or the exact wording lost.

## Done when

- Every word settled in the talk is in the right glossary, and every word still open is named in your reply.
- No entry uses a word from an `_Avoid_` line as its term or in its meaning, unless the map gives that word a second meaning.
- Each new record names a rejected option and the reason it lost.
- `git diff --stat` and `git status --short` show the files you meant to change or create, and no others.
