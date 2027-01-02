#!/usr/bin/env bash
# The docs on doors: every item says whether a merge can be undone ("Door: one-way" or "Door: two-way"). The kit's docs, agent and
# skills carry the commands, headings and line formats that make it work: blast-radius.md section 9, the one_way_paths adapter
# key, the four writers of the door in stages.md, the change request's `## Can it be undone`, the reviewer's Door check, the
# intake guess in /planning and /build, and /playtest's combined door. Text checks only: each one matches key tokens
# (case-insensitive, whitespace-tolerant), not whole sentences, so any sensible wording passes.
source "$(dirname "$0")/../lib/lib.sh"
readonly RE_DOC_SECTION_2='2\. '
readonly RE_DOC_DOOR_HEADING='^## 9\. One-way or two-way door'
readonly RE_DOC_SECTION_3='3\. '
readonly RE_DOC_SECTION_4_GREP='4\. What a text search misses'
readonly RE_DOC_SECTION_5='5\. '
readonly RE_DOC_SECTION_6='6\. '
readonly RE_DOC_SECTION_7='7\. '
readonly RE_DOC_SECTION_8_OUTSIDE_TEXT='8\. Text written by others'
readonly RE_HEADING_8='^## 8\. '
readonly RE_HEADING_9_DOOR="$RE_DOC_DOOR_HEADING"
readonly RE_DOC_9_ONE_WAY_CHANGE='if you revert the commits, does the earlier state[^?]*come back[^?]*\? If yes[^.]*two-way\. If not[^.]*one-way'
readonly RE_DOC_9_EVERYTHING_ELSE_TWO='everything else[^.]{0,40}two-way|two-way[^.]{0,60}everything else'
readonly RE_DOC_9_FULL_BLAST_RADIUS='(full|in full|steps 2 to 7|2 to 7)'
readonly FENCE_STOP=1 FENCE_TWO_WAY=2 FENCE_ONE_WAY=3
readonly RE_DOC_9_ASKS_REVIEW='owner, who reads the overview and tries the change'
readonly RE_HEADING_STAGE_2='^## Stage 2'
readonly RE_HEADING_STAGE_3='^## Stage 3'
readonly RE_HEADING_STAGE_4='^## Stage 4'
readonly RE_STAGES_DOOR_GUESS_DOES_NOT='door.{0,250}(tracker\.size|independent|whoever|regardless)|(independent|whoever|regardless).{0,200}door'
readonly RE_STAGES_REVIEWER_JUDGES_EACH_SLICE='reviewer.{0,250}door|door.{0,250}reviewer'
readonly RE_STAGES_BUILD_WRITES_GUESS_FOR='(/build|XS).{0,250}(XS|S).{0,250}Door|Door.{0,250}(XS and S|XS or S)'
readonly RE_STAGES_3_LAND_GATE_REVIEW='no[^.]{0,30}Door|Door:? line'
readonly RE_STAGES_ONE_WAY_ITEM_GETS='one-way item[^.]{0,120}overview is opened[^.]{0,120}review'
readonly RE_REVIEWER_STEP_2_HEADING='^2\. \*\*Check'
readonly RE_REVIEWER_STEP_3_HEADING='^3\. \*\*On risk paths'
readonly RE_REVIEWER_STEP_2_SLICE_THAT='guess.{0,250}(blocker|note)|(blocker|note).{0,200}guess'
readonly RE_REVIEWER_STEP_2_NAMES_BLAST='steps 2 to 7|2 to 7|in full'
readonly RE_PLAYTEST_STEP_2_HEADING='^2\. \*\*Quick look'
readonly RE_PLAYTEST_STEP_1_ANY_ONE='any[^.]{0,80}one-way|one-way[^.]{0,80}any'
readonly RE_PLAYTEST_STEP_3_HEADING='^3\. \*\*Hands-on'
readonly RE_PLAYTEST_STEP_7_HEADING='^7\. \*\*Stop block'
readonly RE_PLAYTEST_STOP_DOOR_LINE='^Door: \*\*<one-way .*two-way>\*\*$'
readonly RE_PLAYTEST_STEP_8_HEADING='^8\. \*\*Merge'
readonly RE_PLAYTEST_STEP_4='^4\. \*\*Mutation' RE_PLAYTEST_STEP_5='^5\. \*\*Verdict' RE_PLAYTEST_STEP_6='^6\. \*\*Summary' RE_PLAYTEST_STEP_9='^9\. \*\*Settle'
readonly RE_GATE_INTEGRATION_BASE='mutation-gate[^.`]{0,40}--base <integration'
readonly RE_TABLE_INTEGRATION_BASE='(--base|base)[^|]{0,30}integration branch'
readonly OLD_CUTOFF_TEXT='24 Dec'
readonly HEADING_EXAMPLES='## Examples'
readonly HEADING_CAN_UNDO='## Can it be undone'
cd "$src" || exit 1

