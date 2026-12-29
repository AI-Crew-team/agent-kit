---
name: write-great-skill
description: "Write or repair an agent skill. Use when someone wants a new skill, wants a checklist, runbook or repeated prompt made into one, or has a skill that never triggers or starts at the wrong time. Not for AGENTS.md and similar files (writing-for-agents) or skill evals and benchmarks (skill-creator)."
model: opus
metadata:
  origin: own
  licence: MIT
  share: yes
  tools: [claude, codex, antigravity, grok]
---

# Write or repair a skill

A skill is a folder of instructions and scripts that an agent opens when a request matches its description. It should hold what the agent cannot work out alone. `<this-skill>` below is the folder that holds this file.

- Something is wrong with an existing skill: start at "Repair a skill".
- Someone wants a new one: first check that a skill fits, then follow the steps.

## Does it need a skill?

| What they have | Where it belongs |
|---|---|
| A rule for every conversation | The instruction file, through `writing-for-agents` |
| Something that must hold every time, without exception | A hook, a test or a permission setting |
| One command with nothing to decide | A script, or a line in the instruction file |
| A small addition to work an installed skill already covers | That skill |
| Repeatable work with local facts, an order or choices | A new skill |

If the answer is not a new skill, say so and propose the other home before you write anything.

## Repair a skill

Get the exact request that went wrong and what the agent did instead. Then follow the matching line.

- **It never starts.** Rule these out in order before you touch the wording:
  1. It is not installed where that session looks. Ask a session in the same folder which skills it has.
  2. Only a person may start it: `disable-model-invocation` in the frontmatter, or the policy in `agents/openai.yaml` for Codex.
  3. The frontmatter does not parse. Claude Code then loads the body without a description, so typing the name still works and hides the fault. `claude plugin validate <skills folder>` finds it.
  4. The description was dropped. Claude Code gives the whole listing about 1% of the context window and drops the least used skills' descriptions first. `/context` shows the size. Shorten or remove other skills.

  If none applies, redo step 2 with the words of the request that failed.
- **It starts too often.** Take the words that attracted the wrong request out of the description and name the skill that should have had it. If the right moment is a person's call, make it person-only.
- **It starts but is not followed.** Use "Repair an instruction" in `writing-for-agents`. If it was followed at first and then forgotten, move the main rules to the top. Claude Code does not read the file again on later turns, and after compaction it may keep only the start.

After any repair, do steps 5 to 7. The request that failed is the first one in the trial.

## Steps

In Codex, there is no kit checkout and no `claude` command: create a new folder `$CODEX_HOME/skills/<name>/` (default `~/.codex/skills/<name>/`), never write inside a folder there that links into the kit, and skip step 7. Codex ignores `disable-model-invocation`, so a person-only skill needs `agents/openai.yaml` with `allow_implicit_invocation: false` under `policy:`. OpenAI's documentation lists `~/.agents/skills/` instead, so if a new Codex session does not show the skill, move it there. Recent Codex versions list names without descriptions, so choose a name that says the job.

In Grok Build, the same holds with `$GROK_HOME/skills/<name>/` (default `~/.grok/skills/<name>/`) and step 7 skipped. Grok reads `disable-model-invocation` itself, so a person-only skill needs no other file there.

1. **Collect the material.** Ask one question per message and give the answer you would choose, so the person can just agree. If they handed you a document, or nobody is there to answer, take the answers from the material and write down what you assumed. Find out:
   - when the skill is wanted, with about five real requests in the person's own words
   - what you could not have known: commands, locations, order, names of systems, what usually goes wrong
   - what must never happen. Each answer has to appear in the finished skill
   - which parts are the same every time and which need a decision. In a subtitle job, shifting all timestamps by one offset is always the same; where to break a long line is a decision
   - whether it is for one repo or all of them ("Where it lives")
   - whether an agent may start it. [SKILL-MECHANICS.md](../writing-for-agents/SKILL-MECHANICS.md), "Invocation", explains how to choose

   Ask for the last time the work went wrong. It yields more than asking for the rules. Done when you could do the job without another question and each action is marked "same" or "decision".

