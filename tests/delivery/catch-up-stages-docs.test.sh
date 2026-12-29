#!/usr/bin/env bash
# Stages and gates use catch-up: the text the stage skills, stages.md, the project adapter doc and the global rules must carry.
# Text checks only: each one matches key tokens, not whole sentences, so any sensible wording passes. The behaviour that scripts can
# show is tested in playtest-verdict, playtest-handoff, next-step, land-template, land-script-current and release-gate-ledger.
#
# What the text must say:
#  - /playtest step 8 and the check on the dev branch call catch-up instead of stopping; the merge-fix builder and reviewer are
#    allowed for the catch-up merge only; the tester reruns, on the Done when lines only, when the dev branch's new commits and the
#    item both touch runtime_paths; a failed line means `not ready` and nothing lands.
#  - stages.md: the Re-sync section becomes "red after catch-up only"; the owner table loses "runs it again to re-sync" and "says yes
#    to the archive".
#  - No stage's stop block shows a `Cleaned:` line (cleanup is silent). Each stage still cleans without asking (/build: merged slice
#    worktrees and recorded processes; /playtest: the integration worktree and the preview after the land; /release: handoff-archive
#    --apply without the dry-run question, a refusal is one line). The skills call kit-bin scripts (sweep, started stop, handoff-archive),
#    never loose `git worktree remove` or `kill`.
#  - A global rule: a session that commits while another may work in the same repo works in its own worktree and lands with catch-up.
#  - project-adapter.md: land.sh calls catch-up.
source "$(dirname "$0")/../lib/lib.sh"
readonly GAP_CLOSE=40
readonly GAP_PHRASE=60
readonly GAP_CLAUSE=120
readonly GAP_LONG_CLAUSE=160
readonly GAP_SENTENCE=200
readonly STEP_MERGE=8
readonly STAGE_LAND=3
readonly STAGE_AFTER_LAND=4
readonly RULES_LINES_CAP=40
readonly RULES_BYTES_CAP=4200
cd "$src" || exit 1
k=kit
play="$k/skills/playtest/SKILL.md"; asm="$k/skills/build/SKILL.md"; rel="$k/skills/release/SKILL.md"
st="$k/docs/stages.md"; adapter="$k/docs/project-adapter.md"
rules="$k/rules/AGENTS.global.md"; why="$k/rules/AGENTS.global.why.md"

has() { grep -Eiq -- "$2" <<<"$3" || { echo "  $1: no match for /$2/"; fails=$((fails+1)); }; }      # has LABEL ERE TEXT (case-insensitive)
hasnt() { ! grep -Eiq -- "$2" <<<"$3" || { echo "  $1: still matches /$2/"; fails=$((fails+1)); }; }
hasf() { grep -qF -- "$2" <<<"$3" || { echo "  $1: lacks '$2'"; fails=$((fails+1)); }; }            # has LABEL FIXED-TEXT TEXT
hasntf() { ! grep -qF -- "$2" <<<"$3" || { echo "  $1: still has '$2'"; fails=$((fails+1)); }; }
flat() { tr '\n' ' ' <"$1"; }
# section FILE START-REGEX END-REGEX: lines from the first START match up to (not including) the next END match
section() { S="$2" E="$3" awk 'BEGIN { s = ENVIRON["S"]; e = ENVIRON["E"] } $0 ~ s && !on { on = 1; print; next } on && $0 ~ e { exit } on { print }' "$1"; }
for f in "$play" "$asm" "$rel" "$st" "$adapter" "$rules" "$why"; do [ -f "$f" ] || { echo "  $f does not exist"; fails=$((fails+1)); }; done

P="$(flat "$play")"; A="$(flat "$asm")"; R="$(flat "$rel")"; S="$(flat "$st")"; AD="$(flat "$adapter")"
# a loose agent command: removing a worktree or killing a process by hand instead of through a kit-bin script
loose='git worktree remove|pkill|killall|(^|[^a-z-])kill (-[A-Z0-9]+ )?[$<0-9]'

