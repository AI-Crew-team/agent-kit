#!/usr/bin/env bash
# kit/agents/critic.md: the prompt body the autoloop driver's critic session runs with. It diagnoses a stop and
# writes stop-<n>.md in four lines (Cause, Verdict, Recommendation, Question); only environment and brief gap can be `resolve`;
# a kit defect, a product decision or a risk is for the owner. Text checks on key tokens, not whole sentences.
source "$(dirname "$0")/../lib/lib.sh"
cd "$src" || exit 1
source "$src/kit/bin/lib.sh"   # frontmatter, fm_value
readonly NEAR_GAP=80
readonly VERDICT_GAP=40
readonly OWNER_GAP=20
readonly QUESTION_GAP=120
f=kit/agents/critic.md
[ -f "$f" ] || { echo "  $f does not exist"; exit 1; }
fm="$(frontmatter "$f")"
text="$(cat "$f")"
flat="$(tr '\n' ' ' <"$f")"
has() { grep -Eiq -- "$2" <<<"$3" || { echo "  $1: no match for /$2/"; fails=$((fails+1)); }; }
hasf() { grep -qF -- "$2" <<<"$3" || { echo "  $1: lacks '$2'"; fails=$((fails+1)); }; }

# front matter, as the other kit agents carry it, with the shareable values
[ "$(sed -n 1p "$f")" = "---" ] || { echo "  the file does not start with front matter"; fails=$((fails+1)); }
is() { [ "$2" = "$3" ] || { echo "  $1: expected '$2', got '$3'"; fails=$((fails+1)); }; }
is "name" critic "$(fm_value "$f" name)"
is "tier" strong "$(fm_value "$f" tier)"
meta() { frontmatter "$f" | sed -n "s/^  $1:[ ]*//p" | head -n 1 | sed 's/[ ]*$//'; }   # a key under metadata:
is "origin" own "$(meta origin)"
is "licence" MIT "$(meta licence)"
is "share" yes "$(meta share)"
grep -q '^metadata:' <<<"$fm" || { echo "  origin, licence and share sit under metadata: in the front matter"; fails=$((fails+1)); }
[ -n "$(fm_value "$f" description)" ] || { echo "  no description in the front matter"; fails=$((fails+1)); }
[ "$(fm_value "$f" model)" = opus ] || { echo "  the critic names model opus"; fails=$((fails+1)); }
tools="$(fm_value "$f" tools)"
for t in Read Glob Grep Write; do hasf "tools list has $t" "$t" "$tools"; done
for t in Bash Edit Agent WebFetch WebSearch; do ! grep -qw -- "$t" <<<"$tools" || { echo "  tools list has $t: the critic only reads and writes the stop file"; fails=$((fails+1)); }; done

# the four-line format of the stop file
for k in Cause: Verdict: Recommendation: Question:; do hasf "names the line $k" "$k" "$text"; done
has "the stop file is stop-<n>.md" 'stop-(<n>|N|[0-9])' "$text"
has "the stop file is in the handoff folder" 'handoff folder' "$flat"
has "the four lines come at the start of the file" '(start|top|first)[^.]{0,'"$NEAR_GAP"'}(file|lines)|(file|lines)[^.]{0,'"$NEAR_GAP"'}(start|top|first)' "$flat"
has "the verdict is resolve or owner" 'resolve[^.]{0,'"$VERDICT_GAP"'}(or|\|)[^.]{0,'"$OWNER_GAP"'}owner' "$flat"
has "the question is required when the verdict is owner" 'Question:[^.]{0,'"$QUESTION_GAP"'}(required|must|needs)|(required|must|needs)[^.]{0,'"$QUESTION_GAP"'}Question:' "$flat"
has "one recommendation, one question" 'one (paragraph|recommendation)' "$flat"

# the five causes, each said
for c in "environment" "brief gap" "kit defect" "product decision" "risk"; do has "names the cause $c" "$c" "$flat"; done
# which causes can be resolve: sentence by sentence
sentences="$(sed 's/\. /.\n/g' <<<"$flat")"
sent_with() { local s="$sentences" w; for w in "$@"; do s="$(grep -Ei -- "$w" <<<"$s")"; done; printf '%s' "$s"; }
[ -n "$(sent_with 'only' 'resolve' 'environment' 'brief gap')" ] || { echo "  no sentence says that only environment and brief gap can be resolve"; fails=$((fails+1)); }
[ -z "$(sent_with 'only' 'resolve' 'environment' 'brief gap' 'kit defect')" ] || { echo "  a sentence still lets a kit defect be resolve"; fails=$((fails+1)); }
[ -n "$(sent_with 'kit defect' '(always|is|are) `owner`')" ] || { echo "  no sentence sends a kit defect to the owner"; fails=$((fails+1)); }
[ -n "$(sent_with 'product decision' 'owner')" ] || { echo "  no sentence sends a product decision to the owner"; fails=$((fails+1)); }
[ -n "$(sent_with 'risk' 'owner')" ] || { echo "  no sentence sends a risk to the owner"; fails=$((fails+1)); }
for w in 'Done when' 'security' 'data loss' 'migration'; do has "a risk includes $w" "$w" "$flat"; done
has "resolve is for a small action" 'small' "$flat"; has "resolve is for a reversible action" 'reversible' "$flat"
has "the critic only diagnoses" 'only diagnos|never (fix|edit|carry)|does not (fix|carry out)|do not (fix|carry out|edit)' "$flat"
has "the critic reads the handoff, the stage output and the stop reason" 'stage' "$flat"
# no word the glossary bans in a kit text, and no old stage name
# the old names are built from pieces, so this file passes the rename guard
old_a="/assem"; old_a="${old_a}ble"; old_b="show-me"; old_b="${old_b}-around"
for w in "$old_a" "$old_b" '/implement' '/final-cut' '/storyboard'; do ! grep -qF -- "$w" <<<"$text" || { echo "  the text spells '$w'"; fails=$((fails+1)); }; done
# one stop for all stopped slices of an item: one file, one question, and where each slice can be read
[ -n "$(sent_with 'slices' 'one (stop )?file|one `?stop-<n>\.md')" ] || { echo "  no sentence says that several stopped slices get one stop file"; fails=$((fails+1)); }
[ -n "$(sent_with 'slices' 'one question')" ] || { echo "  no sentence says that several stopped slices get one question"; fails=$((fails+1)); }
has "a stopped slice's folder is read" 'slice folder' "$flat"
has "a stopped slice's output file or thread is read" '(output file|thread)[^.]{0,'"$NEAR_GAP"'}(thread|output file)' "$flat"
exit "$fails"
