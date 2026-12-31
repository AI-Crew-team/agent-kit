#!/usr/bin/env bash
# kit/bin/stages/parent-command: the lines a closing message puts under Run next for the parent item.
source "$(dirname "$0")/../lib/lib.sh"
readonly OK=0 BROKEN=1 USAGE=2
readonly TOOL="$src/kit/bin/stages/parent-command"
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
  local label="$1" want="$2"; shift 2
  run "$@"
  check "$label: exit" "$OK" "$rc"
  same "$label" "$want" "$out"
}

# --- case 1: two or more slices, not an XL ------------------------------------------------------------------------------------
# The first listed slice waits for another one, so the first slice to build is not the first line.
size 12 L
plan 12 approved $'- 14 Export button | after 13 (uses the parser)\n- 13 Import screen | src/\n- 15 Help page | after 14 (x)'
readonly SHIP='`/approve-ship 12` builds the full scope of #12: all 3 slices, one change request that waits for your merge.'
readonly SLICE='Slice by slice instead: `/build 12 slice:13` builds the first slice, Import screen.'
readonly CODEX_SHIP='`$approve-ship 12` builds the full scope of #12: all 3 slices, one change request that waits for your merge.'
readonly CODEX_SLICE='Slice by slice instead: `$build 12 slice:13` builds the first slice, Import screen.'
readonly PLAIN='`/build 12` builds the full scope of #12: all 3 slices in this order, one change request.'
prints "no --tool is claude" "$SHIP"$'\n'"$SLICE" 12
prints "claude" "$SHIP"$'\n'"$SLICE" 12 --tool claude
prints "claude in T3" "$SHIP"$'\n'"$SLICE" 12 --tool claude --in-t3
prints "codex in T3" "$CODEX_SHIP"$'\n'"$CODEX_SLICE" 12 --tool codex --in-t3
prints "codex outside T3 has no slice line" "$CODEX_SHIP" 12 --tool codex
prints "grok" "$PLAIN" 12 --tool grok
prints "grok in T3" "$PLAIN" 12 --tool grok --in-t3
prints "antigravity" "$PLAIN" 12 --tool antigravity

size 16 M
plan 16 approved $'- 17 One\n- 18 Two'
prints "an M item with two slices" \
  '`/approve-ship 16` builds the full scope of #16: all 2 slices, one change request that waits for your merge.'$'\n''Slice by slice instead: `/build 16 slice:17` builds the first slice, One.' 16

plan 19 approved $'- 19.1 (local) One\n- 19.2 (local) Two'
prints "no size anywhere, local slices" \
  '`/approve-ship 19` builds the full scope of #19: all 2 slices, one change request that waits for your merge.'$'\n''Slice by slice instead: `/build 19 slice:19.1` builds the first slice, One.' 19

# --- case 2: --loop -----------------------------------------------------------------------------------------------------------
readonly LOOP='The autoloop runs the parent #12 and builds the full scope: all 3 slices, one change request. Nothing to type.'
readonly LOOP_SLICE='Slice by slice instead: stop the loop, then `/build 12 slice:13` builds the first slice, Import screen.'
readonly LOOP_CODEX_SLICE='Slice by slice instead: stop the loop, then `$build 12 slice:13` builds the first slice, Import screen.'
prints "loop" "$LOOP"$'\n'"$LOOP_SLICE" 12 --loop
prints "loop, codex in T3" "$LOOP"$'\n'"$LOOP_CODEX_SLICE" 12 --loop --tool codex --in-t3
prints "loop, codex outside T3" "$LOOP" 12 --loop --tool codex
prints "loop, grok" "$LOOP" 12 --loop --tool grok
prints "loop, antigravity" "$LOOP" 12 --loop --tool antigravity

# --- case 4: nothing to say ---------------------------------------------------------------------------------------------------
size 20 L; plan 20 approved $'- 21 Only one'
prints "one slice" "" 20
prints "one slice with --loop" "" 20 --loop
size 22 M; printf 'Spec: approved\n\nNo order.\n' >"$(folder 22)/planning-handoff.md"
prints "no build order" "" 22
size 23 S
prints "no planning handoff" "" 23
prints "no handoff folder" "" 99

# --- case 3: an XL walks its children -----------------------------------------------------------------------------------------
size 40 XL
plan 40 approved $'- 41 Sign in | after nothing\n- 42 Billing screen | src/billing/ | after 41 (uses the account)\n- 43 Reports | after 42 (x)'
readonly PLAN_41='`/planning 41` plans the next child of #40, Sign in.'
prints "XL, the first child has no handoff" "$PLAN_41" 40
prints "XL, codex" '`$planning 41` plans the next child of #40, Sign in.' 40 --tool codex
prints "--loop changes nothing for an XL" "$PLAN_41" 40 --loop

size 41 L; plan 41 "in progress" $'- 44 One\n- 45 Two'
prints "XL, the child's spec is not approved" "$PLAN_41" 40

plan 41 approved $'- 44 Form\n- 45 Session | after 44 (x)'
child="$(printf '%s\n%s' '`/approve-ship 41` builds the full scope of #41: all 2 slices, one change request that waits for your merge.' \
  'Slice by slice instead: `/build 41 slice:44` builds the first slice, Form.')"
prints "XL, an approved child with two slices prints its own lines" "$child" 40
prints "--loop changes nothing for an XL's approved child" "$child" 40 --loop
prints "XL, grok, an approved child" '`/build 41` builds the full scope of #41: all 2 slices in this order, one change request.' 40 --tool grok

