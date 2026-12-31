#!/usr/bin/env bash
# kit/bin/slices/parent-command: the lines a closing message puts under Run next for the parent item.
source "$(dirname "$0")/../lib/lib.sh"
readonly OK=0 BROKEN=1 USAGE=2
readonly TWO=2 THREE=3
# the items of the cases: each parent with its slices or children
readonly BIG=12 BIG_A=13 BIG_B=14 BIG_C=15
readonly MID=16 MID_A=17 MID_B=18
readonly LOC=19 LOC_A=19.1 LOC_B=19.2
readonly LONE=20 LONE_A=21 UNORDERED=22 UNPLANNED=23 ABSENT=99
readonly XL=40 KID_A=41 KID_B=42 KID_C=43 SUB_A=44 SUB_B=45
readonly SIZED=50 SIZED_A=51 SIZED_B=52
readonly LOOPED=60 LOOPED_A=61 LOOPED_B=62
readonly XL_TWO=70 PART_A=71 PART_B=72 PART_C=73 PART_SUB_A=74 PART_SUB_B=75
readonly TOOL="$src/kit/bin/slices/parent-command"
tmp="$(mktemp -d)" || exit 1; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home" GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
export GIT_AUTHOR_NAME=fixture GIT_AUTHOR_EMAIL=test@example.invalid GIT_COMMITTER_NAME=fixture GIT_COMMITTER_EMAIL=test@example.invalid
unset AGENT_KIT_PROJECT
export SIZES="$tmp/sizes"
mkdir -p "$HOME" "$SIZES"
repo="$tmp/repo"
git init -q -b main "$repo"; cd "$repo" || exit 1
adapter() { printf '%s\n' "$1" >agent-kit.json; }
readonly FILE_SIZES='{"tracker":{"size":"cat \"$SIZES/<N>\""}}'
adapter "$FILE_SIZES"
echo private/ >.gitignore
git add -A; git commit -qm 'chore: start'

folder() { local d="$repo/private/features/$1-fixture"; mkdir -p "$d"; printf '%s\n' "$d"; }
size() { printf 'Size: %s\n' "$2" >"$(folder "$1")/item.md"; }   # size ID SIZE
plan() {   # plan ID SPEC-STATE BODY
  printf 'Spec: %s\n\n## Build order\n\n%s\n' "$2" "$3" >"$(folder "$1")/planning-handoff.md"
}
run() {   # run ARGS...: sets out, err and rc
  out="$("$TOOL" "$@" 2>"$tmp/err" </dev/null)"; rc=$?
  err="$(cat "$tmp/err")"
}
same() {   # same LABEL WANT GOT
  [ "$2" = "$3" ] || { printf '  %s: want\n%s\n  got\n%s\n' "$1" "$2" "$3"; fails=$((fails+1)); }
}
prints() {   # prints LABEL WANT ARGS...: exit 0 and exactly these lines
  local label="$1" want="$2"; shift ${TWO}
  run "$@"
  check "$label: exit" "$OK" "$rc"
  same "$label" "$want" "$out"
}

# --- case 1: two or more slices, not an XL ------------------------------------------------------------------------------------
# The first listed slice waits for another one, so the first slice to build is not the first line.
size ${BIG} L
plan ${BIG} approved "- ${BIG_B} Export button | after ${BIG_A} (uses the parser)"$'\n'"- ${BIG_A} Import screen | src/"$'\n'"- ${BIG_C} Help page | after ${BIG_B} (x)"
readonly SHIP='`/approve-ship 12` builds the full scope of #12: all 3 slices, one change request that waits for your merge.'
readonly SLICE='Slice by slice instead: `/build 12 slice:13` builds the first slice, Import screen.'
readonly CODEX_SHIP='`$approve-ship 12` builds the full scope of #12: all 3 slices, one change request that waits for your merge.'
readonly CODEX_SLICE='Slice by slice instead: `$build 12 slice:13` builds the first slice, Import screen.'
readonly PLAIN='`/build 12` builds the full scope of #12: all 3 slices in this order, one change request.'
prints "no --tool is claude" "$SHIP"$'\n'"$SLICE" ${BIG}
prints "claude" "$SHIP"$'\n'"$SLICE" ${BIG} --tool claude
prints "claude in T3" "$SHIP"$'\n'"$SLICE" ${BIG} --tool claude --in-t3
prints "codex in T3" "$CODEX_SHIP"$'\n'"$CODEX_SLICE" ${BIG} --tool codex --in-t3
prints "codex outside T3 has no slice line" "$CODEX_SHIP" ${BIG} --tool codex
prints "grok" "$PLAIN" ${BIG} --tool grok
prints "grok in T3" "$PLAIN" ${BIG} --tool grok --in-t3
prints "antigravity" "$PLAIN" ${BIG} --tool antigravity