doc="kit/docs/blast-radius.md"; adapter="kit/docs/project-adapter.md"; stages="kit/docs/stages.md"; cr="kit/docs/change-requests.md"
reviewer="kit/agents/reviewer.md"; plan="kit/skills/planning/SKILL.md"; build="kit/skills/build/SKILL.md"; play="kit/skills/playtest/SKILL.md"

has() {   # has LABEL ERE TEXT: TEXT matches the extended regex (case-insensitive)
  grep -Eiq -- "$2" <<<"$3" || { echo "  $1: no match for /$2/"; fails=$((fails+1)); }
}
hasnt() {   # hasnt LABEL ERE TEXT: TEXT does not match
  ! grep -Eiq -- "$2" <<<"$3" || { echo "  $1: still matches /$2/"; fails=$((fails+1)); }
}
# section FILE START-REGEX END-REGEX: the lines from the first match of START up to (not including) the next match of END.
section() { S="$2" E="$3" awk 'BEGIN { s = ENVIRON["S"]; e = ENVIRON["E"] } $0 ~ s && !on { on = 1; print; next } on && $0 ~ e { exit } on { print }' "$1"; }   # patterns via ENVIRON: awk -v strips backslashes on macOS
flat() { tr '\n' ' ' <<<"$1" | tr -s ' \t'; }                    # text on one line, runs of blanks squeezed, for a phrase that wraps
fflat() { flat "$(/bin/cat "$1" 2>/dev/null)"; }                  # a whole file, flattened
lineno() { grep -nEi -m1 -- "$2" "$1" | cut -d: -f1; }            # lineno FILE ERE: the first line number that matches, or nothing
bullet() {   # bullet FILE ERE: the list item (or paragraph) that holds the first line matching ERE, up to the next item, heading or blank line
  S="$2" awk 'BEGIN { s = ENVIRON["S"] } !on && $0 ~ s { on = 1; print; next } on && (/^[-*] / || /^#/ || /^[0-9]+\. / || /^[ \t]*$/) { exit } on { print }' "$1"
}

for f in "$doc" "$adapter" "$stages" "$cr" "$reviewer" "$plan" "$build" "$play"; do
  [ -f "$f" ] || { echo "  $f does not exist"; fails=$((fails+1)); }
done

