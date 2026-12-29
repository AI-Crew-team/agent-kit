#!/usr/bin/env bash
# The text on reverts: /playtest records each landing in the outcome log, /release shows the revert rate and rolls back through
# kit-bin/outcomes/revert, and the docs name the log, who writes it and the audit. Pins key commands and sentences, case-insensitive,
# whitespace and line breaks ignored, not whole paragraphs. Reads the kit's docs only.
source "$(dirname "$0")/../lib/lib.sh"
readonly STEP_RECORD=8
readonly STEP_ROLLBACK=9
readonly HEADING_LEVEL_MAX=6
readonly GAP_NOT_AFTER=80
readonly GAP_NOT_BEFORE=40
k="$src/kit"
play="$k/skills/playtest/SKILL.md"; rel="$k/skills/release/SKILL.md"
adapter="$k/docs/project-adapter.md"; stages="$k/docs/stages.md"; newm="$k/docs/new-machine.md"

flat() { tr '\n' ' ' <<<"$1" | tr -s ' \t' ' '; }   # one line, one space between words
has() {   # has LABEL ERE TEXT: the ERE (case-insensitive) matches the flattened TEXT
  grep -Eiq -- "$2" <<<"$(flat "$3")" || { echo "  $1: no match for /$2/"; fails=$((fails+1)); }
}
hasnt() {   # hasnt LABEL ERE TEXT
  ! grep -Eiq -- "$2" <<<"$(flat "$3")" || { echo "  $1: still matches /$2/"; fails=$((fails+1)); }
}
for f in "$play" "$rel" "$adapter" "$stages" "$newm"; do
  [ -f "$f" ] || { echo "  ${f#"$src"/} is missing"; fails=$((fails+1)); }
done
file_text() { cat "$1" 2>/dev/null || true; }
step() { awk -v n="$2" '/^## Steps/ { on = 1 } on && $0 ~ "^" n "\\. " { print; exit }' "$1"; }   # step FILE N: the numbered step's line
section() { awk -v h="$2" '/^```/ { if (on) fence = !fence } !fence && /^## / { on = (index($0, h) == 1); next } on { print }' "$1"; }   # section FILE HEADING-PREFIX: its body, a fenced block's own ## lines included
row_of() { grep -F -- "$2" "$1" | head -n 1; }                                                      # row_of FILE KEY: first line holding KEY

# --- /playtest step 8: record the landing, so the revert rate does not read the merge style -----------------------------------------------
s8="$(step "$play" "$STEP_RECORD")"
has "playtest step 8 runs outcome landed with the commit" 'kit-bin/outcomes/outcome +landed +<N> +--commit' "$s8"
has "playtest step 8 says the record is what the revert rate reads" 'revert rate' "$s8"
has "playtest step 8 falls back to the dev branch tip" 'dev branch tip' "$s8"
pre="${s8%%kit-bin/outcomes/outcome*}"
case "$s8" in *kit-bin/outcomes/outcome*) has "playtest step 8 runs outcome after landed-refs" 'kit-bin/landing/landed-refs <N>' "$pre" ;; *) echo "  playtest step 8 has no kit-bin/outcomes/outcome"; fails=$((fails+1)) ;; esac

# --- /release: the rate in the stop block, the audit run for it, step 9 rolls back through kit-bin/outcomes/revert ---------------------------------
relt="$(file_text "$rel")"
s1="$(step "$rel" 1)"; stop="$(section "$rel" '## The stop block')"
has "release shows the audit" 'kit-bin/outcomes/revert-audit' "$s1 $stop"
has "release shows the rate since three months back" 'kit-bin/outcomes/revert-rate +--since' "$s1 $stop"
has "release stop block has a Revert rate line" 'Revert rate' "$stop"
has "release runs revert-audit" 'kit-bin/outcomes/revert-audit' "$relt"
s9="$(step "$rel" "$STEP_ROLLBACK")"
has "release step 9 rolls back with kit-bin/outcomes/revert --release" 'kit-bin/outcomes/revert +--release +<sha>' "$s9"
hasnt "release step 9 no longer runs code_host.revert <sha> itself" 'code_host\.revert +<sha>' "$s9"

# --- docs ------------------------------------------------------------------------------------------------------------------------------------
has "adapter: code_host.revert is reached through kit-bin/outcomes/revert --release" 'kit-bin/outcomes/revert +--release' "$(row_of "$adapter" '| `code_host.revert`')"
has "adapter: code_host.revert row says it records the event" 'record[a-z]* (the )?event' "$(row_of "$adapter" '| `code_host.revert`')"
has "adapter: the land key says /playtest records the landing in the outcome log" 'outcome +log' "$(row_of "$adapter" '| `land`')"

st="$(file_text "$stages")"
grep -Eiq '^(#{1,'"$HEADING_LEVEL_MAX"'} +|\*\*)Outcomes' <<<"$st" || { echo "  stages.md has no 'Outcomes' heading or bold lead-in"; fails=$((fails+1)); }
para="$(awk 'BEGIN { RS = "" } /outcomes\.jsonl/ { print; exit }' <<<"$st")"
[ -n "$para" ] || { echo "  stages.md names no outcomes.jsonl"; fails=$((fails+1)); }
has "stages.md Outcomes: who writes a landed event" 'kit-bin/outcomes/outcome' "$para"
has "stages.md Outcomes: who writes a reverted event" 'kit-bin/outcomes/revert([^-a-z]|$)' "$para"
has "stages.md Outcomes: the audit is the safety net" 'revert-audit' "$para"
has "stages.md Outcomes: a fix-forward commit is not counted" 'fix-forward[^.]{0,'"$GAP_NOT_AFTER"'}(not|never)|(not|never)[^.]{0,'"$GAP_NOT_BEFORE"'}fix-forward' "$para"

has "new-machine.md: the outcome log is state to copy" 'outcomes\.jsonl' "$(file_text "$newm")"


exit "$fails"
