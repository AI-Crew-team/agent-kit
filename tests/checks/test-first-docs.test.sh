#!/usr/bin/env bash
# The docs that carry the test-first rules. Text checks only; each one matches key tokens, not whole sentences, so
# any sensible wording passes. The contract: /build runs `test-first --red` between the test author
# and the builder and `test-first --base` after check-commit; stages.md, builder.md, the tdd skill and test-author.md say the same.
source "$(dirname "$0")/../lib/lib.sh"
readonly RE_BUILD_STEP_SLICE='^3[.] [*][*]Per slice'
readonly RE_BUILD_STEP_FOUR='^4[.] [*][*]'
readonly RE_BUILD_STEP_HANDOVER='^5[.] [*][*]Hand over'
readonly RE_BUILD_STEP_SIX='^6[.] [*][*]'

impl="$src/kit/skills/build/SKILL.md"
stages="$src/kit/docs/stages.md"
builder="$src/kit/agents/builder.md"
tdd="$src/kit/skills/tdd/SKILL.md"
author="$src/kit/agents/test-author.md"
story="$src/kit/skills/planning/SKILL.md"
for f in "$impl" "$stages" "$builder" "$tdd" "$author" "$story"; do
  [ -f "$f" ] || { echo "  $f does not exist"; fails=$((fails+1)); }
done

# section FILE START-REGEX END-REGEX: the lines from the first match of START up to (not including) the next match of END.
section() { awk -v s="$2" -v e="$3" '$0 ~ s && !on { on = 1; print; next } on && $0 ~ e { exit } on { print }' "$1"; }
has() {   # has LABEL ERE TEXT: TEXT matches the extended regex (case-insensitive)
  grep -Eiq -- "$2" <<<"$3" || { echo "  $1: no match for /$2/"; fails=$((fails+1)); }
}
# after STR NEEDLE: STR from the first NEEDLE on (empty when there is none).
after() { case "$1" in *"$2"*) printf '%s' "${1#*"$2"}" ;; *) printf '' ;; esac; }

# --- build/SKILL.md ---------------------------------------------------------------------------------------------
inputs="$(section "$impl" '^## Inputs' '^## Steps')"
has "build Inputs: names test_paths" 'test_paths' "$inputs"
has "build Inputs: a missing test_paths stops the stage" '(stop|refuse).*test_paths|test_paths.*(stop|refuse|missing)' "$inputs"

step3="$(section "$impl" "$RE_BUILD_STEP_SLICE" "$RE_BUILD_STEP_FOUR")"
has "build step 3 exists" 'Per slice' "$step3"
line="$(grep -F 'test-first --red' <<<"$step3" | head -n 1)"
[ -n "$line" ] || { echo "  build step 3: no line with 'test-first --red'"; fails=$((fails+1)); }
has "build step 3: --red names --base" 'test-first --red[^`]*--base|--base[^`]*test-first --red' "$line"
# the order on that line: test author, test-first --red, builder, check-commit, test-first --base, reviewer
chain="$line"
before="${chain%%test-first --red*}"
has "build step 3: the test author comes before test-first --red" 'test.author' "$before"
rest="$(after "$chain" 'test-first --red')"
for tok in 'builder' 'check-commit' 'test-first --base' 'reviewer'; do
  case "$rest" in
    *"$tok"*) rest="${rest#*"$tok"}" ;;
    *) echo "  build step 3: '$tok' missing or out of order after test-first --red (order: test author, test-first --red, builder, check-commit, test-first --base, reviewer)"; fails=$((fails+1)); break ;;
  esac
done
has "build step 3: --red false pass goes back to the test author" 'false pass' "$step3"
has "build step 3: a broken order stops and shows the owner" 'order.*(broken|break)|(broken|break).*order' "$step3"
has "build step 3: kill mode reruns check-commit on the new head" 'kill.*check-commit|check-commit.*kill' "$step3"
has "build: the brief records Base:" 'Base:' "$(cat "$impl")"
has "build: Tests: none ( with a reason" 'Tests: none \(' "$(cat "$impl")"
has "build: --no-tests is the way a slice skips tests" 'no-tests' "$(cat "$impl")"

step5="$(section "$impl" "$RE_BUILD_STEP_HANDOVER" "$RE_BUILD_STEP_SIX")"
has "build step 5 exists" 'Hand over' "$step5"
has "build step 5: a conflict in a test_paths file goes to a test author" 'test_paths' "$step5"
has "build step 5: ... to a test author, not the merge-fix builder" 'test.author' "$step5"