# --- /playtest: catch-up instead of a stop ------------------------------------------------------------------------------------------------
intro="$(section "$play" '^The stages ran in another session' '^## ')"
inputs="$(section "$play" '^## Inputs' '^## Steps' | tr '\n' ' ')"
step8="$(grep -E "^$STEP_MERGE\. " "$play" | head -n 1)"
[ -n "$step8" ] || { echo "  playtest: no step 8"; fails=$((fails+1)); }
has "playtest inputs: the dev-branch check calls catch-up" 'catch-up' "$inputs"
has "playtest step 8: calls catch-up" 'kit-bin/landing/catch-up|`catch-up' "$step8"
hasnt "playtest inputs: a moved dev branch no longer sends the owner back to /build" 'tell the owner to run `?/build <N>`? again' "$inputs"
has "playtest step 8: with no code host and no change-request.md, the session writes it before the land command" 'no code host[^.]{0,'"$GAP_CLAUSE"'}no `change-request\.md`[^.]{0,'"$GAP_CLAUSE"'}write[^.]{0,'"$GAP_CLAUSE"'}in step[^.]{0,'"$GAP_CLAUSE"'}`playtest\.md`' "$step8"
has "playtest step 8: that write comes before the land command runs" 'Before the land command runs' "$step8"
has "playtest step 8: --check also catches a subject that is no Conventional Commits header" 'subject[^.]{0,'"$GAP_CLAUSE"'}Conventional Commits' "$step8"
has "project-adapter.md: the landing runs the commit-msg hook" 'commit-msg. hook' "$AD"
has "project-adapter.md: the path where catch-up called the script runs git's own commit hooks" 'catch-up called the script[^.]{0,'"$GAP_SENTENCE"'}commit hooks' "$AD"
has "project-adapter.md: pre-commit and pre-merge-commit do not run, on purpose" 'pre-commit[^.]{0,'"$GAP_PHRASE"'}pre-merge-commit[^.]{0,'"$GAP_PHRASE"'}do not run' "$AD"
hasnt "playtest step 8: a moved dev branch no longer stops with /build re-syncing" 're-syncs|stop, `?/build' "$step8"
# line 14: the merge-fix builder and reviewer are allowed for the catch-up merge only
has "playtest intro: a merge-fix builder is allowed" 'merge-fix' "$intro"
has "playtest intro: ...and a reviewer" 'reviewer' "$intro"
has "playtest intro: ...for the catch-up merge only" 'catch-up[^.]{0,'"$GAP_CLAUSE"'}only|only[^.]{0,'"$GAP_CLAUSE"'}catch-up' "$intro"
has "playtest intro: it still edits no code of its own" '(never|no|not)[^.]{0,'"$GAP_CLOSE"'}(edit|write)[^.]{0,'"$GAP_CLOSE"'}code|edits? no code|never edit' "$intro"
# the tester does the stale rows again, counting runtime_paths files (the proof-of-done rule replaced "both sides touch runtime_paths")
has "playtest: the tester reruns the stale rows, runtime_paths counting first" \
  '(rerun|re-run|run again|runs again|rechecks?)[^.]{0,'"$GAP_SENTENCE"'}runtime_paths|runtime_paths[^.]{0,'"$GAP_SENTENCE"'}(rerun|re-run|run again|runs again|rechecks?)' "$P"
has "playtest: only the Done when lines are rerun" 'Done when lines only|only (the |this item.s |the item.s )?Done when|Done when lines[^.]{0,'"$GAP_PHRASE"'}only' "$P"
# a failed line means not ready, and nothing lands
has "playtest: a failed rerun line means not ready" '(fail|red)[^.]{0,'"$GAP_CLAUSE"'}not ready|not ready[^.]{0,'"$GAP_CLAUSE"'}(fail|red)' "$P"
has "playtest: ...and nothing lands" 'nothing (lands|is landed|merges|is merged|gets merged)|never (lands?|merges?)|does not land|no land' "$P"

# --- stop blocks: no Cleaned: line, cleanup done by kit-bin scripts ---------------------------------------------------------------------------
for pair in "playtest:$play" "build:$asm" "release:$rel"; do
  n="${pair%%:*}"; f="${pair#*:}"
  hasntf "$n: the stop block carries no Cleaned: line" 'Cleaned:' "$(flat "$f")"
  hasnt "$n: no loose worktree removal or kill command" "$loose" "$(flat "$f")"
  has "$n: the cleanup goes through a kit-bin script" 'kit-bin/(landing/sweep|stages/started stop|landing/catch-up|landing/handoff-archive)' "$(flat "$f")"
done
hasf "build: recorded processes are stopped with started" 'kit-bin/stages/started stop' "$A"
hasf "playtest: the preview is stopped with started" 'kit-bin/stages/started stop' "$P"
hasntf "playtest: no Cleaned: line for the integration worktree and the preview" 'Cleaned:' "$P"
hasntf "build: no Cleaned: line for merged slice worktrees" 'Cleaned:' "$A"
has "build: no question is asked before cleaning" 'clean[^.]{0,'"$GAP_CLAUSE"'}(without asking|silently|no question|never ask)|(without asking|silently|no question)[^.]{0,'"$GAP_CLAUSE"'}clean' "$A"
has "playtest: no question is asked before cleaning" 'clean[^.]{0,'"$GAP_CLAUSE"'}(without asking|silently|no question|never ask)|(without asking|silently|no question)[^.]{0,'"$GAP_CLAUSE"'}clean' "$P"
# a worktree with uncommitted files, or an unmerged branch, is real work: named once, never deleted
has "playtest: real work is named, never deleted" 'uncommitted' "$P"

