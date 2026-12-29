---
name: fresh-review
description: "Fresh-agent review of a proposal, plan or notes. Use when the owner types /fresh-review or wants a separate, fresh or second-opinion review of what the session proposed, found, planned or wrote before acting on it. A read-only Claude agent (and, if one is installed and the owner names it or says yes, another vendor's agent) gets the artifact and what it must satisfy, never the session's reasoning; the session checks each finding before acting. Not for a built change (the reviewer agent), a brief's gaps (clarify) or breaking tests (adversarial-tester)."
disable-model-invocation: true
metadata:
  origin: own
  licence: MIT
  share: yes
  reviewed: 2026-12-08
---

# Fresh review

The session that wrote something reads its own gaps as filled. A fresh agent does not. Run this from the main session, and change nothing until the owner has seen the result.

Text after the command can name what to review and the reviewers: `/fresh-review the plan above on strong`, `/fresh-review top`, `/fresh-review with codex`. Without an artifact named, review the last thing the session proposed, found, planned or wrote, and say which one.

A reviewer counts as named only when its name follows "on" or "with", or is the whole text (`/fresh-review top`). A tier, model or CLI name anywhere else describes the artifact. A named reviewer settles who reviews, with no question:
- A tier (`light`, `standard`, `strong`, `top`) or a Claude model word, which maps to its tier (Haiku light, Sonnet standard, Opus strong, Fable top; a full model id is used as given): only a Claude agent runs, on that tier's model from `kit-bin/models/tier <tier>` (left out of the call when it prints nothing).
- Another vendor's CLI (codex, agy for Gemini, grok for Grok Build, opencode): naming it is the owner's yes for this run. The Claude agent runs too, on the tier named, else the one step 4 picks.
- A word after "on" or "with" that matches no model or CLI: ask what was meant.

## Steps

1. **Name the artifact and the contract.** The artifact is what the owner will act on: the proposal, plan, findings, notes or diff. The contract is what it must satisfy: the owner's request in the owner's words, and the rules, decisions and files it rests on. Save the artifact unedited, as the owner saw it, to a file in the session's scratchpad. Done when both are written down; with no contract, ask the owner what to judge it against.

2. **Write the brief** to a second scratchpad file:
   - The artifact's path. Call it "the proposal", never "my proposal", and pass every point of it.
   - The contract, as file paths where files exist.
   - Each fact the artifact rests on, marked as a claim to check. Name the ones nobody tested.
   - Never: why the session thinks it is right, how sure it is, the verdict it expects, the session's history.
   - The review instruction from `kit-docs/review-bar.md` in the agent config folder, word for word.

3. **Pick the reviewers.** If the command text named a reviewer, use it and ask nothing. If it named another vendor's CLI, run `scripts/providers.sh` to confirm it is installed. A missing one is reported, never installed, and the Claude review still runs. If the text named no reviewer, run `scripts/providers.sh`. If it lists another vendor's agent CLI, ask the owner, naming the CLI: "Also review with codex? The artifact and brief leave this machine." Done when the reviewers are settled, or the script printed `none`.

4. **Run the Claude review.** Start one general-purpose agent with the brief, never the `reviewer` agent (its report is for a built change). Model: the tier the owner named, else the `top` tier when the result is hard to undo, else the `strong` tier; pass the model `kit-bin/models/tier <tier>` prints, and leave `model` out when it prints nothing.

5. **Run the other vendor's review** only after the owner's yes in step 3 or a CLI named in the command text, and alongside step 4. Read the CLI's `--help` and pick its read-only mode: `codex exec --sandbox read-only`; for `agy` and `grok`, the plan or read-only mode their `--help` names, and no run when they have none. Show the owner the exact command and run it without waiting for another yes. Give it the brief file's contents, never pasted into a shell-quoted string by hand. A missing or failing CLI is reported, never installed or skipped silently.

6. **Check before you act.** Open the file or run the command behind each finding you will act on. Then sort it:
   - It fails the bar in `review-bar.md` (no place, no consequence, or acting on it changes nothing): drop it and count it.
   - It holds: change the artifact.
   - It holds, but the fix costs more than it saves: keep the artifact and tell the owner.
   - It does not hold: say what the file shows.
   - It came from a gap in the brief: fix the contract, not the artifact.

7. **Report to the owner:** what the review would change, what you rejected and why, how many findings you dropped as below the bar, and which findings you checked yourself. When two reviewers ran, say where they agree and where they differ. Apply nothing before the owner's yes.

8. **Rounds.** Run again only after the artifact changed, with a new agent. After the third round, stop and ask the owner before each further one; a further round runs on the `standard` tier unless the owner names another.

## Gotchas

- "Is this good?" gets a yes. Ask for problems.
- A list of things to look for narrows the search. The instruction names kinds of failure, not places to look; keep it that way.
- "Find what is wrong" with no bar gets a long list every time. The bar in `review-bar.md` and "zero findings is a full answer" stop the padding; don't drop them from the brief.
- A fresh agent lacks context and can be wrong. A finding you did not check is a claim.
- An external CLI's print mode may have write and shell access. Run it only in its read-only mode.
- Each external run needs its own yes: the artifact, the brief and the flags change between runs. A CLI named in this run's command text is that yes; one named in an earlier run is not.
- No secrets in the artifact or the brief. They are sent to another agent, and possibly another vendor.