# --- stages.md -----------------------------------------------------------------------------------------------------------
st="$(cat "$stages")"
has "stages.md: test-first --red" 'test-first --red' "$st"
has "stages.md: test-first.jsonl" 'test-first\.jsonl' "$st"
has "stages.md: test-first --base" 'test-first --base' "$st"

# --- builder.md: zero tests run is a fail ----------------------------------------------------------------------------------
b="$(cat "$builder")"
has "builder.md: zero tests run is a fail" 'zero tests|0 tests|no tests (ran|run)' "$b"
has "builder.md: no test is skipped or disabled to get green" '(skip|disabl).*test|test.*(skip|disabl)' "$b"

# --- tdd skill and test-author.md ----------------------------------------------------------------------------------------------
grep -Eiq '^#+[[:space:]]+In the delivery flow[[:space:]]*$' "$tdd" || { echo "  tdd/SKILL.md: no section 'In the delivery flow'"; fails=$((fails+1)); }
flow="$(section "$tdd" '^#+[[:space:]]+In the delivery flow' '^#+[[:space:]]')"
has "tdd flow section: the test author does red, the builder green" 'test.author.*red|red.*test.author' "$flow"
has "tdd flow section: builder and green" 'builder.*green|green.*builder' "$flow"
has "tdd flow section: slice is the vertical unit" 'slice' "$flow"
has "tdd flow section: seams are not confirmed" 'seam' "$flow"
has "test-author.md points to the tdd section" 'In the delivery flow' "$(cat "$author")"

# --- a Tests: none slice has no test author and no red run; --no-tests applies after the build ---------------------------
lacks_re() {   # lacks_re LABEL ERE TEXT: TEXT does not match the regex (case-insensitive)
  ! grep -Eiq -- "$2" <<<"$3" || { echo "  $1: still matches /$2/"; fails=$((fails+1)); }
}
for pair in "build:$impl" "stages.md:$stages"; do
  name="${pair%%:*}"; file="${pair#*:}"; txt="$(cat "$file")"
  lacks_re "$name: no-tests is not run for the red run" 'in place of the red run' "$txt"
  lacks_re "$name: no-tests is not run both times" 'both times' "$txt"
  lacks_re "$name: --no-tests is not run for both test-first runs" "runs both with" "$txt"
  has "$name: a Tests: none slice has no test author" 'no test author' "$txt"
  has "$name: a Tests: none slice has no red run" 'no red run' "$txt"
  # the line that names --no-tests says it runs after the build
  nt="$(grep -F -- '--no-tests' <<<"$txt")"
  has "$name: --no-tests applies after the build" 'after the build|after (the )?(builder|check-commit)' "$nt"
done

# --- a second test commit before any builder commit means --red runs again ------------------------------------------------
for pair in "build:$impl" "stages.md:$stages"; do
  name="${pair%%:*}"; file="${pair#*:}"
  dline="$(grep -E 'commits again' "$file" | grep -F -- '--red' | head -n 1)"
  [ -n "$dline" ] || { echo "  $name: no line saying to rerun test-first --red when the test author commits again"; fails=$((fails+1)); }
  has "$name: the rerun is for a commit before any builder commit" 'before (any|the first) builder' "$dline"
  has "$name: the line says rerun" 'rerun|run .*again|again' "$dline"
done

# --- stages.md Light level; planning names Tests: none ----------------------------------------------------------------------
lacks_re "stages.md: the Light level is not just check" 'with at least .check' "$st"
has "planning: the spec can name Tests: none (<reason>)" 'Tests: none \(' "$(cat "$story")"

# --- the adapter's test-first usage no longer offers --no-tests with --red; stages.md limits disputes -----------------------
adapter="$src/kit/docs/project-adapter.md"
[ -f "$adapter" ] || { echo "  $adapter does not exist"; fails=$((fails+1)); }
atxt="$(cat "$adapter")"
red_usage="$(grep -F -- '--red --base REF' <<<"$atxt")"
[ -n "$red_usage" ] || { echo "  project-adapter.md: no line with the test-first --red --base REF usage"; fails=$((fails+1)); }
lacks_re "project-adapter.md: the --red usage does not offer [--no-tests" '\[--no-tests' "$red_usage"
ant="$(grep -F -- '--no-tests' <<<"$atxt")"
has "project-adapter.md: --no-tests applies only after the build" 'only after the build|after the build only|only (runs )?after the (build|builder|check-commit)' "$ant"
dis="$(grep -i 'dispute' "$stages" | grep -i 'no red' | head -n 1)"
[ -n "$dis" ] || { echo "  stages.md: no line saying disputes get no red proof"; fails=$((fails+1)); }
has "stages.md: the no-red-proof line limits disputes to after the first builder commit" 'disputes after the first builder commit|after the first builder commit' "$dis"

exit "$fails"
