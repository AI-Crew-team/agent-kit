# Concept template

Sections of `concept.md`, in order.

1. **Idea.** Two or three sentences, in the owner's words.
2. **Decisions.** Decision, reason, label of the claim it rests on.
3. **Hypotheses.**

   | Id | Claim | Label | Wrong if | Status |
   |---|---|---|---|---|
   | H1 | | owner's claim | | open |

   Labels: observed (link, read date), owner's claim, agent's inference, assumption. Status: open, supported, refuted. Ids are never reused.
4. **Riskiest assumption.** The hypothesis id, why it is the riskiest, the experiment, the pass result stated before the test. Then, once the owner agrees: `Experiment: accepted (owner, <date>)`. After an Iterate verdict that line becomes `Experiment: done (<date>)`, and the next experiment gets a new `Experiment: accepted` line.
5. **Research.** One line per file in `research/` with its main finding.
6. **Test results.** Per hypothesis id, from `feedback.md`.
7. **Verdict.** Kill, iterate or graduate, with the reason.
8. **Project brief (graduate only).** Five lines: name, goal, users, first features, what the test proved.
