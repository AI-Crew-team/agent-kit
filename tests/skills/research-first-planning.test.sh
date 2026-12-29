#!/usr/bin/env bash
# Rounds start with reading the project, and the skills that used to point at the interview's round format say
# their own rules. Required strings (exact, case-sensitive):
#   kit/skills/planning/SKILL.md    step 2 ("2. **Interview.**" line): "Read before you ask", "glossary", "ADR", "the code"
#   kit/skills/scaffold/SKILL.md    "I'm not sure", "Recommended:"; must NOT contain "round format of the interview skill"
#   kit/skills/scaffold/references/* must NOT contain "round format of the interview"
#   kit/docs/rounds.md              the limit of eight items a round
source "$(dirname "$0")/../lib/lib.sh"
k="$src/kit/skills"
readonly PLANNING="$k/planning/SKILL.md" SCAFFOLD="$k/scaffold/SKILL.md" ROUNDS="$src/kit/docs/rounds.md"
readonly STEP2_PREFIX="2. **Interview.**" ROUND_LIMIT="Eight items is the limit"
readonly OLD_POINTER="round format of the interview"
need() { grep -qF -- "$2" "$3" || { echo "  $1: ${3#"$src"/} lacks '$2'"; fails=$((fails+1)); }; }
nope() { ! grep -qF -- "$2" "$3" || { echo "  $1: ${3#"$src"/} has '$2'"; fails=$((fails+1)); }; }
for f in "$PLANNING" "$SCAFFOLD" "$ROUNDS"; do [ -f "$f" ] || { echo "  missing ${f#"$src"/}"; exit 1; }; done

# planning step 2 holds the reading step of rounds.md, before the interview's first round.
step2="$(grep -F -- "$STEP2_PREFIX" "$PLANNING" || true)"
[ -n "$step2" ] || { echo "  planning has no step 2 line starting '$STEP2_PREFIX'"; fails=$((fails+1)); }
for s in "Read before you ask" "glossary" "ADR" "the code"; do
  contains "planning step 2 names the reading step and its inputs" "$s" "$step2"
done

# scaffold carries its own beginner format.
nope "scaffold no longer points at the interview format" "$OLD_POINTER" "$SCAFFOLD"
for f in "$k"/scaffold/references/*; do [ -f "$f" ] && nope "scaffold references no longer point at the interview format" "$OLD_POINTER" "$f"; done
need "scaffold keeps its own format" "I'm not sure" "$SCAFFOLD"
need "scaffold keeps its own format" "Recommended:" "$SCAFFOLD"

need "a round holds at most eight items" "$ROUND_LIMIT" "$ROUNDS"
exit "$((fails > 0))"
