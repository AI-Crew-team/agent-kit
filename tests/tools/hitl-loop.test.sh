#!/usr/bin/env bash
# diagnosing-bugs' human-in-the-loop script needs a terminal, and the agent's shell has none: the user runs it. Without a
# terminal it says so and exits 2 before any step, instead of dying on the first prompt.
source "$(dirname "$0")/../lib/lib.sh"
readonly EXIT_USAGE=2
t="$src/kit/skills/diagnosing-bugs/scripts/hitl-loop.template.sh"

out="$(bash "$t" </dev/null 2>&1)"; check "no terminal" "$EXIT_USAGE" $?
contains "says who runs it" "your own terminal" "$out"
lacks "no step shown" ">>>" "$out"

skill_md="$src/kit/skills/diagnosing-bugs/SKILL.md"
grep -q 'hitl-loop.template.sh.*own terminal\|own terminal.*hitl-loop.template.sh' "$skill_md" \
  || { echo "  SKILL.md does not say the user runs the script in their own terminal"; fails=$((fails+1)); }

exit "$((fails > 0))"