one_build() {   # one_build LABEL ITEM SIGIL ARGS...: one line that starts with that build command
  local label="$1" id="$2" sigil="$3"; shift 3
  run "$@"
  check "$label: exit" "$OK" "$rc"
  same "$label: lines" 1 "$(printf '%s\n' "$out" | grep -c .)"
  case "$out" in "\`${sigil}build $id\`"*) ;; *) echo "  $label: want a line starting \`${sigil}build $id\`, got: $out"; fails=$((fails+1)) ;; esac
}
plan 41 approved $'- 44 Only one'
one_build "XL, an approved child with one slice" 41 / 40
one_build "XL, an approved child with one slice, codex" 41 '$' 40 --tool codex
printf 'Spec: approved\n' >"$(folder 41)/planning-handoff.md"
one_build "XL, an approved child with no slices" 41 / 40

git commit -q --allow-empty -m $'feat: sign in\n\nRefs: #41'
prints "XL, a landed child is passed over" '`/planning 42` plans the next child of #40, Billing screen.' 40
git commit -q --allow-empty -m $'feat: reports\n\nRefs: #43'
prints "XL, the first child not landed, in the listed order" '`/planning 42` plans the next child of #40, Billing screen.' 40
git commit -q --allow-empty -m $'feat: billing\n\nRefs: #42'
prints "XL, every child landed" 'Every child of #40 has landed.' 40
prints "XL, every child landed, with --loop" 'Every child of #40 has landed.' 40 --loop

# --- --after: a child that is ready but not merged yet ------------------------------------------------------------------------
size 70 XL
plan 70 approved $'- 71 First part\n- 72 Second part | after 71 (x)\n- 73 Third part | after 72 (y)'
readonly AFTER='After #71 merges: '
readonly PLAN_72='`/planning 72` plans the next child of #70, Second part.'
prints "--after passes over the ready child" "$AFTER$PLAN_72" 70 --after 71
prints "--after, codex" "$AFTER"'`$planning 72` plans the next child of #70, Second part.' 70 --after 71 --tool codex
prints "--after with --loop on an XL" "$AFTER$PLAN_72" 70 --loop --after 71
prints "--after counts only that child as landed" \
  'After #72 merges: `/planning 71` plans the next child of #70, First part.' 70 --after 72
prints "without --after the ready child is still next" '`/planning 71` plans the next child of #70, First part.' 70

plan 72 approved $'- 74 Form\n- 75 Session | after 74 (x)'
two="$(printf '%s\n%s' "$AFTER"'`/approve-ship 72` builds the full scope of #72: all 2 slices, one change request that waits for your merge.' \
  'Slice by slice instead: `/build 72 slice:74` builds the first slice, Form.')"
prints "--after, only the first line of an approved child's lines starts with it" "$two" 70 --after 71
plan 72 approved $'- 74 Only one'
prints "--after, an approved child with one slice" "$AFTER"'`/build 72` builds the full scope of #72, Second part.' 70 --after 71

usage_error() {   # usage_error LABEL ARGS...: exit 2 with nothing on stdout
  local label="$1"; shift
  run "$@"
  check "$label: exit" "$USAGE" "$rc"
  same "$label: stdout" "" "$out"
}
usage_error "--after for an item that is not in the build order" 70 --after 99
usage_error "--after for the parent itself" 70 --after 70
usage_error "--after on an item with no build order" 22 --after 71
usage_error "--after with no value" 70 --after

git commit -q --allow-empty -m $'feat: second part\n\nRefs: #72'
git commit -q --allow-empty -m $'feat: third part\n\nRefs: #73'
prints "--after, nothing left after the ready child" 'After #71 merges, every child of #70 has landed.' 70 --after 71

# --- where the size comes from ------------------------------------------------------------------------------------------------
plan 50 approved $'- 51 First child\n- 52 Second child'
readonly WALK='`/planning 51` plans the next child of #50, First child.'
readonly SHIPS='`/approve-ship 50` builds the full scope of #50: all 2 slices'
echo XL >"$SIZES/50"
prints "tracker.size says XL" "$WALK" 50
size 50 L
run 50; contains "the Size line wins over tracker.size" "$SHIPS" "$out"
size 50 XL; echo L >"$SIZES/50"
prints "a Size line of XL wins over tracker.size" "$WALK" 50
rm "$(folder 50)/item.md"
adapter '{"tracker":{"size":"agent: read the size of <N>"}}'
run 50; check "an agent: size is skipped: exit" "$OK" "$rc"; contains "an agent: size is skipped" "$SHIPS" "$out"
adapter "$FILE_SIZES"

# --- errors -------------------------------------------------------------------------------------------------------------------
size 60 L; plan 60 approved $'- 61 One | after 62 (x)\n- 62 Two | after 61 (y)'
run 60
check "a cycle: exit" "$BROKEN" "$rc"
same "a cycle: nothing on stdout" "" "$out"
same "a cycle: stderr lines" 1 "$(printf '%s\n' "$err" | grep -c .)"

run; check "no arguments" "$USAGE" "$rc"
run 12 13; check "two ids" "$USAGE" "$rc"
run 12 --nope; check "an unknown flag" "$USAGE" "$rc"
run 12 --tool; check "--tool with no value" "$USAGE" "$rc"
run 12 --tool cursor; check "an unknown tool" "$USAGE" "$rc"
run ../x; check "a bad id" "$USAGE" "$rc"
run -h; check "-h: exit" "$OK" "$rc"; contains "-h names the script" parent-command "$out"; contains "-h names --in-t3" --in-t3 "$out"; contains "-h names --after" --after "$out"

[ "$fails" -eq 0 ] && echo "parent-command: all tests pass"
exit "$fails"