# --- 1. blast-radius.md: section 9, the one home of the definition ---------------------------------------------------------------------------
l9="$(lineno "$doc" "$RE_DOC_DOOR_HEADING")"
[ -n "$l9" ] || { echo "  doc: no heading '## 9. One-way or two-way door'"; fails=$((fails+1)); }
for n in '1\. Order of work' "$RE_DOC_SECTION_2" "$RE_DOC_SECTION_3" "$RE_DOC_SECTION_4_GREP" "$RE_DOC_SECTION_5" "$RE_DOC_SECTION_6" "$RE_DOC_SECTION_7" "$RE_DOC_SECTION_8_OUTSIDE_TEXT"; do
  [ -n "$(lineno "$doc" "^## $n")" ] || { echo "  doc: heading '## $n' is gone: sections 1 to 8 keep their numbers"; fails=$((fails+1)); }
done
l8="$(lineno "$doc" "$RE_HEADING_8")"
{ [ -n "$l9" ] && [ -n "$l8" ] && [ "$l9" -gt "$l8" ]; } || { echo "  doc: section 9 does not come after section 8"; fails=$((fails+1)); }
s9="$(flat "$(section "$doc" "$RE_HEADING_9_DOOR" '^## ')")"
has "doc 9: a one-way change is one a revert does not undo" "$RE_DOC_9_ONE_WAY_CHANGE" "$s9"
has "doc 9: stored data (a migration that drops a column)" '(stored data|migration|column)' "$s9"
has "doc 9: sending something out (email, notification, webhook)" '(email|notification|webhook)' "$s9"
has "doc 9: moving money" 'money' "$s9"
has "doc 9: publishing a contract other code reads" 'contract' "$s9"
has "doc 9: rotating secrets or signing users out" '(secret|sign(ing)? users? out)' "$s9"
has "doc 9: everything else is two-way" "$RE_DOC_9_EVERYTHING_ELSE_TWO" "$s9"
has "doc 9: the adapter key that lists the paths" 'one_way_paths' "$s9"
has "doc 9: the script that reads it" 'door-candidates' "$s9"
has "doc 9: the line format, one-way" 'Door: one-way' "$s9"
has "doc 9: the line format, two-way" 'Door: two-way' "$s9"
has "doc 9: the candidates line" 'Door candidates:' "$s9"
has "doc 9: a two-way line carries its reason" '\(reason:' "$s9"
has "doc 9: the intake guess" '\(guess:' "$s9"
has "doc 9: the playtest line" '\(playtest,' "$s9"
has "doc 9: a one-way item gets more review: the full steps even outside risk_paths" 'risk_paths' "$s9"
has "doc 9: the full blast-radius steps" "$RE_DOC_9_FULL_BLAST_RADIUS" "$s9"
has "doc 9: playtest shows a one-way item to the owner" '/playtest. shows it to the owner' "$s9"
has "doc 9: the owner reviews it and tries it by hand" "$RE_DOC_9_ASKS_REVIEW" "$s9"

# --- 2. project-adapter.md: the one_way_paths key ------------------------------------------------------------------------------------------
row="$(grep -Ei '^\| *`one_way_paths`' "$adapter" | head -1)"
[ -n "$row" ] || { echo "  adapter: no table row for \`one_way_paths\`"; fails=$((fails+1)); }
lrow="$(lineno "$adapter" '^\| *`one_way_paths`')"; lex="$(lineno "$adapter" '^## Examples')"
{ [ -n "$lrow" ] && [ -n "$lex" ] && [ "$lrow" -lt "$lex" ]; } || { echo "  adapter: the one_way_paths row is not in the key tables above $HEADING_EXAMPLES"; fails=$((fails+1)); }
has "adapter row: globs" 'glob' "$row"
has "adapter row: migrations" 'migration' "$row"
has "adapter row: contract files" 'contract' "$row"
has "adapter row: secret rotation" 'secret' "$row"
has "adapter row: a revert does not undo them" 'revert' "$row"
has "adapter row: read by door-candidates" 'door-candidates' "$row"
has "adapter row: missing is a warning" 'warn' "$row"
has "adapter row: the door is still judged" 'still judged|is judged|judged' "$row"
has "adapter row: optional" 'optional' "$row"
ex="$(section "$adapter" '^## Examples' '^## The tools that read it')"
has "adapter example: a JSON example sets one_way_paths" '^[[:space:]]*"one_way_paths"[[:space:]]*:[[:space:]]*\[' "$ex"

# --- 3. stages.md: the door's four writers --------------------------------------------------------------------------------------------------
st="$(fflat "$stages")"
stage1="$(flat "$(section "$stages" '^## Stage 1' "$RE_HEADING_STAGE_2")")"
stage3="$(flat "$(section "$stages" "$RE_HEADING_STAGE_3" "$RE_HEADING_STAGE_4")")"
has "stages: the intake guess line format" 'Door: <one-way\|two-way> \(guess:' "$st"
has "stages 1 (intake): writes the door guess" 'Door' "$stage1"
has "stages: the door guess does not wait for the size lookup, tracker.size too" "$RE_STAGES_DOOR_GUESS_DOES_NOT" "$st"
has "stages: the reviewer judges each slice's door" "$RE_STAGES_REVIEWER_JUDGES_EACH_SLICE" "$st"
has "stages: the reviewer's check runs door-candidates" 'door-candidates' "$st"
has "stages: /build writes the guess for XS and S, /planning for M and up" "$RE_STAGES_BUILD_WRITES_GUESS_FOR" "$st"
has "stages 3 (/playtest): combines the doors into item.md" 'Door' "$stage3"
has "stages 3: playtest uses door-candidates for a slice with no review" 'door-candidates' "$stage3"
gate="$(flat "$(bullet "$stages" 'The land gate')")"
has "stages 3 land gate: names playtest-verdict" 'playtest-verdict' "$gate"
has "stages 3 land gate: a review with no Door: line" "$RE_STAGES_3_LAND_GATE_REVIEW" "$gate"
has "stages 3 land gate: a two-way slice that matched, without a reason" 'reason' "$gate"
has "stages 3 land gate: item.md's door line" 'item\.md' "$gate"
irow="$(grep -E '^\| *`item\.md`' "$stages" | head -1)"
has "stages handoffs table: the item.md row names Door:" 'Door:' "$irow"
has "stages: a one-way item gets the overview opened and a review asked" "$RE_STAGES_ONE_WAY_ITEM_GETS" "$st"
has "stages: one-way is named" 'one-way' "$st"

# --- 4. change-requests.md: an item's description says whether it can be undone ---------------------------------------------------------------
item="$(section "$cr" '^## An item' '^## A release')"
rel="$(section "$cr" '^## A release' '^## Rules')"
lw="$(grep -nEi '## What changes' <<<"$item" | head -1 | cut -d: -f1)"
lu="$(grep -nEi '## Can it be undone' <<<"$item" | head -1 | cut -d: -f1)"
lh="$(grep -nEi '## How to check it' <<<"$item" | head -1 | cut -d: -f1)"
[ -n "$lu" ] || { echo "  change requests: an item's description has no \`## Can it be undone\`"; fails=$((fails+1)); }
{ [ -n "$lw" ] && [ -n "$lu" ] && [ -n "$lh" ] && [ "$lw" -lt "$lu" ] && [ "$lu" -lt "$lh" ]; } || { echo "  change requests: \`## Can it be undone\` is not between \`## What changes\` and \`## How to check it\`"; fails=$((fails+1)); }
has "change requests: the one-way form" 'One-way \(' "$item"
has "change requests: the two-way form" 'Two-way' "$item"
hasnt "change requests: a release's description is unchanged" 'Can it be undone|one-way|two-way' "$rel"
[ -n "$rel" ] || { echo "  change requests: the release section is gone"; fails=$((fails+1)); }

# --- 5. reviewer.md: the Door check in step 2 ----------------------------------------------------------------------------------------------
step2="$(flat "$(section "$reviewer" "$RE_REVIEWER_STEP_2_HEADING" "$RE_REVIEWER_STEP_3_HEADING")")"
has "reviewer step 2: runs door-candidates" 'door-candidates' "$step2"
has "reviewer step 2: through kit-bin with --base" 'kit-bin/gates/door-candidates --base' "$step2"
has "reviewer step 2: the candidates line" 'Door candidates: none' "$step2"
has "reviewer step 2: the candidates line lists paths" 'Door candidates: <path>' "$step2"
has "reviewer step 2: the one-way line" 'Door: one-way' "$step2"
has "reviewer step 2: the two-way line" 'Door: two-way' "$step2"
has "reviewer step 2: a two-way line that matched carries a reason" '\(reason:' "$step2"
has "reviewer step 2: a slice that turns the two-way guess one-way is a finding, a blocker or a note" "$RE_REVIEWER_STEP_2_SLICE_THAT" "$step2"
has "reviewer step 2: a one-way item gets the blast-radius steps in full, outside risk_paths" 'risk.paths' "$step2"
has "reviewer step 2: names the blast-radius steps" "$RE_REVIEWER_STEP_2_NAMES_BLAST" "$step2"
has "reviewer step 2: both lines go into the review file under Correctness" 'Correctness' "$(flat "$(bullet "$reviewer" 'door-candidates')")"

# --- 6. /planning and /build: the door guess at intake ---------------------------------------------------------------------------------------
for f in "$plan" "$build"; do
  itemfile="$(section "$f" '^## The item file' '^## ')"
  b="$(flat "$(bullet <(printf '%s\n' "$itemfile") 'Door guess')")"
  has "$f 'The item file': a Door guess step" 'Door guess' "$itemfile"
  has "$f: the line format" 'Door: <one-way\|two-way> \(guess:' "$b"
  has "$f: written to item.md at intake" 'item\.md' "$b"
  has "$f: from the item text, before and independent of the size lookup" 'before|independent|whoever|regardless' "$b"
  has "$f: a guess already in the file is left as it is" '(already|existing|has a guess|has one)' "$b"
  has "$f: leave it" '(leave|keep|skip|stay|as it is|do not (write|add|replace)|never (write|add|replace))' "$b"
  has "$f: a project with no one_way_paths key still gets the guess" 'one_way_paths' "$b"
done
has "planning: the guess is for M and up" 'M (and up|or (larger|more))|M, L' "$(flat "$(bullet <(printf '%s\n' "$(section "$plan" '^## The item file' '^## ')") 'Door guess')")"
has "build: the guess is for XS and S" 'XS (and|or) S|XS, S' "$(flat "$(bullet <(printf '%s\n' "$(section "$build" '^## The item file' '^## ')") 'Door guess')")"

# --- 7. /playtest: the combined door, the change request text, the stop block, the gotchas ----------------------------------------------------
s1="$(flat "$(section "$play" '^1\. \*\*Collect' "$RE_PLAYTEST_STEP_2_HEADING")")"
has "playtest step 1: reads each slice's last Door: line" 'Door:' "$s1"
has "playtest step 1: any one-way slice makes the item one-way" "$RE_PLAYTEST_STEP_1_ANY_ONE" "$s1"
has "playtest step 1: a slice with no review file gets door-candidates --commit" 'door-candidates --commit' "$s1"
has "playtest step 1: on its merge commit" 'merge commit' "$s1"
has "playtest step 1: because playtest does not judge code" 'does not judge code|not judge' "$s1"
has "playtest step 1: writes Door: <final> (playtest, <date>) to item.md" '\(playtest,' "$s1"
has "playtest step 1: item.md" 'item\.md' "$s1"
s2="$(flat "$(section "$play" "$RE_PLAYTEST_STEP_2_HEADING" "$RE_PLAYTEST_STEP_3_HEADING")")"
has "playtest step 2: the change request text gets $HEADING_CAN_UNDO" 'Can it be undone' "$s2"
s7lines="$(section "$play" "$RE_PLAYTEST_STEP_7_HEADING" "$RE_PLAYTEST_STEP_8_HEADING")"
s7="$(flat "$s7lines")"
# The printed message, fence by fence: 1 the stop block, 2 the two-way Run next, 3 the one-way Run next.
fence() { awk -v n="$2" '/^ *```markdown$/ { c++; on = (c == n); next } /^ *```$/ { on = 0; next } on { sub(/^   /, ""); print }' <<<"$1"; }
stop="$(fence "$s7lines" "$FENCE_STOP")"; two="$(fence "$s7lines" "$FENCE_TWO_WAY")"; one="$(fence "$s7lines" "$FENCE_ONE_WAY")"
# Whatever the verdict: a ready message without this line named the door only by a hint in step 1.
has "playtest step 7: the stop block always names the door" "$RE_PLAYTEST_STOP_DOOR_LINE" "$stop"
for pair in "two-way:$two" "one-way:$one"; do
  name="${pair%%:*}"; door="${pair#*:}"
  [ -n "$door" ] || { echo "  playtest step 7: no $name Run next block"; fails=$((fails+1)); continue; }
  full="$(grep -v 'Run next block' <<<"$stop"; printf '%s\n' "$door")"
  l1="$(lineno <(printf '%s\n' "$full") '^### 1\. ')"; l2="$(lineno <(printf '%s\n' "$full") '^### [[:digit:]]\. Decide$')"
  lm="$(lineno <(printf '%s\n' "$full") 'merge')"
  [ -n "$l1" ] && [ -n "$l2" ] && [ "$l1" -lt "$l2" ] || { echo "  playtest step 7 ($name): step 1 does not come before step 2"; fails=$((fails+1)); }
  [ -n "$lm" ] && [ -n "$l1" ] && [ "$l1" -lt "$lm" ] || { echo "  playtest step 7 ($name): merging is mentioned before step 1 (line $lm, step 1 at $l1)"; fails=$((fails+1)); }
  [ -n "$lm" ] && [ -n "$l2" ] && [ "$l2" -lt "$lm" ] || { echo "  playtest step 7 ($name): merging is mentioned before step 2"; fails=$((fails+1)); }
  has "playtest step 7 ($name): Run next opens the block" '^\*\*Run next\*\*$' "$(head -n 1 <<<"$door")"
  for want in '### 2. Decide' 'Merging puts <what, in a few plain words> into <dev>.' 'Production stays untouched.'; do
    contains "playtest step 7 ($name): step 2 holds" "$want" "$door"
  done
  lw="$(lineno <(printf '%s\n' "$door") '^Merging puts')"; lr="$(lineno <(printf '%s\n' "$door") '^- `merge #<N>`')"
  [ -n "$lw" ] && [ -n "$lr" ] && [ "$lw" -lt "$lr" ] || { echo "  playtest step 7 ($name): the merge facts do not come before the reply bullets"; fails=$((fails+1)); }
  contains "playtest step 7 ($name): merge reply" '- `merge #<N>` to merge now' "$door"
  contains "playtest step 7 ($name): hold reply" '- `hold` to keep it open' "$door"
  last="$(grep -v '^[[:space:]]*$' <<<"$door" | tail -n 1)"
  [ "$last" = '> **If you do nothing**, it merges by itself after <M> quiet minutes.' ] || { echo "  playtest step 7 ($name): the last line is not the shared quote: $last"; fails=$((fails+1)); }
  hasnt "playtest step 7 ($name): the message ends in no question" '\?[[:space:]]*$' "$last"
  ! grep -qE '—|–|^\|' <<<"$door" || { echo "  playtest step 7 ($name): a dash or a table"; fails=$((fails+1)); }
done
contains "playtest step 7: two-way step 1" '### 1. See what changed' "$two"
for pair in "two:$two" "one:$one"; do
  first="$(awk '/^### 1\./ { on = 1; next } on && NF { print; exit }' <<<"${pair#*:}")"
  [ "$first" = '<the proof line>' ] || { echo "  playtest step 7 (${pair%%:*}-way): the first line of step 1 is not the proof line: $first"; fails=$((fails+1)); }
done
contains "playtest step 7: two-way step 1 says what the page holds" "Reply \`overview\` to open a page that explains this change. Optional, it's easy to undo." "$two"
contains "playtest step 7: one-way step 1" '### 1. Review it first' "$one"
contains "playtest step 7: one-way names what cannot be undone" "**Can't be undone:** <what>." "$one"
contains "playtest step 7: one-way page is open" 'The page that explains this change is open in your browser. Read it and test the change by hand.' "$one"
[ "$(grep -c '^> ' <<<"$two")" = 1 ] && [ "$(grep -c '^> ' <<<"$one")" = 1 ] || { echo "  playtest step 7: a door has no single quote line"; fails=$((fails+1)); }
for want in "I couldn't open your browser, so the page that explains this change is at <path>. Read it and test the change by hand." \
  '> **On hold.** It merges only when you say `merge #<N>`.' '> **Nothing merges by itself.** It waits for your `merge #<N>`.' \
  'Reply `overview`' '**Only you can check:** <what>, because <why>. <The exact step for the owner, one sentence.>' 'All <n> checks passed. The proof is in <path to playtest.md>.' '<k> more run at the release.' '<k> you accepted.' '> **On hold.** Do the check above, then say `merge #<N>`.' '## Only you can check' '- <what> | <secret|person|device> |' 'a `PATH` without the tool' 'throwaway database or container project' '"it is destructive"' 'Never touch real data or production' '`**Not in this merge:** <item, link, reason; "do not merge">`' 'never with "nothing" or "none"'; do
  contains "playtest step 7: the owner's wording" "$want" "$(cat "$play")"
done
for old in "**Not tested:**" "Not checked" "Want to see a detailed overview" "If you say merge" '**Two-way door.**' "ask me to hold it" "The overview of what's done" "overview offer" "What does not merge" "What is unproven"; do
  ! grep -qF -- "$old" "$play" || { echo "  playtest: the old wording '$old' is still in the skill"; fails=$((fails+1)); }
done
has "playtest step 7: the two conditional lines are left out when empty" 'conditional.*only when it has content.*never with .nothing. or .none.' "$s7"
has "playtest step 7: the overview reply makes the page, then repeats the choice" 'overview.*(repeat|print).*(reply|bullets)' "$s7"
has "playtest step 7: hold labels the request" 'hold.*wait-for-owner' "$s7"
has "change requests: an item's text has the Only you can check section, left out when empty" 'Only you can check.*Left out when there is none' "$(flat "$(cat "$cr")")"
gotchas="$(flat "$(section "$play" '^## Gotchas' '^## ZZZ-never')")"
has "playtest gotchas: playtest-verdict refuses on the door" 'playtest-verdict' "$gotchas"
has "playtest gotchas: a review with no Door: line" 'Door' "$gotchas"
has "playtest gotchas: a two-way slice that matched, without a reason" 'reason' "$gotchas"
has "playtest gotchas: item.md's door" 'item\.md' "$gotchas"

# --- empty bullets, checks run now, and items with an owner check -------------------------------------------------------------------------------------
whole="$(cat "$play")"
for old in 'or "nothing">' '`none touched`' 'none (no verification skill)' 'Do not run a script feature yourself' 'gets no section' 'what blocked it when it did not run' '<what --applies said>` under "Review before continuing"'; do
  ! grep -qF -- "$old" <<<"$whole" || { echo "  playtest: the old text '$old' is still in the skill"; fails=$((fails+1)); }
done
has "playtest step 7: every empty bullet or section is left out" 'leave out every bullet or section that has no content' "$s7"
has "playtest step 7: the hourly merge line goes into the closing quote" 'Hourly merge not set up.*(quote|closing)' "$whole"
has "playtest step 3: a script feature the builder did not drive is run now" 'script feature.*run it now with the verify skill' "$(flat "$(section "$play" "$RE_PLAYTEST_STEP_3_HEADING" "$RE_PLAYTEST_STEP_4")")"
has "playtest step 4: a mutation gate that is on and was not run is run now" 'run it now' "$(flat "$(section "$play" "$RE_PLAYTEST_STEP_4" "$RE_PLAYTEST_STEP_5")")"
has "playtest: only a real block is reported, with what was tried" 'real block.*(what blocked|tried)' "$whole"
has "playtest step 6: a plan-less item writes the section too" 'plan-less item.*(writes|also has).*Only you can check' "$(flat "$(section "$play" "$RE_PLAYTEST_STEP_6" "$RE_PLAYTEST_STEP_7_HEADING")")"
has "playtest step 7: an early merge does not land an item with an owner check" 'owner check.*(earlier|before).*(merge|word).*(print|wait|typed after)' "$s7"
s8="$(flat "$(section "$play" "$RE_PLAYTEST_STEP_8_HEADING" "$RE_PLAYTEST_STEP_9")")"
has "playtest step 8: an early merge does not land an item with an owner check" 'owner check.*(print|wait|typed after)' "$s8"
has "playtest step 7: the label of an owner check is removed again" 'Held for: owner check' "$whole"
has "playtest step 7: removing it uses the code host's label remove" 'code-host label <link> remove wait-for-owner' "$whole"
has "playtest step 7: an owner's own hold stays" 'Wait for owner: yes.*(stays|never removed|keep)|(stays|never removed|keep).*Wait for owner: yes' "$whole"
has "playtest: no-plan section rule agrees with the gate" '2027-01-01' "$st"
ft="kit/docs/ship-workflow.md"; as="kit/skills/auto-ship/SKILL.md"; ap="kit/skills/approve-ship/SKILL.md"
# A rule of one of the two endings may stand in its skill or in the shared procedure.
has "fast track: the record template has the section" '## Only you can check' "$(section "$ft" '^```md' '^```$')"
has "fast track: writes the section" 'Only you can check' "$(fflat "$ft")"
has "auto-ship: an open owner check stops the run before the merge" 'Only you can check.*(stop|blocker|before the merge)' "$(flat "$(cat "$as" "$ft")")"
has "approve-ship: puts the wait-for-owner label on a request with an owner check" 'Only you can check.*wait-for-owner|wait-for-owner.*Only you can check' "$(flat "$(cat "$ap" "$ft")")"
has "stages: gaps the agent can run are run, a real block is reported" 'real block' "$st"

# --- what /playtest runs itself, and on which base ----------------------------------------------------------------------------------------------------------------
tbl="$(section "$stages" '^### Mutation gate' '^### [^M]|^## ')"
s4="$(flat "$(section "$play" "$RE_PLAYTEST_STEP_4" "$RE_PLAYTEST_STEP_5")")"; s5="$(flat "$(section "$play" "$RE_PLAYTEST_STEP_5" "$RE_PLAYTEST_STEP_6")")"
# the mutation gate /playtest runs itself: the base is the dev branch, never the integration branch it stands on
hasnt "playtest: the gate is never run with the integration branch as its base" "$RE_GATE_INTEGRATION_BASE" "$whole"
has "playtest: the gate is run with the dev branch as its base" 'mutation-gate --base origin/<dev branch> --handoff' "$s4"
has "playtest step 4: says why the integration branch is no base" 'same commit|no changed line' "$s4"
has "playtest step 4: a survivor with no approved claim is not ready, back to /build" 'survivor.*(no|without) (an )?approved claim.*not ready.*/build' "$s4"
has "playtest step 5: a survivor with no approved claim makes it not ready" 'survivor.*(no|without) (an )?approved claim' "$s5"
hasnt "stages, mutation gate table: no integration branch as the base" "$RE_TABLE_INTEGRATION_BASE" "$tbl"
has "stages, mutation gate table: a survivor with no claim is not ready" 'survivor.*(no|without) (an )?(standing |approved )?claim.*not ready' "$(flat "$tbl")"
# the owner's hold always wins: one rule, stated once, the rest refer to it
hold="$(section "$stages" '^\*\*The owner.s hold' '^## ')"
has "stages: the owner's hold rule writes Wait for owner and deletes Held for" 'Wait for owner: yes.*Held for' "$(flat "$hold")"
has "stages: Held for is written only when the request had no label and item.md no Wait for owner" 'Held for: owner check.*only when.*(no|did not)' "$(flat "$hold")"
has "stages: the label is removed only for Held for with no Wait for owner" 'remove.*only when.*Held for.*no .Wait for owner' "$(flat "$hold")"
[ "$(grep -c 'Held for: owner check' "$play")" -le 1 ] || { echo "  playtest: the Held for rule is stated more than once"; fails=$((fails+1)); }
has "playtest: step 7 refers to the owner's hold rule" "owner.s hold" "$s7"
has "playtest: the hold reply refers to the rule" 'hold.*(owner.s hold|Wait for owner: yes)' "$(flat "$(bullet "$play" 'The owner.s reply')")"
# the proof line of an item without a plan has no count
has "playtest: an item without a plan has no count in its proof line" 'without a plan.*The proof is in <path to playtest\.md>\.. with no count' "$whole"
# /auto-ship stops with the label and goes on after the owner's check
asm="$(flat "$(cat "$as" "$ft")")"; ftm="$(fflat "$ft")"
has "auto-ship: an open owner check gets the label before the stop" 'Only you can check.*code-host label <cr> add wait-for-owner' "$asm"
has "auto-ship: a failed label command stops and says so" 'label.*(fails|refuse).*stop.*say' "$asm"
has "auto-ship: goes on after the owner's check, with its merge word or result" 'says .merge. \(or reports the result\)' "$asm"
has "auto-ship: moves the entry into the Proof table, sets none, removes the label, merges" 'Proof table.*none.*remove wait-for-owner|Proof table.*none.*remove the label' "$asm"
has "fast track: the owner's result becomes an accepted row" 'accepted.*owner, <date>' "$ftm"
has "fast track: both skills label the request" 'wait-for-owner.*(/auto-ship).*(/approve-ship)|(/auto-ship).*(/approve-ship).*wait-for-owner' "$ftm"
! grep -q "$OLD_CUTOFF_TEXT" tests/lib/lib.sh plan/backlog.md || { echo "  tests/lib/lib.sh or plan/backlog.md still names the old cutoff"; fails=$((fails+1)); }

exit "$fails"
