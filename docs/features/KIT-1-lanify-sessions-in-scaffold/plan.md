# Recommend showing sessions in Lanify, and remind when a folder is not linked

Item: KIT-1
Size: M
Parent: none
Integration branch: feat/KIT-1-lanify-sessions-in-scaffold
Door: two-way
Mutation: default
After: nothing

Read [the spec](spec.md) first. It holds the decisions of the owner.

## Slices

- KIT-1.1 The question, the missing program, and the hand-over line. After: nothing
  `kit/skills/scaffold/references/options.md` holds the shared text. `SKILL.md` and `references/adapt.md` point to it.
  Start after the shared feature docs have landed, because they change the same interviews, and after LAN-154 has landed in Lanify. Check it with `lanify folder --json` from a build of its develop branch. Stop when the command is not known.
- KIT-1.2 The reminder at the start of a session. After: KIT-1.1
  `kit/hooks/update-check` is the pattern for Claude Code. It is not registered in the other three, whose settings files hold only the command guard, so each needs its own entry. Try first how Antigravity can show a line.
  Ask `lanify folder --json`, which reads local files only. `lanify status` calls the server and says nothing about the folder.
  No network and no wait: with no answer within a second, show nothing.

## Build order

1. KIT-1.1
2. KIT-1.2

## Proof

1. A new project and an adapted one get the recommendation, and a yes links the folder to the project's key.
   Proof: test | both ways of scaffold with a stand-in for `lanify` | the text, and one call `on LAN`
2. Without the program the connect command is offered, and runs only after a yes.
   Proof: test | both answers with no `lanify` on the computer | one run after yes, none after no
3. The reminder shows in a clone whose folder is not linked, once in 7 days, in all four tools.
   Proof: test | start sessions on day 0, 1 and 8 in each tool | a line on day 0 and day 8, at the start of the session, or in Antigravity with the first stage command when the trial says so
4. The reminder never ends or refuses a turn.
   Proof: test | the first prompt after the reminder, in each tool | the model answers it
5. A linked folder, a no, and another tracker show nothing.
   Proof: test | start a session in each case | no line
6. No answer changes the repository.
   Proof: test | run each case and read `git status` | clean

## Must not break

B1. Projects with the file tracker or another one.
   Proof: test | the scaffold tests | unchanged
B2. The start of a session stays fast.
   Proof: test | time the hook in a linked folder | under a second

## Release exceptions

- Needs a released connector that knows `lanify on` with a key. With an older one, the kit calls `lanify on` without it and shows no reminder.
- The release checks that a Lanify release with LAN-154 is out.
