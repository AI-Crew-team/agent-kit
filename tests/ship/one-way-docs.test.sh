#!/usr/bin/env bash
# The words of the rule "a one-way change whose effect starts in production merges into dev; the release asks". Its one home is
# kit/docs/blast-radius.md section 9; the auto-ship skill, the release skill, ship-workflow.md and stages.md point there.
# Text checks only: each one matches key tokens, not whole sentences.
source "$(dirname "$0")/../lib/lib.sh"
cd "$src" || exit 1
home_doc=kit/docs/blast-radius.md
auto=kit/skills/auto-ship/SKILL.md
release=kit/skills/release/SKILL.md
ship=kit/docs/ship-workflow.md
stages=kit/docs/stages.md
readonly GATE=one-way-ask
readonly GAP_TINY=30 GAP_SMALL=40 GAP_NEAR=60 GAP_SHORT=80 GAP=120 GAP_LONG=200   # how far apart two words of one sentence may stand
readonly SECTION=9
readonly EFFECT='One-way effect:'
readonly NEW_RULE="one-way-ask|One-way effect|release-items --one-way|cannot be undone\*\*|effect[^.]{0,60}(starts|only)[^.]{0,40}production"
readonly POINTS_HOME='blast-radius[^|]{0,60}section 9|section 9[^|]{0,60}blast-radius'
has() { grep -Eiq -- "$2" <<<"$3" || { echo "  $1: no match for /$2/"; fails=$((fails+1)); }; }
hasnt() { ! grep -Eiq -- "$2" <<<"$3" || { echo "  $1: still matches /$2/"; fails=$((fails+1)); }; }
flat() { tr '\n' ' ' <"$1" | tr -s ' \t'; }

# --- the home -------------------------------------------------------------------------------------------------------------------------
s9="$(awk -v head="^## ${SECTION}[.] " '/^## / { on = ($0 ~ head) } on' "$home_doc" | tr '\n' ' ' | tr -s ' \t')"
[ -n "$s9" ] || { echo "  $home_doc has no section 9"; fails=$((fails+1)); }
for word in production merge unclear; do
  contains "section 9: the line '$EFFECT $word'" "$EFFECT $word" "$s9"
done
contains "section 9 names the gate" "$GATE" "$s9"
has "section 9: the dev deploy counts as the merge" 'dev deploy' "$s9"
has "section 9: stored data, dev data included" 'dev data' "$s9"
has "section 9: real people" 'real people' "$s9"
has "section 9: money" 'money' "$s9"
has "section 9: a contract others already use" "contract[^.]{0,${GAP_SHORT}}(already|use)" "$s9"
has "section 9: a secret is replaced" 'secret' "$s9"
has "section 9: it asks when it cannot tell" 'cannot tell' "$s9"
has "section 9: no dev branch separate from production" "(no|without)[^.]{0,${GAP_TINY}}dev branch|dev branch[^.]{0,${GAP_NEAR}}production" "$s9"
has "section 9: the release shows it before the release word" "release[^.]{0,${GAP}}(shows|lists)[^.]{0,${GAP}}(word|before)|before[^.]{0,${GAP_SHORT}}release word" "$s9"
has "section 9: the strictest line counts" 'strictest' "$s9"

# --- the four texts point there ------------------------------------------------------------------------------------------------------
# One paragraph (one line, or one step) both speaks of the new rule and names its home.
for f in "$auto" "$release" "$ship" "$stages"; do
  grep -Eiq -- "$POINTS_HOME" < <(grep -Ei -- "$NEW_RULE" "$f") ||
    { echo "  $f: no paragraph on the new rule points at $home_doc section 9"; fails=$((fails+1)); }
done

# --- auto-ship: the gate ---------------------------------------------------------------------------------------------------------------
A="$(flat "$auto")"
has "auto-ship: the gate command and its flags" "kit-bin/ship/$GATE <N> --base <base> --head <head>" "$A"
has "auto-ship: exit 0 passes" "${GATE}[^.]{0,120}exits 0" "$A"
has "auto-ship: exit 1 is a blocker" "exit 1[^.]{0,${GAP_SMALL}}blocker" "$A"
has "auto-ship: the blocker says what a revert would not restore" "blocker.{0,${GAP_LONG}}revert would not restore" "$A"
has "auto-ship: no item id asks" "no item id[^.]{0,${GAP_LONG}}(ask|blocker)|(ask|blocker)[^.]{0,${GAP_LONG}}no item id" "$(grep -Ei -- "$GATE|one-way" "$auto" | tr '\n' ' ')"
has "auto-ship: the report says the release will ask" "report.{0,${GAP_LONG}}release will ask|release will ask.{0,${GAP_LONG}}report" "$A"
hasnt "auto-ship: the old gate is gone" 'The change is two-way' "$A"
hasnt "auto-ship: not every one-way change is a blocker" 'A one-way change is a blocker' "$A"

# --- ship-workflow: who writes the line ------------------------------------------------------------------------------------------------
W="$(flat "$ship")"
contains "ship-workflow: the line under the door" "$EFFECT" "$W"
has "ship-workflow: the lead writes it, the final reviewers are asked for it" "reviewer.{0,${GAP_LONG}}$EFFECT|$EFFECT.{0,${GAP_LONG}}reviewer" "$W"
has "ship-workflow: the strictest counts" 'strictest' "$W"

exit "$fails"