# --- /release: the archive runs without the dry-run question ------------------------------------------------------------------------------
hasf "release: archives with kit-bin/landing/handoff-archive --apply" 'kit-bin/landing/handoff-archive --apply' "$R"
hasntf "release: no archive checkpoint with a yes" '## release: archive' "$R"
hasnt "release: no dry run shown to the owner first" 'handoff-archive <N>`? \(a dry run\)|On the owner.s yes, run' "$R"
hasnt "release: the stop block no longer says it removed worktrees by hand" 'removed with `git worktree remove`' "$R"
has "release: a refusal is shown as one line" 'refus[^.]{0,'"$GAP_LONG_CLAUSE"'}one line|one line[^.]{0,'"$GAP_CLAUSE"'}refus' "$R"
has "release: the archive refusal leaves the folder as it is" 'refus[^.]{0,'"$GAP_SENTENCE"'}(leaves?|stays|as it is|changes nothing)' "$R"
has "release: sweeps what the release left" 'kit-bin/landing/sweep' "$R"

# --- /build: re-sync only after a red catch-up ------------------------------------------------------------------------------------------
hasnt "build: the dev branch moving is no longer a re-sync trigger" 'another item reached the dev branch since the handoff' "$A"
has "build: names catch-up" 'catch-up' "$A"

# --- stages.md -------------------------------------------------------------------------------------------------------------------------------
resync="$(section "$st" '^\*\*Re-sync' '^1\. ' | tr '\n' ' ')"
[ -n "$resync" ] || { echo "  stages.md: no **Re-sync** paragraph"; fails=$((fails+1)); }
has "stages.md Re-sync: names catch-up" 'catch-up' "$resync"
has "stages.md Re-sync: only after a red check" 'red' "$resync"
has "stages.md Re-sync: only" '(only|never otherwise|nothing else)' "$resync"
hasnt "stages.md Re-sync: a moved dev branch no longer stops /playtest" 'no longer an ancestor[^.]{0,'"$GAP_CLOSE"'}`?Head' "$resync"
hasntf "stages.md owner table: no 'runs it again to re-sync'" 'runs it again to re-sync' "$S"
hasntf "stages.md owner table: no 'says yes to the archive'" 'says yes to the archive' "$S"
stage3="$(section "$st" "^## Stage $STAGE_LAND" "^## Stage $STAGE_AFTER_LAND" | tr '\n' ' ')"
has "stages.md stage 3: lands through catch-up" 'catch-up' "$stage3"
hasnt "stages.md stage 3: no stop when the dev branch is not an ancestor of Head" 'stops when the dev branch is not an ancestor' "$stage3"
hasnt "stages.md stop-block rule: next-step no longer checks the dev branch is an ancestor of Head" 'that the dev branch is an ancestor of its `Head:`' "$S"
hasntf "stages.md: the stop block has no Cleaned: line" 'Cleaned:' "$S"
hasntf "stages.md: the session no longer removes worktrees with a loose command" 'git worktree remove' "$S"
hasnt "stages.md: the archive no longer waits for the owner's yes" 'handoff-archive --apply <N>` on the owner.s yes|on the owner.s yes \("Handoffs"\)' "$S"
has "stages.md: the archive runs by itself, a refusal is one line" 'refus[^.]{0,'"$GAP_LONG_CLAUSE"'}one line|one line[^.]{0,'"$GAP_CLAUSE"'}refus' "$S"

# --- project-adapter.md: land.sh calls catch-up -----------------------------------------------------------------------------------------------
has "project-adapter.md: land.sh calls catch-up --land squash" 'land\.sh[^.]{0,'"$GAP_SENTENCE"'}catch-up|catch-up[^.]{0,'"$GAP_SENTENCE"'}land\.sh' "$AD"
has "project-adapter.md: ... with --land squash" '--land squash' "$AD"
hasnt "project-adapter.md: land.sh is not said to land with a merge commit" 'does not follow the squash rule yet|lands with a merge commit' "$AD"
has "stages.md: the land command hands the landing to catch-up --land squash" 'catch-up --land squash' "$S"
hasnt "stages.md: no catch-up --land noff" '--land noff' "$S"
hasnt "project-adapter.md: the land.sh entry is no longer 'a later entry'" 'follows in a later entry' "$AD"
has "project-adapter.md: a land command that catch-up runs sees AGENT_KIT_CATCH_UP" 'AGENT_KIT_CATCH_UP' "$AD"

