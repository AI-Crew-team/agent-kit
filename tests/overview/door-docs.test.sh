#!/usr/bin/env bash
# The overview shows the door, the text: the reference's steps and "Finished when" name the door and `--handoff`, the
# report JSON reference documents `door`, /playtest and the stage doc make the overview with `--handoff <handoff folder>` (and no
# `--reviewed`). The code is tested in door.test.sh. Text checks only: each one matches key
# tokens (case-insensitive, whitespace-tolerant), not whole sentences.
source "$(dirname "$0")/../lib/lib.sh"
cd "$src" || exit 1
readonly STEP_CREATE=1
readonly STEP_AFTER_CREATE=2
readonly STEP_REPORT=6
readonly GAP_READ=200

skill="kit/skills/playtest/references/overview.md"; cfg="kit/skills/playtest/references/config.md"
play="kit/skills/playtest/SKILL.md"; stages="kit/docs/stages.md"

has() {   # has LABEL ERE TEXT: TEXT matches the extended regex (case-insensitive)
  grep -Eiq -- "$2" <<<"$3" || { echo "  $1: no match for /$2/"; fails=$((fails+1)); }
}
hasnt() {   # hasnt LABEL ERE TEXT: TEXT does not match
  ! grep -Eiq -- "$2" <<<"$3" || { echo "  $1: still matches /$2/"; fails=$((fails+1)); }
}
# section FILE START-REGEX END-REGEX: the lines from the first match of START up to (not including) the next match of END.
section() { S="$2" E="$3" awk 'BEGIN { s = ENVIRON["S"]; e = ENVIRON["E"] } $0 ~ s && !on { on = 1; print; next } on && $0 ~ e { exit } on { print }' "$1"; }   # patterns via ENVIRON: awk -v strips backslashes on macOS
flat() { tr '\n' ' ' <<<"$1" | tr -s ' \t'; }                    # text on one line, runs of blanks squeezed, for a phrase that wraps
bullet() {   # bullet FILE ERE: the list item (or paragraph) that holds the first line matching ERE, up to the next item, heading or blank line
  S="$2" awk 'BEGIN { s = ENVIRON["S"] } !on && $0 ~ s { on = 1; print; next } on && (/^[-*] / || /^#/ || /^[0-9]+\. / || /^[ \t]*$/) { exit } on { print }' "$1"
}

for f in "$skill" "$cfg" "$play" "$stages"; do
  [ -f "$f" ] || { echo "  $f does not exist"; fails=$((fails+1)); }
done

# --- 1. the tour skill: step 1 (the arguments), step 6 (the report), Finished when ---------------------------------------------------------------
s1="$(flat "$(section "$skill" "^## Step ${STEP_CREATE}:" "^## Step ${STEP_AFTER_CREATE}:")")"
has "skill step 1: names --handoff" '--handoff' "$s1"
has "skill step 1: names the door" '\bdoor\b' "$s1"
has "skill step 1: the door is read from the handoff folder's files" "(read|reads)[^.]{0,$GAP_READ}(files?|item\.md|review)" "$s1"
has "skill step 1: from item.md" 'item\.md' "$s1"
has "skill step 1: from the slices' review files" 'review-N\.md|review file' "$s1"
has "skill step 1: the JSON holds door" '(json|`door`)' "$s1"
has "skill step 1: the model writes no door" 'not written by the model' "$s1"
s7="$(flat "$(section "$skill" "^## Step ${STEP_REPORT}: Report" '^## What the page cannot show')")"
has "skill step 6: the report names the door" '\bdoor\b' "$s7"
has "skill step 6: the item's door" 'item' "$s7"
has "skill step 6: a one-way slice" 'one-way' "$s7"
done_="$(flat "$(section "$skill" '^## Finished when' '^## ')")"
has "skill Finished when: names the door" '\bdoor\b' "$done_"
has "skill Finished when: the item's door" 'item' "$done_"
has "skill Finished when: a one-way slice" 'one-way' "$done_"
has "skill Finished when: --handoff gives the JSON door and the page's section" '--handoff' "$done_"
has "skill: the page section is called Can it be undone" 'Can it be undone' "$(flat "$(/bin/cat "$skill" 2>/dev/null)")"

# --- 2. config.md: the report JSON section documents `door` ---------------------------------------------------------------------------------
rj="$(flat "$(section "$cfg" '^## The report file' '^## In CI')")"
has "config: the report JSON section names the door field" '`door`' "$rj"
has "config: door holds the item" '\bitem\b' "$rj"
has "config: door holds the slices" 'slices' "$rj"
has "config: a slice's candidates" 'candidates' "$rj"
has "config: door holds problems" 'problems' "$rj"
has "config: door comes from --handoff, and is absent without it" '--handoff' "$rj"
has "config: one-way or two-way" 'one-way' "$rj"
has "config: playtest or guess source" 'guess' "$rj"

# --- 3. the arguments in /playtest and in stages.md: --handoff always, never --reviewed (the overview runs no review) ----------------------
line='--git <base>...<integration branch> --spec <spec> --handoff <handoff folder>'
grep -qF -- "$line" "$play" || { echo "  $play: the overview arguments with --handoff are not there"; fails=$((fails+1)); }
n="$(grep -c -- '--reviewed' "$play")"
[ "$n" = 0 ] || { echo "  $play: still names --reviewed ($n times)"; fails=$((fails+1)); }
tb="$(flat "$(bullet "$stages" '^- \*\*The overview\.\*\*')")"
[ -n "$tb" ] || { echo "  $stages: no '- **The overview.**' bullet"; fails=$((fails+1)); }
has "stages overview bullet: the line carries --handoff <handoff folder> after --spec <spec>" '--spec <spec> --handoff <handoff folder>' "$tb"
hasnt "stages overview bullet: no --reviewed" '--reviewed' "$tb"

exit "$fails"