2. **Write the description before the body.** An agent usually chooses by this text alone. State the job, then the situations and words that should start it, then the nearest requests it must refuse and who takes them. Use the person's words, even where the trade has a better term. For a person-only skill, write one plain line that says what it does.

   > Too thin: Helps with video subtitles.
   >
   > Works: Time and export subtitles for a finished video. Use when someone asks for captions or an SRT file, or says the text is out of sync. Not for translating subtitles (translate-copy).

   Done when you can point to the words in it that match each request from step 1.

3. **Build the folder.** Start from [skill-template.md](references/skill-template.md).
   - Write each decision as an instruction: the action, the exact command or location, and a result the agent can check. Say what tips the choice.
   - Turn work that is always the same into a script, because an agent carries out prose differently each time. If one existing command does it, write that command in the step.
   - A script stops at the first failure, checks its inputs and the starting state before it acts, and says what it is doing. If it touches anything outside the working copy, it only previews unless given a flag. The skill shows the preview to the person and waits for a yes.
   - Move material that only one step uses to its own file. Link to it from that step and say when to open it. Such a file links to no further ones.
   - List the known traps, starting with what must never happen.
   - Put no secret in any file. Scripts read them from the environment or the tool's own store.

   Done when each action from step 1 is in a step or a script, and each forbidden outcome is written down.

4. **Cut it.** Remove every line whose absence would change nothing, general advice first. Keep local facts, the order and the traps. `writing-for-agents` covers wording and end tests. Done when you can say, for each remaining line, what an agent would do differently without it.

5. **Check it.** Run each script's syntax check, then its help or preview. Test a push against a throwaway bare repository on this machine. Never try a script on the person's live accounts: read the command's help instead. Then run `node <this-skill>/scripts/check-skill.mjs <new-skill-folder>`. Done when it exits 0 and you have repaired or explained each warning.

6. **Agree it with the person.** Show the folder, the description and what each script does. Go through [review-checklist.md](references/review-checklist.md) together. Ask how they would phrase a request for this, before they reread the description. If their words are missing from it, return to step 2. Done when they approve it. With nobody there, list the open questions in your report.

7. **Try it** (Claude Code, and only if an agent may start it). Each request is a paid session on the person's account, so say how many you want to run and get a yes.
   - Make an empty scratch folder and copy the skill into its `.claude/skills/<name>/`. From there run `<this-skill>/scripts/fires.sh <name> "<request>" "<request>" "<request>" --not "<request>"`.
   - The first three requests should start it and must not name it. Take the last from the nearest neighbouring skill; an unrelated request proves little.
   - After a miss, change the description with the person's words and run all four again. `ERROR` means the session failed, which says nothing about the skill.
   - Then give one real task with a harmless result to a fresh session with the skill and to one without it. Compare what they produced. If there is no difference, the skill adds nothing yet: return to step 1. For larger measurements use `skill-creator`.

   Done when `fires.sh` prints `PASS` and the task's result is right with the skill.

## Where it lives

| Used in | Folder | How it gets there |
|---|---|---|
| One repo | `.claude/skills/<name>/` in that repo | Commit it with the repo |
| Every repo | `kit/skills/<name>/` in a clone of the kit repo (https://github.com/AI-Crew-team/agent-kit), with `origin`, `licence: MIT` and `share: yes` under `metadata:` | A kit release, after steps 5 to 7 |

In Claude Code, never write into a profile's own `skills/` folder. Codex and Grok are the exceptions described under "Steps".

Kit release: add a `CHANGELOG.md` line, commit on a branch and open a change request. When the owner has released it under a tag, run `kit/bin/update --profile <profile folder> --tag <tag>` for each profile. A profile installed from a clone reruns `kit/bin/install --profile <profile folder>`.

## Gotchas

- The skill reads well and nobody ever gets it: its description does not match what people type. Test the description before you polish the body.
- A trial session has six turns. If the global rules make it read other files first, it can run out before it reaches the skill, and `fires.sh` says so on that line. Run it again before you blame the description.
- The trial can test an old copy. A personal skill wins over a project skill of the same name, so if one is installed, set `FIRES_ONLY_PROJECT=1`. That also hides the personal skills it competes with, so copy the nearest neighbour into the scratch folder too.
- When a skill makes a mistake in use, add the symptom and cause to that skill's own gotchas the same day.