# --- finished worktrees go without the owner unless the machine setting says "none": each stage starts with sweep --landed, and so does a session that merged ---------------------
for f in "$k/skills/planning/SKILL.md" "$asm" "$play" "$rel"; do
  has "$f: starts with sweep --landed" 'Before anything else, run `kit-bin/landing/sweep --landed`' "$(section "$f" '^## (Inputs|Guard)' '^## (The|Steps)')"
  hasntf "$f: it no longer only lists them" 'only lists them' "$(grep -F 'Before anything else, run `kit-bin/landing/sweep --landed`' "$f")"
  has "$f: it removes them, and names the setting that turns it off" 'removes[^.]{0,'"$GAP_SENTENCE"'}none|none[^.]{0,'"$GAP_SENTENCE"'}(list|keeps|stays)' "$(grep -F 'Before anything else, run `kit-bin/landing/sweep --landed`' "$f")"
done
has "playtest step 8: sweep --landed after the merge" 'sweep --landed' "$step8"
ship="$(cat "$k/skills/auto-ship/SKILL.md" "$k/docs/ship-workflow.md")"
hasf "auto-ship: sweep --landed after the merge" 'kit-bin/landing/sweep --landed' "$ship"
hasf "stages.md: every stage runs it" 'kit-bin/landing/sweep --landed' "$S"
hasntf "auto-ship: it no longer only lists them" 'only lists them' "$ship"
hasf "project-adapter.md: documents --landed" '`--landed`' "$AD"
for f in "$st" "$k/docs/project-adapter.md" "$k/docs/new-machine.md" "$k/README.md" "$k/templates/project/AGENTS.md"; do
  hasf "$f: names the machine setting" 'remove_finished_worktrees' "$(cat "$f")"
done
cleanrule="$(grep -E '^- When a piece of work ends' "$rules")"
has "global rule: finished worktrees (merged, clean, unused) go" 'worktree[^.]*merged into the dev branch[^.]*no uncommitted files[^.]*nothing uses it' "$cleanrule"
hasnt "global rule: others no longer only when the settings say so" 'only when my settings say so|others only' "$cleanrule"
hasnt "global rule: no worktree of another session by default" 'whoever made it' "$cleanrule"
hasnt "global rule: no removal command for the owner" 'end with one `!` command' "$cleanrule"
hasnt "global rule: no ! command for an earlier session's leftover" 'earlier session' "$cleanrule"

# --- the global rule: its own worktree and catch-up, with evidence and within the budget -----------------------------------------------------
if [ -f "$rules" ] && [ -f "$why" ]; then
  rule="$(grep -E '^- ' "$rules" | grep -F 'catch-up' || true)"
  [ -n "$rule" ] || { echo "  global rules: no rule names catch-up"; fails=$((fails+1)); }
  has "global rule: works in its own worktree" 'worktree' "$rule"
  has "global rule: when another session may work in the same repo" '(another|other) session' "$rule"
  has "global rule: it commits" 'commit' "$rule"
  has "global rule: a session alone may work inline" '(alone|inline)' "$rule"
  [ "$(grep -cF 'catch-up' <<<"$rule")" -eq 1 ] || { echo "  global rules: the catch-up rule is not one bullet"; fails=$((fails+1)); }
  rows="$(awk '/^\|[ -]*\|/ && /---/ {t = 1; next} t && /^\|/' "$why")"
  has "global rules why: a row with the evidence for the catch-up rule" 'catch-up' "$rows"
  nb="$(grep -c '^- ' "$rules")"; nr="$(printf '%s\n' "$rows" | grep -c .)"
  [ "$nb" = "$nr" ] || { echo "  global rules: $nb bullets but $nr evidence rows (doctor needs them equal)"; fails=$((fails+1)); }
  lines="$(wc -l <"$rules" | tr -d ' ')"; bytes="$(wc -c <"$rules" | tr -d ' ')"
  lmax="$(jq -r '.global_rules_lines' "$k/budgets.json")"; bmax="$(jq -r '.global_rules_bytes' "$k/budgets.json")"
  [ "$lines" -le "$RULES_LINES_CAP" ] && [ "$lines" -le "$lmax" ] || { echo "  global rules: $lines lines, over the budget of $RULES_LINES_CAP"; fails=$((fails+1)); }
  [ "$bytes" -le "$RULES_BYTES_CAP" ] && [ "$bytes" -le "$bmax" ] || { echo "  global rules: $bytes bytes, over the budget of $RULES_BYTES_CAP"; fails=$((fails+1)); }
  [ "$lmax" -le "$RULES_LINES_CAP" ] && [ "$bmax" -le "$RULES_BYTES_CAP" ] || { echo "  kit/budgets.json: the global rules budget was raised ($lmax lines, $bmax bytes); shorten the wording instead"; fails=$((fails+1)); }
fi

exit "$fails"