size ${MID} M
plan ${MID} approved "- ${MID_A} One"$'\n'"- ${MID_B} Two"
prints "an M item with two slices" \
  "\`/approve-ship ${MID}\` builds the full scope of #${MID}: all 2 slices, one change request that waits for your merge."$'\n'"Slice by slice instead: \`/build ${MID} slice:${MID_A}\` builds the first slice, One." ${MID}

plan ${LOC} approved "- ${LOC_A} (local) One"$'\n'"- ${LOC_B} (local) Two"
prints "no size anywhere, local slices" \
  "\`/approve-ship ${LOC}\` builds the full scope of #${LOC}: all 2 slices, one change request that waits for your merge."$'\n'"Slice by slice instead: \`/build ${LOC} slice:${LOC_A}\` builds the first slice, One." ${LOC}

# --- case 2: --loop -----------------------------------------------------------------------------------------------------------
readonly LOOP='The autoloop runs the parent #12 and builds the full scope: all 3 slices, one change request. Nothing to type.'
readonly LOOP_SLICE='Slice by slice instead: stop the loop, then `/build 12 slice:13` builds the first slice, Import screen.'
readonly LOOP_CODEX_SLICE='Slice by slice instead: stop the loop, then `$build 12 slice:13` builds the first slice, Import screen.'
prints "loop" "$LOOP"$'\n'"$LOOP_SLICE" ${BIG} --loop
prints "loop, codex in T3" "$LOOP"$'\n'"$LOOP_CODEX_SLICE" ${BIG} --loop --tool codex --in-t3
prints "loop, codex outside T3" "$LOOP" ${BIG} --loop --tool codex
prints "loop, grok" "$LOOP" ${BIG} --loop --tool grok
prints "loop, antigravity" "$LOOP" ${BIG} --loop --tool antigravity

# --- case 4: nothing to say ---------------------------------------------------------------------------------------------------
size ${LONE} L; plan ${LONE} approved "- ${LONE_A} Only one"
prints "one slice" "" ${LONE}
prints "one slice with --loop" "" ${LONE} --loop
size ${UNORDERED} M; printf 'Spec: approved\n\nNo order.\n' >"$(folder ${UNORDERED})/planning-handoff.md"
prints "no build order" "" ${UNORDERED}
size ${UNPLANNED} S
prints "no planning handoff" "" ${UNPLANNED}
prints "no handoff folder" "" ${ABSENT}

# --- case 3: an XL walks its children -----------------------------------------------------------------------------------------
size ${XL} XL
plan ${XL} approved "- ${KID_A} Sign in | after nothing"$'\n'"- ${KID_B} Billing screen | src/billing/ | after ${KID_A} (uses the account)"$'\n'"- ${KID_C} Reports | after ${KID_B} (x)"
readonly PLAN_41='`/planning 41` plans the next child of #40, Sign in.'
prints "XL, the first child has no handoff" "$PLAN_41" ${XL}
prints "XL, codex" "\`\$planning ${KID_A}\` plans the next child of #${XL}, Sign in." ${XL} --tool codex
prints "--loop changes nothing for an XL" "$PLAN_41" ${XL} --loop

