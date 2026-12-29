# Recommend showing sessions in Lanify, and remind when a folder is not linked

[Plan](plan.md)

## Goal

Projects that use Lanify as their tracker show their sessions there. Today scaffold asks a neutral question, and says nothing when the `lanify` program is missing. A cloned project never runs scaffold, so nobody is asked at all.

## Scope

- The question "Show sessions" in both ways of scaffold: a new project, and one that gets the kit.
- A reminder when a session starts. It works in Claude Code, Codex, Antigravity and Grok.

## Decisions

- The question recommends yes and says why: "Without this, your sessions do not show on the Lanify board."
- A yes runs `~/.local/bin/lanify on` with `tracker.project` of `agent-kit.json`.
- Without the program, the kit says so and offers to run the connect command. It runs only after a yes. The Mac app is named as an option once it is released, never as a need.
- The reminder is one line with the command. It shows at most once in 7 days for each person and project, until the folder is linked or the person says no.
- Antigravity can't show a line of a hook without ending the turn. There the reminder must not interrupt work. When the trial finds no way to show it at the start, the kit's stage commands print it as their first line in Antigravity, with the same limit of 7 days.
- This item needs LAN-154 from the Lanify repository: `lanify on` with a key, and `lanify folder --json`. The gates of this repository can't see that, so the first slice checks it.
- The answer and the times of the reminder stay on the computer. They never go into the repository.
- The hand-over of scaffold also names the step "Connect the repository in Lanify", with a link.
- A project with another tracker sees none of this.

## Acceptance criteria

1. A new project and an adapted one get the recommendation, and a yes links the folder to the project's key.
2. Without the program the connect command is offered, and runs only after a yes.
3. The reminder shows in a clone whose folder is not linked, once in 7 days, in all four tools.
4. The reminder never ends or refuses a turn.
5. A linked folder, a no, and another tracker show nothing.
6. No answer changes the repository.

## Exclusions

- Changing anything in Lanify.
- Turning a folder on without asking.

## Manual checks

- The owner adds the kit to one existing AI-Crew project and reads the texts.
