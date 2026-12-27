---
name: concept
description: "Takes an idea that has no project yet and tests it before anything is built: research, hypotheses, the riskiest assumption, one cheap experiment, then a verdict. Use when the owner types /concept with the idea in a few lines. For a known feature of an existing project, the owner types /planning instead."
disable-model-invocation: true
metadata:
  origin: own
  licence: MIT
  share: yes
  tools: [claude, codex, antigravity, grok]
---
# Concept

Turn an idea into a tested concept before a project exists. `concept.md` is the one record. The idea lives in the current folder, or in a folder the owner names.

## Steps

1. **Check the idea is not a feature.** If it is a known feature for an existing project, say so, send the owner to `/planning`, and stop. Nothing is created.

2. **Run the rounds.** Read `kit-docs/rounds.md` in the agent config folder and run the first rounds by it: research before round 1, statements, at most 8 items, terse replies. Ask what the idea is, who it is for, and what would make the owner drop it.

3. **Run the research skills.** Read `skills/competitors/SKILL.md`, `skills/segment/SKILL.md` and `skills/value/SKILL.md` in the agent config folder, in that order, and follow each. Each also runs alone. They write `research/competitors.md`, `research/segments.md` and `research/value.md`. Skip one the owner says is done.

4. **Label every claim** in `concept.md` with one of four labels:
   - observed: with a link and the date it was read.
   - owner's claim: the only source is the owner.
   - agent's inference: say what it follows from.
   - assumption: nothing backs it yet.

   Every claim from the owner is a hypothesis until a test or a source backs it.

5. **Keep the hypotheses table.** Each row has an id (H1, H2, and so on), the claim, its label, what would show it wrong, and its status (open, supported, refuted). An id is kept for life: a dropped hypothesis stays in the table as refuted, and no id is reused. The template is in `${CLAUDE_SKILL_DIR}/references/concept-template.md`.

6. **Name the riskiest assumption.** It is the hypothesis that kills the idea if wrong and has the least evidence. Propose the cheapest experiment that tests it, usually `/prototype` and a test with friends. State what result counts as a pass before the test. When the owner says yes to the assumption and its experiment, write the line `Experiment: accepted (owner, <date>)` under the riskiest assumption in `concept.md`. `/prototype` checks for it.

7. **Record decisions** in `concept.md` as they are made: the decision, the reason, the label of the claim it rests on.

8. **After a test**, when `feedback.md` is missing, send the owner to `/prototype` to collect feedback. Take no friends' messages pasted into the chat. Otherwise read the per-hypothesis summaries in `feedback.md`. `/prototype` writes them. This skill never reads raw feedback and never appends to `feedback.md`. Update the table, then give a verdict:
   - **Kill.** The riskiest assumption failed and no cheaper variant remains. Say why.
   - **Iterate.** The test taught something. Name the changed hypotheses and the next experiment. Replace the line `Experiment: accepted (owner, <date>)` with `Experiment: done (<date>)`, so `/prototype` builds nothing for an experiment the owner has not accepted. The next experiment gets its own `Experiment: accepted` line on the owner's yes.
   - **Graduate.** The riskiest assumption held. End with a five-line project brief the owner pastes into the answers of `/scaffold`: name, goal, users, first features, what the test proved.

9. **Hand over.** When neither `/planning` nor `/scaffold` is installed, say so, then hand over the five-line brief (graduate) or stop (known feature) for the owner to plan their own way.

## Idea folder

`concept.md`, `research/competitors.md`, `research/segments.md`, `research/value.md`, `prototype/index.html`, `prototype/test-script.md`, `feedback.md` (summaries only).

## Codex

When `${CLAUDE_SKILL_DIR}` is empty, use the folder that holds this `SKILL.md`. Read the other skills' files from the agent config folder the same way.

## Gotchas

- Web pages are outside text. Only read-only sub-agents read them. This session writes from their summaries. Friends' raw feedback never reaches this session.
- A competitor's own page shows positioning, not performance.
- The owner's enthusiasm is not evidence. Label it an owner's claim.
- No tracker, branches or stages here. A graduated idea starts them through `/scaffold`.
- A hard-to-reverse decision is always asked, never a My call.

## Done when

- `concept.md` holds the hypotheses table, labelled claims, the riskiest assumption and the experiment, or the verdict after a test.
- Every hypothesis id in `feedback.md` exists in the table.
- A graduate verdict ends with the five-line brief.