size ${KID_A} L; plan ${KID_A} "in progress" "- ${SUB_A} One"$'\n'"- ${SUB_B} Two"
prints "XL, the child's spec is not approved" "$PLAN_41" ${XL}

plan ${KID_A} approved "- ${SUB_A} Form"$'\n'"- ${SUB_B} Session | after ${SUB_A} (x)"
child="$(printf '%s\n%s' "\`/approve-ship ${KID_A}\` builds the full scope of #${KID_A}: all 2 slices, one change request that waits for your merge." \
  "Slice by slice instead: \`/build ${KID_A} slice:${SUB_A}\` builds the first slice, Form.")"
prints "XL, an approved child with two slices prints its own lines" "$child" ${XL}
prints "--loop changes nothing for an XL's approved child" "$child" ${XL} --loop
prints "XL, grok, an approved child" "\`/build ${KID_A}\` builds the full scope of #${KID_A}: all 2 slices in this order, one change request." ${XL} --tool grok

one_build() {   # one_build LABEL ITEM SIGIL ARGS...: one line that starts with that build command
  local label="$1" id="$2" sigil="$3"; shift ${THREE}
  run "$@"
  check "$label: exit" "$OK" "$rc"
  same "$label: lines" 1 "$(printf '%s\n' "$out" | grep -c .)"
  case "$out" in "\`${sigil}build $id\`"*) ;; *) echo "  $label: want a line starting \`${sigil}build $id\`, got: $out"; fails=$((fails+1)) ;; esac
}
plan ${KID_A} approved "- ${SUB_A} Only one"
one_build "XL, an approved child with one slice" ${KID_A} / ${XL}
one_build "XL, an approved child with one slice, codex" ${KID_A} '$' ${XL} --tool codex
printf 'Spec: approved\n' >"$(folder ${KID_A})/planning-handoff.md"
one_build "XL, an approved child with no slices" ${KID_A} / ${XL}

git commit -q --allow-empty -m "feat: sign in"$'\n\n'"Refs: #${KID_A}"
prints "XL, a landed child is passed over" "\`/planning ${KID_B}\` plans the next child of #${XL}, Billing screen." ${XL}
git commit -q --allow-empty -m "feat: reports"$'\n\n'"Refs: #${KID_C}"
prints "XL, the first child not landed, in the listed order" "\`/planning ${KID_B}\` plans the next child of #${XL}, Billing screen." ${XL}
git commit -q --allow-empty -m "feat: billing"$'\n\n'"Refs: #${KID_B}"
prints "XL, every child landed" "Every child of #${XL} has landed." ${XL}
prints "XL, every child landed, with --loop" "Every child of #${XL} has landed." ${XL} --loop

# --- --after: a child that is ready but not merged yet ------------------------------------------------------------------------
size ${XL_TWO} XL
plan ${XL_TWO} approved "- ${PART_A} First part"$'\n'"- ${PART_B} Second part | after ${PART_A} (x)"$'\n'"- ${PART_C} Third part | after ${PART_B} (y)"
readonly AFTER='After #71 merges: '
readonly PLAN_72='`/planning 72` plans the next child of #70, Second part.'
prints "--after passes over the ready child" "$AFTER$PLAN_72" ${XL_TWO} --after ${PART_A}
prints "--after, codex" "$AFTER""\`\$planning ${PART_B}\` plans the next child of #${XL_TWO}, Second part." ${XL_TWO} --after ${PART_A} --tool codex
prints "--after with --loop on an XL" "$AFTER$PLAN_72" ${XL_TWO} --loop --after ${PART_A}
prints "--after counts only that child as landed" \
  "After #${PART_B} merges: \`/planning ${PART_A}\` plans the next child of #${XL_TWO}, First part." ${XL_TWO} --after ${PART_B}
prints "without --after the ready child is still next" "\`/planning ${PART_A}\` plans the next child of #${XL_TWO}, First part." ${XL_TWO}

plan ${PART_B} approved "- ${PART_SUB_A} Form"$'\n'"- ${PART_SUB_B} Session | after ${PART_SUB_A} (x)"
two="$(printf '%s\n%s' "$AFTER""\`/approve-ship ${PART_B}\` builds the full scope of #${PART_B}: all 2 slices, one change request that waits for your merge." \
  "Slice by slice instead: \`/build ${PART_B} slice:${PART_SUB_A}\` builds the first slice, Form.")"
prints "--after, only the first line of an approved child's lines starts with it" "$two" ${XL_TWO} --after ${PART_A}
plan ${PART_B} approved "- ${PART_SUB_A} Only one"
prints "--after, an approved child with one slice" "$AFTER""\`/build ${PART_B}\` builds the full scope of #${PART_B}, Second part." ${XL_TWO} --after ${PART_A}

usage_error() {   # usage_error LABEL ARGS...: exit 2 with nothing on stdout
  local label="$1"; shift
  run "$@"
  check "$label: exit" "$USAGE" "$rc"
  same "$label: stdout" "" "$out"
}
usage_error "--after for an item that is not in the build order" ${XL_TWO} --after ${ABSENT}
usage_error "--after for the parent itself" ${XL_TWO} --after ${XL_TWO}
usage_error "--after on an item with no build order" ${UNORDERED} --after ${PART_A}
usage_error "--after with no value" ${XL_TWO} --after

git commit -q --allow-empty -m "feat: second part"$'\n\n'"Refs: #${PART_B}"
git commit -q --allow-empty -m "feat: third part"$'\n\n'"Refs: #${PART_C}"
prints "--after, nothing left after the ready child" "After #${PART_A} merges, every child of #${XL_TWO} has landed." ${XL_TWO} --after ${PART_A}

# --- where the size comes from ------------------------------------------------------------------------------------------------
plan ${SIZED} approved "- ${SIZED_A} First child"$'\n'"- ${SIZED_B} Second child"
readonly WALK='`/planning 51` plans the next child of #50, First child.'
readonly SHIPS='`/approve-ship 50` builds the full scope of #50: all 2 slices'
echo XL >"$SIZES/50"
prints "tracker.size says XL" "$WALK" ${SIZED}
size ${SIZED} L
run ${SIZED}; contains "the Size line wins over tracker.size" "$SHIPS" "$out"
size ${SIZED} XL; echo L >"$SIZES/${SIZED}"
prints "a Size line of XL wins over tracker.size" "$WALK" ${SIZED}
rm "$(folder ${SIZED})/item.md"
adapter '{"tracker":{"size":"agent: read the size of <N>"}}'
run ${SIZED}; check "an agent: size is skipped: exit" "$OK" "$rc"; contains "an agent: size is skipped" "$SHIPS" "$out"
adapter "$FILE_SIZES"

# --- errors -------------------------------------------------------------------------------------------------------------------
size ${LOOPED} L; plan ${LOOPED} approved "- ${LOOPED_A} One | after ${LOOPED_B} (x)"$'\n'"- ${LOOPED_B} Two | after ${LOOPED_A} (y)"
run ${LOOPED}
check "a cycle: exit" "$BROKEN" "$rc"
same "a cycle: nothing on stdout" "" "$out"
same "a cycle: stderr lines" 1 "$(printf '%s\n' "$err" | grep -c .)"

run; check "no arguments" "$USAGE" "$rc"
run ${BIG} ${BIG_A}; check "two ids" "$USAGE" "$rc"
run ${BIG} --nope; check "an unknown flag" "$USAGE" "$rc"
run ${BIG} --tool; check "--tool with no value" "$USAGE" "$rc"
run ${BIG} --tool cursor; check "an unknown tool" "$USAGE" "$rc"
run ../x; check "a bad id" "$USAGE" "$rc"
run -h; check "-h: exit" "$OK" "$rc"; contains "-h names the script" parent-command "$out"; contains "-h names --in-t3" --in-t3 "$out"; contains "-h names --after" --after "$out"

[ "$fails" -eq 0 ] && echo "parent-command: all tests pass"
exit "$fails"
