---
name: retro
description: "Look back on a hard session or a broken release. Use when the user types /retro: alone, to close a session that took far more effort than its task deserved, or with a release tag, when that release needed urgent fixes. Finds where agents struggled or a bug got past every stage, and proposes at most 7 ranked fixes: a deleted step, a check, a doc pointer or a reviewer standard. Transcripts go through a read-only agent. Proposes only; changes nothing before the owner picks. For mistakes repeated across many sessions, use /correct."
disable-model-invocation: true
metadata:
  origin: own
  licence: MIT
  share: yes
  reviewed: 2026-12-14
---

# Retro

Find why one session was hard, or why bugs reached one release, and propose the smallest changes to the repo or the kit that stop it next time. The job ends at a ranked list and the owner's pick. `/correct` is the other tool: it hunts mistakes repeated across many sessions; retro looks at one session or one release.

## Steps

1. **Pick the scope.**
   - No argument: this conversation. You already have it; skip steps 2 and 3 and collect the moments from it yourself. Use today's date wherever a step needs one.
   - A release tag (`/retro release-2026-12-03.1`): the range runs from the previous `release-*` tag to the last tag that fixed one of its issues. Read each tag's issues from its message: `git tag -l --format='%(contents)' <tag>`. An escape is an issue of the release that shows up again in a later tag, or a Bug whose Pointers say `Found in:` one of its issues. Read issues through the route the project's `AGENTS.md` allows (for example its own issue command rather than bare `gh`).

   Done when you can name the range and every escape, each with the tag that fixed it.

2. **List and extract the transcripts.** Run, with `<scratch>` in the session's scratchpad:

   ```
   scripts/sessions.sh --repo <path> --from <previous tag> --to <last fixing tag> [--siblings] \
     | scripts/extract.mjs --out <scratch>/retro
   ```

   Worktrees in the project's `.worktrees/` (the template's default) are found without a flag. Add `--siblings` only when the project builds in worktrees next to the main folder (for example `../<repo>-wt/`). `sessions.sh` keeps a transcript whose span overlaps the range and adds the parent session of each subagent it keeps. `extract.mjs` keeps owner messages, agent launches, result lines, final reports and failed tool calls, and drops tool output and fetched pages. Done when each listed transcript has an extract file, and the folder lines on stderr name the folders you expected.

3. **Collect the moments.** Start one `transcript-reader` agent with the extract files, the escapes from step 1 and the scope. It has only Read, Grep and Glob. Never give extracts or transcripts to an agent that can write. More than about 1 MB of extracts: start one reader per main session and its subagents. Meanwhile get the counts yourself:
   - `kit-bin/stages/stage-log`, then `kit-bin/stages/stage-log --report --since <first day of the range>`: rounds per change and the reviewer's fix-first rate. In a row, `result` holds `blocked`, `disputed` or `fix-first`.
   - `kit-bin/insights/tool-errors --since <first day of the range>`: tool errors grouped by kind.

   Done when every escape has the stage that missed it, or "no stage touched it", and each moment has a quote and its file.

4. **Find the causes.** Group the moments by cause, not by symptom: "the tester had no Playwright server and used headless Chromium by hand" is a cause; "the import broke" is a symptom. A cause counts with two moments, or with one escape. Done when every escape maps to a cause.

5. **Pick one fix per cause**, the first kind that works:
   1. Delete the step, line or tool that caused it.
   2. A check: a script refusal, a lint or a test that fails on the real past moment. Use the levels in `skills/correct/SKILL.md` step 3.
   3. A pointer: a fact the agent could not find goes into the doc it read first.
   4. A standard for the reviewer or tester agent, only for a judgement call.

   Name the file each fix lands in: the project (its `AGENTS.md`, workflow doc, scripts) or the kit (`kit/agents/`, `kit/skills/`, `kit/docs/`). "Be more careful" is not a fix. Done when every fix names a file and a kind.

6. **Report and stop.** At most 7 fixes, ranked: an escape to a release first, then owner time lost, then tokens. Use this shape for each:

   ```
   1. <cause, one sentence>  [escape | owner time | tokens]
      Evidence: <quote>, <file:line>; <second source>
      Fix: <kind> in <file>: <what changes>
   ```

   Then wait for the owner to say which fixes to take. Change nothing before that. Done when the owner has picked.

7. **Hand over the picks.**
   - Project fixes: one issue with a checklist, filed the way the project's `AGENTS.md` says.
   - Kit fixes: a kit commit never touches `brain/`, and it gets a `CHANGELOG.md` line (the `AGENTS.md` of https://github.com/AI-Crew-team/agent-kit).
   - A new check follows `correct` step 5: it fails once on the past moment. A new rule line follows `correct` step 6: it gets its `*.why.md` row.
   - Each fix the owner did not pick: one line in the noticed file of the project it belongs to, in the `finish-line.md` format: `YYYY-MM-DD | Improvement | found in retro <scope> | what, where`. A kit fix goes to the noticed file of the project whose release showed it.

   Done when every fix is filed, built or in a noticed file.

## Gotchas

- Transcripts hold owner data, and `kit/` is shareable. Quotes stay in the chat, or go into a note in the brain (private, never linked from `kit/`). Issue text, kit files, `CHANGELOG.md` lines, commit messages and noticed lines name the cause and the file, never figures, names, quotes from the owner, or anything from `private/`.
- A retro is not a blame list. A cause names a missing check, tool or fact, never "the agent was careless".
- A cause a check can enforce gets the check, not a new line in `AGENTS.md`: nothing fails when an agent skips a line.
- A ref in `--from` or `--to` means its commit's time, not its tag's time; a tag made minutes later leaves those minutes out. Use a date to widen the range.
- A session started in a subfolder of the repo (`repo/src`) has its own transcript folder, and `sessions.sh` skips it without `--siblings`.
- `extract.mjs` cuts each file at 80 KB. A reader that reports `[cut at 80 KB]` on a file that matters: rerun that file with `--cap 200`.
