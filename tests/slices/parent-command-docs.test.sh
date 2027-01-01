#!/usr/bin/env bash
# Every closing message that hands over a parent item takes its lines from kit/bin/slices/parent-command. Each check
# reads the one place that has to name it and looks for the script's name and key tokens, not for whole sentences.
# shellcheck disable=SC2016
# reads: kit/docs
source "$(dirname "$0")/../lib/lib.sh"
cd "$src" || exit 1
readonly NAME=parent-command
readonly TAKEN_ARGS=2
readonly PLANNING=kit/skills/planning/SKILL.md
readonly PLAYTEST=kit/skills/playtest/SKILL.md
readonly SHIP=kit/docs/ship-workflow.md
readonly T3=kit/docs/t3-handoff.md
readonly STAGES=kit/docs/stages.md
readonly KIT_README=kit/README.md
readonly TOOLS_DOC=docs/reference/tools.md

for f in kit/bin/slices/parent-command kit/bin/slices/build-order; do
  [ -x "$f" ] || { echo "  $f: missing or not executable"; fails=$((fails+1)); }
done

section() { awk -v h="$2" '$0 == h { on = 1; next } on && /^## / { exit } on' "$1"; }   # section FILE HEADING
line() { grep -F -- "$2" "$1"; }   # line FILE START: the lines holding START
needs() {   # needs LABEL TEXT TOKEN...: TEXT is not empty and holds every token
  local label="$1" text="$2" t; shift ${TAKEN_ARGS}
  [ -n "$text" ] || { echo "  $label: the place to check was not found"; fails=$((fails+1)); return; }
  for t in "$@"; do contains "$label" "$t" "$text"; done
}

needs "planning step 8" "$(line "$PLANNING" '8. **Stop block**')" "$NAME" --loop /clear
needs "planning stop block template" "$(section "$PLANNING" '## The stop block')" "$NAME"
needs "planning autoloop section" "$(section "$PLANNING" '## The autoloop')" "$NAME" --loop
needs "planning autoloop relay" "$(line "$PLANNING" '- Relay what the loop says.')" "$NAME" '<parent>'
needs "planning autoloop relay before the merge" "$(line "$PLANNING" '- Relay what the loop says.')" --after
needs "ship report of a run that left the item ready" "$(section "$SHIP" '## The report' | grep -F -- "$NAME")" 'left ready' --after
needs "t3 handoff" "$(line "$T3" "$NAME")" slice
needs "playtest after a merge of a child" "$(line "$PLAYTEST" "$NAME")" 'Parent:' '<parent>'
needs "ship report" "$(section "$SHIP" '## The report')" "$NAME" 'Parent:' '<parent>'
needs "stages: the one command rule" "$(line "$STAGES" 'Run next names one stage command')" "$NAME" slice
needs "stages: thread handoff variant" "$(line "$STAGES" '- **thread handoff**')" "$NAME"
needs "stages: /planning table row" "$(line "$STAGES" '| `/planning <N>` |')" "$NAME"
needs "stages: a prerequisite in another repository" "$(grep -i 'another repository' "$STAGES" | grep -i 'prerequisite')" slice
needs "kit README folder map" "$(cat "$KIT_README")" "$NAME" build-order
needs "tools reference" "$(cat "$TOOLS_DOC")" "$NAME"
needs "changelog" "$(cat CHANGELOG.md)" "$NAME"

[ "$fails" -eq 0 ] && echo "parent-command-docs: all tests pass"
exit "$fails"
