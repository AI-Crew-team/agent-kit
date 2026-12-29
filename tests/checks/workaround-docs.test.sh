#!/usr/bin/env bash
# The finish-line exception for workarounds. Text checks on kit/docs/finish-line.md (section 3) and
# kit/agents/reviewer.md (Scope, step 2's Slop bullet, a worked example). Each check matches key phrases, case-insensitive, with
# line breaks and runs of spaces folded to one space and backticks dropped, so any wrapping of the same sentence passes.
# The kit proves "a review of a change that adds a setTimeout workaround files one item with both checklist lines" with this test;
# no real review runs.
source "$(dirname "$0")/../lib/lib.sh"
readonly SECTION_THREE=3
readonly SECTION_FOUR=4
finish="$src/kit/docs/finish-line.md"
rv="$src/kit/agents/reviewer.md"
for f in "$finish" "$rv"; do
  [ -f "$f" ] || { echo "  $f does not exist"; fails=$((fails+1)); }
done

# section FILE START-REGEX END-REGEX: the lines from the first match of START up to (not including) the next match of END.
section() { awk -v s="$2" -v e="$3" '$0 ~ s && !on { on = 1; print; next } on && $0 ~ e { exit } on { print }' "$1"; }
fold() { tr '\n' ' ' | tr -d '`' | tr -s ' \t' ' '; }
has() {   # has LABEL ERE TEXT: the folded TEXT matches the regex, case-insensitive
  grep -Eiq -- "$2" <<<"$(fold <<<"$3")" || { echo "  $1: no match for /$2/"; fails=$((fails+1)); }
}

cap='(outside the (cap of )?three[- ]notes?( cap)?|not count (toward|against) the (three[- ]note cap|cap of three notes)|does not count (toward|against) the cap of three)'
s3="$(section "$finish" "^## ${SECTION_THREE}[.]" "^## ${SECTION_FOUR}[.]")"
[ -n "$s3" ] || { echo "  finish-line.md has no '## 3.' section"; fails=$((fails+1)); }

# --- finish-line.md section 3 ----------------------------------------------------------------------------------------------------
first="$(grep -m1 -E '^- Agents file only' <<<"$s3")"
has "section 3 first bullet: agents file Critical and Bug and the Workaround item" 'Critical and Bug,? and the Workaround item' "$first"
has "section 3 defines a workaround in one line" 'makes a symptom go away without fixing the first wrong decision' "$s3"
has "section 3 gives the setTimeout example in that line" 'such as a setTimeout that waits for something to be ready' "$s3"
api='(misused|wrongly used|used wrongly)'
has "section 3 covers a misused API other code may copy" "API (that is |is )?$api|$api API" "$s3"
has "section 3: the orchestrator files one item" 'orchestrator files one item' "$s3"
has "section 3: the item is an Improvement" 'although (the item|that item|it|the workaround item) is an Improvement' "$s3"
has "section 3: the only Improvement an agent files" 'only Improvement an agent files' "$s3"
has "section 3: checklist line one, a lint rule that blocks new cases" 'lint rule that blocks new cases' "$s3"
has "section 3: the lint rule's message names the fix" 'message (that )?names the fix' "$s3"
has "section 3: checklist line two, a cleanup of the existing ones" 'cleanup of the existing' "$s3"
has "section 3: the reviewer marks it Workaround: in its notes" 'reviewer marks it Workaround: in its notes' "$s3"
has "section 3: it does not count toward the cap of three notes" "$cap" "$s3"
has "section 3: it blocks the current change only when this change adds the workaround" 'blocks the current change only when this change adds the workaround' "$s3"

# --- reviewer.md -------------------------------------------------------------------------------------------------------------------
scope="$(section "$rv" '^## Scope' '^## Report')"
[ -n "$scope" ] || { echo "  reviewer.md has no '## Scope' section"; fails=$((fails+1)); }
has "Scope: the Workaround: note kind" 'Workaround:' "$scope"
has "Scope: marked Workaround: in the notes" 'mark(s|ed)?( it)? Workaround: in (its|the|your) notes' "$scope"
has "Scope: outside the cap of three notes" "$cap" "$scope"
has "Scope: a blocker only when the diff adds the workaround" 'blocker only when (the diff|this change) adds the workaround' "$scope"

slop="$(grep -m1 -E '^[[:space:]]*- Slop' "$rv")"
[ -n "$slop" ] || { echo "  reviewer.md step 2 has no Slop bullet"; fails=$((fails+1)); }
has "step 2's Slop bullet points to the Workaround note" 'Workaround' "$slop"

# the worked example: the note for a change that adds a setTimeout
has "reviewer.md has the worked example note for a setTimeout" 'Workaround: .*waits .*lint rule .*message (that )?names .*cleanup: .*existing cases' "$(cat "$rv")"
has "reviewer.md names setTimeout in that example" 'setTimeout' "$(cat "$rv")"
example="$(grep -m1 -iE 'Workaround: .*waits .*ms' "$rv" | tr -d '`')"
[ -n "$example" ] || { echo "  reviewer.md: no single line holds the example note ('Workaround: <file:line> waits ... ms ...')"; fails=$((fails+1)); }
has "the example names a file and line, and what it waits for" 'Workaround: [^ ]+:[^ ]+ waits ' "$example"
has "the example gives the wait in ms" 'waits [^;]*ms' "$example"
has "the example says what the lint rule must ban, with a message that names the fix" 'lint rule (must )?ban[a-z]* .*message (that )?names ' "$example"
has "the example counts the existing cases in the cleanup" 'cleanup: .*existing cases' "$example"

exit "$fails"
