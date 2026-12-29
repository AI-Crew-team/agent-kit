#!/usr/bin/env bash
# kit/bin/gates/test-first: the orchestrator's proof that a slice went test first. Fixture repos and adapter are made up; the adapter
# lives outside the repo (AGENT_KIT_PROJECT) so the tree stays clean.
#
# Interface these tests fix (the builder implements exactly this):
#   test-first --red --base REF   run in the slice worktree between the test author and the builder: HEAD is the test commit T.
#   test-first --base REF         run after the builder and `check-commit` passed on HEAD.
#   Both refuse a dirty tree (untracked files count) with exit 2.
#   Order rules, on `git rev-list --reverse --no-merges REF..HEAD` (merges skipped, commits of REF's own history not counted):
#     a. the first commit carries the trailer `Stage: test` (a trailer in the last paragraph; a line higher up does not count);
#     b. a commit without it touches no `test_paths` file;
#     c. a commit with it touches only `test_paths` files.
#     A break is exit 1 with a line per offending commit. `test_paths` come from the adapter, globs as in check-tests.sh.
#   --red: after the order check, runs the adapter's `check` with `sh -c` in the worktree.
#     check fails (red): writes <git common dir>/agent-kit/red/<T>, exit 0.
#     check passes: exit 1, the output says "false pass".
#     every file of the leading run of `Stage: test` commits is under .claude/skills/verify-*/features/: check not run,
#     a red-skipped record is written, exit 0.
#   --base (after build): runs no check. T is the last commit of the leading run of `Stage: test` commits. Needs the red (or
#     red-skipped) record for T and the check-commit record <git common dir>/agent-kit/checks/<HEAD>; either missing is exit 2.
#   --no-tests REASON (only with --base, after the build): no first-commit rule; rules b and c still apply; the reason
#     is printed; exit 0 once the check-commit record for HEAD exists. A Tests: none slice has no test author and no red run:
#     --red --no-tests is refused, exit 2, the message says --no-tests applies after the build.
#   Exit 2 also: no non-merge commits in REF..HEAD, no `test_paths`, no `check` (--red).
#   Log: one JSON line per run in test-first.jsonl, in the folder of $AGENT_KIT_CHECK_LOG when set, else
#   ~/.local/state/agent-kit/; never in checks.jsonl. Field `result`: red, red-skipped, false-pass, order-ok, order-broken,
#   no-tests, refused.
source "$(dirname "$0")/../lib/lib.sh"
# shellcheck source=../lib/load-stub.sh
source "$(dirname "$0")/../lib/load-stub.sh"
readonly RAN_SECONDS=100
readonly BAD_ROWS_SHOWN=3
readonly EXIT_USAGE=2
readonly SECOND_EDIT=2
readonly MIN_LOG_ROWS=10
readonly DIFF_LINES_SHOWN=10
readonly PASS_MAX_AGE_SECS=604800   # lib.sh LIB_PASS_MAX_AGE
readonly SHA_BITS=256
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
unset AGENT_KIT_PROJECT AGENT_KIT_CHECK_LOG
tf="$src/kit/bin/gates/test-first"
export AGENT_KIT_CHECK_LOG="$tmp/state/checks.jsonl"
tlog="$tmp/state/test-first.jsonl"
# fake load and CPUs for the run time and load keys of the log (#286)
stub="$tmp/stub"; install_load_stub "$stub"
export PATH="$stub:$PATH" AGENT_KIT_LOADAVG_FILE="$stub/load"

runs="$tmp/runs"     # the fake check appends a line here each time it runs
adapter="$tmp/adapter.json"
TEST_PATHS='["tests/**","**/*.test.ts","src/*.spec.js",".claude/skills/verify-*/features/**"]'
FAIL_CHECK="echo CHECK-OUTPUT-LINE; pwd >$tmp/cwd; echo run >>$runs; exit 1"
PASS_CHECK="echo CHECK-OUTPUT-LINE; echo run >>$runs; exit 0"
set_adapter() {   # set_adapter CHECK [TEST_PATHS_JSON]   (CHECK empty: no check key)
  jq -nc --arg c "$1" --argjson t "${2:-$TEST_PATHS}" '{test_paths: $t} + (if $c == "" then {} else {check: $c} end)' >"$adapter"
  export AGENT_KIT_PROJECT="$adapter"
}
ran() { if [ -f "$runs" ]; then wc -l <"$runs" | tr -d ' '; else echo 0; fi; }
nrows() { if [ -f "$tlog" ]; then wc -l <"$tlog" | tr -d ' '; else echo 0; fi; }
last_result() { tail -n 1 "$tlog" 2>/dev/null | jq -r .result 2>/dev/null; }
is() { [ "$2" = "$3" ] || { echo "  $1: expected '$2', got '$3'"; fails=$((fails+1)); }; }

# mk NAME: a repo $tmp/NAME with one commit on main, then on branch slice. Sets R.
mk() {
  R="$tmp/$1"
  git init -q -b main "$R"
  git -C "$R" config user.email t@example.com; git -C "$R" config user.name t; git -C "$R" config commit.gpgsign false
  w src/app.js $'a\nb\n'; w src/a.spec.js $'a\n'; w src/a/b.spec.js $'a\n'; w tests/seed.test.sh $'one\n'; w docs/readme.md $'one\n'
  git -C "$R" add -A; git -C "$R" commit -q -m base
  git -C "$R" checkout -q -b slice
  common="$R/.git"
}
w() { mkdir -p "$(dirname "$R/$1")"; printf '%s' "$2" >"$R/$1"; }
head_of() { git -C "$R" rev-parse HEAD; }
# cm MESSAGE: commit everything. tc FILE: a test commit (Stage: test). bc FILE: a builder commit (no trailer).
cm() { git -C "$R" add -A; printf '%s\n' "$1" | git -C "$R" commit -q -F -; }
tc() { w "$1" "t$RANDOM"$'\n'; cm "$(printf 'tests for %s\n\nStage: test' "$1")"; }
bc() { w "$1" "b$RANDOM"$'\n'; cm "build $1"; }
red_rec() { echo "$common/agent-kit/red/$1"; }
green_rec() { echo "$common/agent-kit/checks/$1"; }
fake_red() { mkdir -p "$common/agent-kit/red"; date -u +%Y-%m-%dT%H:%M:%SZ >"$(red_rec "$1")"; }
# fake_green: the evidence check-commit leaves for the checkout's HEAD: a marker made for the declared check's identity.
fake_green() { ( cd "${WT:-$R}" && source "$src/kit/bin/lib.sh" && check_pass_record "$(git rev-parse HEAD)" "$(check_identity)" ); }
# bare_green [REV]: what an older check-commit, or an agent with a shell, could leave: a marker with no identity.
bare_green() { mkdir -p "$common/agent-kit/checks"; date -u +%Y-%m-%dT%H:%M:%SZ >"$(green_rec "${1:-$(head_of)}")"; }
# t_run ARGS...: run test-first in $R; out and rc are set.
t_run() { out="$( cd "${WT:-$R}" && "$tf" "$@" 2>&1 )"; rc=$?; }
reset() { rm -f "$runs"; }

[ -f "$tf" ] || { echo "  test-first: $tf does not exist"; fails=$((fails+1)); }
[ -x "$tf" ] || { echo "  test-first: $tf is not executable"; fails=$((fails+1)); }

# --- --red: the check fails, so the tests are red: record, exit 0 ------------------------------------------------------------
set_adapter "$FAIL_CHECK"
mk red1; tc tests/a.test.sh; T="$(head_of)"
reset; t_run --red --base main
check "red: failing check is a good red" 0 "$rc"
check "red: check ran once" 1 "$(ran)"
[ "$(cat "$tmp/cwd" 2>/dev/null)" = "$R" ] || { echo "  red: check ran in '$(cat "$tmp/cwd" 2>/dev/null)', not in the worktree"; fails=$((fails+1)); }
[ -s "$(red_rec "$T")" ] || { echo "  red: no record at $(red_rec "$T")"; fails=$((fails+1)); }
check "red: one log row" 1 "$(nrows)"
is "red: result" red "$(last_result)"
[ ! -e "$tmp/state/checks.jsonl" ] || { echo "  red: wrote to checks.jsonl"; fails=$((fails+1)); }

# --- --red: the check passes with no code: false pass, exit 1, no record ---------------------------------------------------------
set_adapter "$PASS_CHECK"
mk fp; tc tests/a.test.sh; T="$(head_of)"
reset; before="$(nrows)"; t_run --red --base main
check "false pass" 1 "$rc"
contains "false pass: says so" "false pass" "$out"
check "false pass: check ran" 1 "$(ran)"
[ ! -e "$(red_rec "$T")" ] || { echo "  false pass: a red record was written"; fails=$((fails+1)); }
check "false pass: one more log row" $((before+1)) "$(nrows)"
is "false pass: result" false-pass "$(last_result)"

# --- --red refuses a dirty tree: exit 2, check never runs ------------------------------------------------------------------------
set_adapter "$FAIL_CHECK"
mk dirty; tc tests/a.test.sh; T="$(head_of)"
echo changed >>"$R/docs/readme.md"
reset; before="$(nrows)"; t_run --red --base main
check "red: modified tracked file" "$EXIT_USAGE" "$rc"
[ -n "$out" ] || { echo "  red dirty: no reason printed"; fails=$((fails+1)); }
check "red dirty: check not run" 0 "$(ran)"
[ ! -e "$(red_rec "$T")" ] || { echo "  red dirty: a record was written"; fails=$((fails+1)); }
check "red dirty: one more log row" $((before+1)) "$(nrows)"
is "red dirty: result" refused "$(last_result)"
git -C "$R" checkout -q -- docs/readme.md
echo scratch >"$R/untracked.txt"
t_run --red --base main; check "red: untracked file counts as dirty" "$EXIT_USAGE" "$rc"
check "red untracked: check not run" 0 "$(ran)"
rm "$R/untracked.txt"
t_run --red --base main; check "red: clean again" 0 "$rc"

# --- --red: only feature files in the test commits: check not run, red-skipped --------------------------------------------------
set_adapter "$FAIL_CHECK"
mk feat
tc .claude/skills/verify-app/features/a.md; T="$(head_of)"
reset; t_run --red --base main
check "feature files only: skipped" 0 "$rc"
check "feature files only: check not run" 0 "$(ran)"
[ -s "$(red_rec "$T")" ] || { echo "  feature files only: no record at $(red_rec "$T")"; fails=$((fails+1)); }
is "feature files only: result" red-skipped "$(last_result)"
bc src/app.js; fake_green
t_run --base main; check "feature files only: after build passes on the skip record" 0 "$rc"
check "feature files only: after build runs no check" 0 "$(ran)"
# a feature file plus a real test file: the check runs
mk feat2
w .claude/skills/verify-app/features/a.md $'f\n'; w tests/b.test.sh $'x\n'; cm "$(printf 'mixed\n\nStage: test')"
reset; t_run --red --base main
check "feature and test file: check runs, red" 0 "$rc"
check "feature and test file: check ran" 1 "$(ran)"
is "feature and test file: result" red "$(last_result)"
# a leading run of two test commits: the feature-only rule looks at every file of the run
mk feat3
tc .claude/skills/verify-app/features/a.md; tc tests/c.test.sh
reset; t_run --red --base main
check "feature commit then test commit: check runs" 1 "$(ran)"
is "feature commit then test commit: result" red "$(last_result)"

# --- after build: ok, runs no check -------------------------------------------------------------------------------------------------
set_adapter "$FAIL_CHECK"
mk ok1; tc tests/a.test.sh; T="$(head_of)"
t_run --red --base main; check "ok: red first" 0 "$rc"
bc src/app.js; fake_green
reset; before="$(nrows)"; t_run --base main
check "after build: order ok" 0 "$rc"
check "after build: runs no check" 0 "$(ran)"
check "after build: one more log row" $((before+1)) "$(nrows)"
is "after build: result" order-ok "$(last_result)"
# a later Stage: test commit (a review-fix round) is allowed; T stays the last commit of the leading run
tc tests/later.test.sh; fake_green
t_run --base main; check "a later test commit after the build" 0 "$rc"
# several builder commits
bc src/b.js; bc src/c.js; fake_green
t_run --base main; check "several builder commits" 0 "$rc"
# a linked worktree shares the common dir
mk lw; tc tests/a.test.sh; T="$(head_of)"
git -C "$R" checkout -q main; git -C "$R" worktree add -q --detach "$tmp/lw-wt" slice
WT="$tmp/lw-wt"
reset; t_run --red --base main; check "linked worktree: red" 0 "$rc"
[ -s "$(red_rec "$T")" ] || { echo "  linked worktree: record not in the common git dir"; fails=$((fails+1)); }
printf 'x\n' >"$tmp/lw-wt/src/app.js"; git -C "$tmp/lw-wt" add -A; git -C "$tmp/lw-wt" commit -q -m "build"
fake_green
t_run --base main; check "linked worktree: after build" 0 "$rc"
WT=""

# --- two test commits: T is the last of the leading run --------------------------------------------------------------------------------
mk two; tc tests/a.test.sh; T1="$(head_of)"; tc tests/b.test.sh; T2="$(head_of)"
t_run --red --base main
[ -s "$(red_rec "$T2")" ] || { echo "  two test commits: no record for the last one ($T2)"; fails=$((fails+1)); }
[ ! -e "$(red_rec "$T1")" ] || { echo "  two test commits: a record for the first one"; fails=$((fails+1)); }
bc src/app.js; fake_green
t_run --base main; check "two test commits: ok" 0 "$rc"
rm -f "$(red_rec "$T2")"; fake_red "$T1"
t_run --base main; check "two test commits: the record of the first one is not enough" "$EXIT_USAGE" "$rc"

# --- order rules, after build ---------------------------------------------------------------------------------------------------------
set_adapter "$FAIL_CHECK"
# the first commit is a builder commit
mk o1; bc src/app.js; tc tests/a.test.sh; fake_green
reset; before="$(nrows)"; t_run --base main
check "first commit without Stage: test" 1 "$rc"
[ -n "$out" ] || { echo "  first commit: nothing printed"; fails=$((fails+1)); }
check "first commit: runs no check" 0 "$(ran)"
check "first commit: one more log row" $((before+1)) "$(nrows)"
is "first commit: result" order-broken "$(last_result)"
# the same in --red mode: no check run
mk o1r; bc src/app.js
reset; t_run --red --base main
check "red: first commit without Stage: test" 1 "$rc"
check "red: first commit: check not run" 0 "$(ran)"
is "red: first commit: result" order-broken "$(last_result)"
# a Stage: test line higher in the body is not a trailer
mk o2; w tests/a.test.sh $'x\n'; cm "$(printf 'tests\n\nStage: test\n\nSome closing words, so the line above is no trailer.')"
bc src/app.js; fake_green
t_run --base main; check "Stage: test not in the last paragraph" 1 "$rc"
mk o2r; w tests/a.test.sh $'x\n'; cm "$(printf 'tests\n\nStage: test\n\nSome closing words, so the line above is no trailer.')"
reset; t_run --red --base main; check "red: Stage: test not in the last paragraph" 1 "$rc"
check "red: Stage: test not in the last paragraph: check not run" 0 "$(ran)"
# a builder commit touches a test file
mk o3; tc tests/a.test.sh; T="$(head_of)"; fake_red "$T"
w src/app.js $'q\n'; w tests/a.test.sh $'edited\n'; cm "build and edit a test"; fake_green
reset; t_run --base main; check "builder commit touches a test file" 1 "$rc"
contains "builder commit touches a test file: names it" "tests/a.test.sh" "$out"
is "builder touches a test: result" order-broken "$(last_result)"
# a builder commit touches a test file matched by a *.test.ts glob and by src/*.spec.js
mk o3b; tc tests/a.test.sh; fake_red "$(head_of)"; w lib/deep/y.test.ts $'x\n'; cm "build"; fake_green
t_run --base main; check "builder commit touches **/*.test.ts file" 1 "$rc"
mk o3c; tc tests/a.test.sh; fake_red "$(head_of)"; w src/a.spec.js $'x\n'; cm "build"; fake_green
t_run --base main; check "builder commit touches src/*.spec.js file" 1 "$rc"
mk o3d; tc tests/a.test.sh; fake_red "$(head_of)"; w src/a/b.spec.js $'x\n'; cm "build"; fake_green
t_run --base main; check "src/*.spec.js is one segment: src/a/b.spec.js is not a test file" 0 "$rc"
# a test commit touches code
mk o4; w tests/a.test.sh $'x\n'; w src/app.js $'changed\n'; cm "$(printf 'tests and code\n\nStage: test')"; T="$(head_of)"; fake_red "$T"
bc src/b.js; fake_green
reset; t_run --base main; check "test commit touches code" 1 "$rc"
contains "test commit touches code: names it" "src/app.js" "$out"
mk o4r; w tests/a.test.sh $'x\n'; w src/app.js $'changed\n'; cm "$(printf 'tests and code\n\nStage: test')"
reset; t_run --red --base main; check "red: test commit touches code" 1 "$rc"
check "red: test commit touches code: check not run" 0 "$(ran)"
# a later test commit that touches code
mk o5; tc tests/a.test.sh; fake_red "$(head_of)"; bc src/app.js
w tests/z.test.sh $'x\n'; w src/other.js $'y\n'; cm "$(printf 'late tests and code\n\nStage: test')"; fake_green
t_run --base main; check "later test commit touches code" 1 "$rc"
# every offending commit is named
mk o6; tc tests/a.test.sh; fake_red "$(head_of)"
w tests/a.test.sh $'e1\n'; cm "edit 1"; s1="$(git -C "$R" rev-parse --short HEAD)"
w tests/a.test.sh $'e2\n'; cm "edit $SECOND_EDIT"; s2="$(git -C "$R" rev-parse --short HEAD)"; fake_green
t_run --base main; check "two offending commits" 1 "$rc"
contains "two offending commits: first named" "$s1" "$out"; contains "two offending commits: second named" "$s2" "$out"

# --- merge commits are skipped ------------------------------------------------------------------------------------------------------------
mk mg; tc tests/a.test.sh; T="$(head_of)"; fake_red "$T"
git -C "$R" checkout -q -b side "$T"; w src/side.js $'s\n'; cm "side work"
git -C "$R" checkout -q slice; bc src/app.js
git -C "$R" merge -q --no-ff --no-commit side >/dev/null 2>&1
w tests/a.test.sh $'edited while merging\n'
git -C "$R" add -A; git -C "$R" commit -q -m "merge side"
[ "$(git -C "$R" rev-list --merges main..HEAD | wc -l | tr -d ' ')" = 1 ] || { echo "  merge fixture: no merge commit"; fails=$((fails+1)); }
fake_green
t_run --base main; check "a merge commit touching a test file is skipped" 0 "$rc"
# a merge as the newest commit does not hide an order break before it
mk mg2; bc src/app.js; tc tests/a.test.sh
git -C "$R" checkout -q -b side2 main; w src/side.js $'s\n'; cm "side"; git -C "$R" checkout -q slice
git -C "$R" merge -q --no-ff -m "merge side2" side2; fake_green
t_run --base main; check "order break before a merge" 1 "$rc"

# --- an empty Stage: test commit is not "only feature files": the check runs ---------------------------------------------------------
set_adapter "$FAIL_CHECK"
mk emp; git -C "$R" commit -q --allow-empty -m "$(printf 'tests (none yet)\n\nStage: test')"; T="$(head_of)"
reset; t_run --red --base main
check "empty Stage: test commit: red run happens, red" 0 "$rc"
check "empty Stage: test commit: check ran" 1 "$(ran)"
[ -s "$(red_rec "$T")" ] || { echo "  empty Stage: test commit: no record at $(red_rec "$T")"; fails=$((fails+1)); }
is "empty Stage: test commit: result is red, not red-skipped" red "$(last_result)"
set_adapter "$PASS_CHECK"
mk emp2; git -C "$R" commit -q --allow-empty -m "$(printf 'tests (none yet)\n\nStage: test')"
reset; t_run --red --base main; check "empty Stage: test commit: a passing check is a false pass" 1 "$rc"
check "empty Stage: test commit, false pass: check ran" 1 "$(ran)"
set_adapter "$FAIL_CHECK"

# --- the test author commits again (dispute) before any builder commit: the orchestrator reruns --red ---------------------------------
mk dsp; tc tests/a.test.sh; T1="$(head_of)"
reset; t_run --red --base main; check "dispute: --red on T1" 0 "$rc"
[ -s "$(red_rec "$T1")" ] || { echo "  dispute: no record for T1"; fails=$((fails+1)); }
tc tests/b.test.sh; T2="$(head_of)"
t_run --red --base main; check "dispute: --red again on T2" 0 "$rc"
[ -s "$(red_rec "$T2")" ] || { echo "  dispute: no red record for T2 ($(red_rec "$T2"))"; fails=$((fails+1)); }
is "dispute: result of the rerun" red "$(last_result)"
bc src/app.js; fake_green
t_run --base main; check "dispute: after build with the rerun record" 0 "$rc"
# without the rerun, the record for T2 is missing: exit 2 naming the red record
mk dsp2; tc tests/a.test.sh; t_run --red --base main; check "dispute, no rerun: --red on T1" 0 "$rc"
tc tests/b.test.sh; bc src/app.js; fake_green
t_run --base main; check "dispute, no rerun: --base" "$EXIT_USAGE" "$rc"
contains "dispute, no rerun: names the red record" "red record" "$out"
contains "dispute, no rerun: says what to run" "test-first --red" "$out"

# --- exit 2: records, empty range, setup -------------------------------------------------------------------------------------------------------
set_adapter "$FAIL_CHECK"
mk r0; tc tests/a.test.sh; bc src/app.js; fake_green
reset; before="$(nrows)"; t_run --base main
check "no red record" "$EXIT_USAGE" "$rc"
contains "no red record: says what to run" "test-first --red" "$out"
check "no red record: runs no check" 0 "$(ran)"
mk r1; tc tests/a.test.sh; fake_red "$(head_of)"; bc src/app.js
t_run --base main; check "no check-commit record" "$EXIT_USAGE" "$rc"
contains "no check-commit record: says what to run" "check-commit" "$out"
# the check-commit record is for HEAD, not an older commit
git -C "$R" checkout -q --detach HEAD~1; fake_green; git -C "$R" checkout -q slice
t_run --base main; check "check-commit record of an older commit" "$EXIT_USAGE" "$rc"

# Only evidence of a pass of the declared check counts. A marker that any shell could write proves nothing.
saved_adapter="$(cat "$adapter")"
set_adapter "$PASS_CHECK"
mk ev1; tc tests/a.test.sh; fake_red "$(head_of)"; bc src/app.js
bare_green; t_run --base main
check "a bare marker is no pass" "$EXIT_USAGE" "$rc"; contains "a bare marker: says what to run" "check-commit" "$out"
printf 'stamp\nidentity=%s\n' "$(printf x | shasum -a $SHA_BITS | cut -d' ' -f1)" >"$(green_rec "$(head_of)")"
t_run --base main; check "a marker with another check's identity is no pass" "$EXIT_USAGE" "$rc"
printf 'stamp\nidentity=%s\nepoch=not-a-number\n' "$(cd "$R" && source "$src/kit/bin/lib.sh" && check_identity)" >"$(green_rec "$(head_of)")"
t_run --base main; check "a marker with a bad epoch is no pass" "$EXIT_USAGE" "$rc"
t_run --base main --no-tests "copy change only"; check "--no-tests: a marker with a bad epoch is no pass" "$EXIT_USAGE" "$rc"
rm -f "$(green_rec "$(head_of)")"; fake_green
t_run --base main; check "control: a marker made for the declared check passes" 0 "$rc"
AGENT_KIT_LEDGER_NOW=$(( $(date +%s) + PASS_MAX_AGE_SECS + 1 )) t_run --base main
check "an expired marker is no pass" "$EXIT_USAGE" "$rc"
AGENT_KIT_LEDGER_NOW=$(( $(date +%s) + PASS_MAX_AGE_SECS + 1 )) t_run --base main --no-tests "copy change only"
check "--no-tests: an expired marker is no pass" "$EXIT_USAGE" "$rc"
AGENT_KIT_LEDGER_NOW=$(( $(date +%s) - PASS_MAX_AGE_SECS )) t_run --base main
check "a marker dated in the future is no pass" "$EXIT_USAGE" "$rc"
set_adapter "$PASS_CHECK; true"
t_run --base main; check "a pass of another declared check is no pass" "$EXIT_USAGE" "$rc"
printf '%s\n' "$saved_adapter" >"$adapter"

mk e1                                   # branch with no commits ahead of main
reset; t_run --red --base main; check "red: no commits in the range" "$EXIT_USAGE" "$rc"
[ -n "$out" ] || { echo "  no commits: no reason printed"; fails=$((fails+1)); }
check "no commits: check not run" 0 "$(ran)"
t_run --base main; check "no commits in the range" "$EXIT_USAGE" "$rc"
mk e2; tc tests/a.test.sh; git -C "$R" checkout -q -b onlymerge main
t_run --base main; check "head equals base" "$EXIT_USAGE" "$rc"

set_adapter "$FAIL_CHECK" '[]'
mk e3; tc tests/a.test.sh
reset; t_run --red --base main; check "red: empty test_paths" "$EXIT_USAGE" "$rc"
contains "empty test_paths: names the key" "test_paths" "$out"; check "empty test_paths: check not run" 0 "$(ran)"
jq -nc --arg c "$FAIL_CHECK" '{check: $c}' >"$adapter"
t_run --red --base main; check "red: no test_paths key" "$EXIT_USAGE" "$rc"
contains "no test_paths key: names the key" "test_paths" "$out"
fake_red "$(head_of)"; fake_green
t_run --base main; check "after build: no test_paths key" "$EXIT_USAGE" "$rc"
contains "after build, no test_paths: names the key" "test_paths" "$out"
unset AGENT_KIT_PROJECT
t_run --red --base main; check "red: no adapter" "$EXIT_USAGE" "$rc"

set_adapter ""
mk e4; tc tests/a.test.sh
t_run --red --base main; check "red: no check key" "$EXIT_USAGE" "$rc"
contains "no check key: names the key" "check" "$out"
set_adapter "$FAIL_CHECK"

# after build: a dirty tree
mk d2; tc tests/a.test.sh; fake_red "$(head_of)"; bc src/app.js; fake_green
echo changed >>"$R/docs/readme.md"
t_run --base main; check "after build: dirty tree" "$EXIT_USAGE" "$rc"
is "after build dirty: result" refused "$(last_result)"
git -C "$R" checkout -q -- docs/readme.md
echo scratch >"$R/untracked.txt"; t_run --base main; check "after build: untracked file" "$EXIT_USAGE" "$rc"; rm "$R/untracked.txt"
t_run --base main; check "after build: clean again" 0 "$rc"

# --- --no-tests REASON ----------------------------------------------------------------------------------------------------------------------
set_adapter "$FAIL_CHECK"
mk nt1; bc docs/readme.md
# A Tests: none slice has no test author, so there is no red run at all: --red --no-tests is refused (exit 2)
reset; before="$(nrows)"; t_run --red --base main --no-tests "copy change only"
check "--red --no-tests: refused" "$EXIT_USAGE" "$rc"
contains "--red --no-tests: says --no-tests" "--no-tests" "$out"
contains "--red --no-tests: says it applies after the build" "after the build" "$out"
check "--red --no-tests: check not run" 0 "$(ran)"
[ ! -d "$common/agent-kit/red" ] || [ -z "$(ls -A "$common/agent-kit/red")" ] || { echo "  --red --no-tests wrote a red record"; fails=$((fails+1)); }
t_run --no-tests "copy change only" --red --base main; check "--no-tests before --red: refused too" "$EXIT_USAGE" "$rc"
# after the build: only builder commits, no Stage: test commit, the check-commit record for HEAD
reset; before="$(nrows)"; fake_green; t_run --base main --no-tests "copy change only"
check "--base --no-tests: builder commits only, no test commit" 0 "$rc"
contains "--base --no-tests: the reason is printed" "copy change only" "$out"
check "--base --no-tests: no check run" 0 "$(ran)"
check "--base --no-tests: one more log row" $((before+1)) "$(nrows)"
is "--base --no-tests: result" no-tests "$(last_result)"
# the check-commit record for HEAD is still needed
mk nt1b; bc docs/readme.md; reset
t_run --base main --no-tests "copy change only"; check "--base --no-tests: no check-commit record" "$EXIT_USAGE" "$rc"
contains "--base --no-tests: no record says check-commit" "check-commit" "$out"
fake_green; bc docs/readme.md; t_run --base main --no-tests "copy change only"; check "--base --no-tests: record of an older commit" "$EXIT_USAGE" "$rc"
# a dirty tree is still refused
mk nt1c; bc docs/readme.md; fake_green; echo changed >>"$R/docs/readme.md"
t_run --base main --no-tests "copy change only"; check "--base --no-tests: dirty tree" "$EXIT_USAGE" "$rc"
# option order does not matter
mk nt1d; bc docs/readme.md; fake_green
t_run --no-tests "copy change only" --base main; check "--no-tests before --base" 0 "$rc"
# rule b still applies
mk nt2; bc src/app.js; w tests/a.test.sh $'x\n'; cm "build edits a test"; fake_green
t_run --base main --no-tests "docs"; check "--no-tests: a commit without the trailer touching a test file" 1 "$rc"
# rule c still applies
mk nt3; bc src/app.js; w tests/a.test.sh $'x\n'; w src/b.js $'y\n'; cm "$(printf 'tests and code\n\nStage: test')"; fake_green
t_run --base main --no-tests "docs"; check "--no-tests: a Stage: test commit touching code" 1 "$rc"
# a test commit first is fine under --no-tests too
mk nt4; tc tests/a.test.sh; bc src/app.js; fake_green
t_run --base main --no-tests "docs"; check "--no-tests with a test commit first" 0 "$rc"
# --base --no-tests does not write a red record
mk nt5; bc docs/readme.md; fake_green; reset; t_run --base main --no-tests "x"
[ ! -d "$common/agent-kit/red" ] || [ -z "$(ls -A "$common/agent-kit/red")" ] || { echo "  --no-tests wrote a red record"; fails=$((fails+1)); }

# --- a slice cut from a planning branch: the spec commits are REF's own history ---------------------------------------------------------------
mk pl
git -C "$R" checkout -q -b planning main
w docs/spec.md $'spec\n'; cm "spec: the feature"; w docs/adr/0001.md $'adr\n'; cm "adr 1"
git -C "$R" checkout -q -b slice2 planning; common="$R/.git"
tc tests/a.test.sh; T="$(head_of)"
reset; t_run --red --base planning; check "planning base: red" 0 "$rc"
[ -s "$(red_rec "$T")" ] || { echo "  planning base: no red record"; fails=$((fails+1)); }
bc src/app.js; fake_green
t_run --base planning; check "planning base: spec commits are not counted" 0 "$rc"
t_run --base main; check "main as base counts the spec commits, the first has no Stage: test" 1 "$rc"

# --- the log: own file, next to checks.jsonl, one JSON object per run ------------------------------------------------------------------------------
n="$(nrows)"
[ "$n" -ge "$MIN_LOG_ROWS" ] || { echo "  log: only $n rows after many runs"; fails=$((fails+1)); }
[ "$(wc -l <"$tlog" | tr -d ' ')" = "$(jq -c . "$tlog" | wc -l | tr -d ' ')" ] || { echo "  log: a row is not one JSON line"; fails=$((fails+1)); }
bad="$(jq -r '.result' "$tlog" | sort -u | grep -vxE 'red|red-skipped|false-pass|order-ok|order-broken|no-tests|refused')"
[ -z "$bad" ] || { echo "  log: unknown result values: $bad"; fails=$((fails+1)); }
for r in red red-skipped false-pass order-ok order-broken no-tests refused; do
  jq -es --arg r "$r" 'any(.[]; .result == $r)' "$tlog" >/dev/null 2>&1 || { echo "  log: no row with result $r"; fails=$((fails+1)); }
done
# every row has the four load keys: numbers where `check` ran (red, false-pass), null everywhere else (#286)
bad_rows="$(jq -c "select((if .result == \"red\" or .result == \"false-pass\" then ($LOAD_KEYS_NUMBERS) else ($LOAD_KEYS_NULL) end) | not)" "$tlog" 2>&1)"
[ -z "$bad_rows" ] || { echo "  log: rows with wrong load keys: $(head -n "$BAD_ROWS_SHOWN" <<<"$bad_rows")"; fails=$((fails+1)); }
[ ! -e "$tmp/state/checks.jsonl" ] || { echo "  log: test-first wrote to checks.jsonl"; fails=$((fails+1)); }
# default folder under HOME when AGENT_KIT_CHECK_LOG is unset
unset AGENT_KIT_CHECK_LOG; rm -rf "$HOME/.local"
mk lg; tc tests/a.test.sh; set_adapter "$FAIL_CHECK"
t_run --red --base main; check "default log: red" 0 "$rc"
[ -f "$HOME/.local/state/agent-kit/test-first.jsonl" ] || { echo "  default log: no ~/.local/state/agent-kit/test-first.jsonl"; fails=$((fails+1)); }
[ ! -e "$HOME/.local/state/agent-kit/checks.jsonl" ] || { echo "  default log: wrote checks.jsonl"; fails=$((fails+1)); }
jq -e '.result == "red"' "$HOME/.local/state/agent-kit/test-first.jsonl" >/dev/null 2>&1 || { echo "  default log: row is not result red"; fails=$((fails+1)); }
# an unwritable log changes no exit code
export AGENT_KIT_CHECK_LOG="$tmp/notadir/sub/checks.jsonl"; touch "$tmp/notadir"
mk lg2; tc tests/a.test.sh; t_run --red --base main; check "unwritable log: exit code unchanged" 0 "$rc"
export AGENT_KIT_CHECK_LOG="$tmp/state/checks.jsonl"

# --- the glob rules: the template's copy and kit/bin/lib.sh agree ----------------------------------------------------------------------------------
tpl="$src/kit/templates/project/check-tests.sh"
tpl_fn="$(awk '/^glob_to_regex\(\) \{/ {p=1} p {print} p && /^\}/ {exit}' "$tpl")"
[ -n "$tpl_fn" ] || { echo "  globs: no glob_to_regex in check-tests.sh"; fails=$((fails+1)); }
globs=('tests/**' '**/*.test.ts' 'src/*.spec.js' '*.md' 'a?c.txt' 'docs/**/*.md' '.claude/skills/verify-*/features/**' 'dir/**' '**' 'x.y+z' '(a)[b]' 'src/**/gen/*.js' 'a**b' 'tests/' 'lib/*')
paths=('tests/a.sh' 'tests/deep/er/z.sh' 'other/tests/q.sh' 'tests' 'x.test.ts' 'lib/x.test.ts' 'lib/deep/y.test.ts' 'x.test.tsx' 'src/a.spec.js' 'src/a/b.spec.js' 'a.spec.js'
  'readme.md' 'docs/readme.md' 'docs/a/b/c.md' 'abc.txt' 'a/c.txt' 'abbc.txt' '.claude/skills/verify-app/features/a.md' '.claude/skills/verify-app/other.md'
  'dir' 'dir/a' 'dir/a/b' 'xdir/a' 'xyz' 'x.y+z' 'x.yyz' '(a)[b]' 'src/gen/a.js' 'src/q/r/gen/a.js' 'src/gen/a/b.js' 'axxb' 'ab' 'tests/' 'lib/a' 'lib/a/b')
match_table() {   # match_table FUNCTION-SOURCE-FILE-OR-"lib": one "glob<TAB>path<TAB>0|1" line per pair
  (
    if [ "$1" = lib ]; then source "$src/kit/bin/lib.sh"; else eval "$tpl_fn"; fi
    type glob_to_regex >/dev/null 2>&1 || { echo "NO-FUNCTION"; exit 0; }
    for g in "${globs[@]}"; do
      re="$(glob_to_regex "$g")"
      for p in "${paths[@]}"; do
        if [[ "$p" =~ $re ]]; then echo "$g	$p	1"; else echo "$g	$p	0"; fi
      done
    done
  )
}
lib_table="$(match_table lib)"; tpl_table="$(match_table tpl)"
[ "$lib_table" != "NO-FUNCTION" ] || { echo "  globs: kit/bin/lib.sh has no glob_to_regex"; fails=$((fails+1)); }
[ "$lib_table" = "$tpl_table" ] || { echo "  globs: lib.sh and check-tests.sh disagree:"; diff <(echo "$tpl_table") <(echo "$lib_table") | head -"$DIFF_LINES_SHOWN"; fails=$((fails+1)); }
hit() { printf '%s\n' "$lib_table" | grep -qxF "$(printf '%s\t%s\t%s' "$1" "$2" "$3")" || { echo "  globs: lib.sh: '$1' vs '$2' should be $3"; fails=$((fails+1)); }; }
hit 'tests/**' 'tests/deep/er/z.sh' 1;        hit 'tests/**' 'other/tests/q.sh' 0;     hit 'tests/**' 'tests/a.sh' 1
hit '**/*.test.ts' 'x.test.ts' 1;             hit '**/*.test.ts' 'lib/deep/y.test.ts' 1; hit '**/*.test.ts' 'x.test.tsx' 0
hit 'src/*.spec.js' 'src/a.spec.js' 1;        hit 'src/*.spec.js' 'src/a/b.spec.js' 0
hit '*.md' 'readme.md' 1;                     hit '*.md' 'docs/readme.md' 0
hit 'a?c.txt' 'abc.txt' 1;                    hit 'a?c.txt' 'a/c.txt' 0;              hit 'a?c.txt' 'abbc.txt' 0
hit 'x.y+z' 'x.y+z' 1;                        hit 'x.y+z' 'x.yyz' 0;                  hit '(a)[b]' '(a)[b]' 1
hit 'lib/*' 'lib/a' 1;                        hit 'lib/*' 'lib/a/b' 0

# --- --msg FILE: the test author's check on its commit message before the commit exists ------------------------------------
# Dmytro's test author put `Stage: test` in its own paragraph before Co-Authored-By; git read only the last paragraph as
# trailers, `--red` refused the commit, and the loop session then waited for an owner yes on `git commit --amend`.
msgdir="$tmp/msgs"; mkdir -p "$msgdir"
printf 'Add the fee tests\n\nStage: test\n\nCo-Authored-By: A <a@example.com>\n' >"$msgdir/apart"
printf 'Add the fee tests\n\nWhy they fail.\n\nStage: test\nCo-Authored-By: A <a@example.com>\n' >"$msgdir/good"
printf 'Add the fee tests\n\nStage: test\n' >"$msgdir/alone"
printf 'Add the fee tests\n\nCo-Authored-By: A <a@example.com>\n' >"$msgdir/none"
printf 'Add the fee tests\n\nStage: test\nCo-Authored-By: A <a@example.com>\n# Please enter the commit message\n' >"$msgdir/comment"
out="$(cd "$tmp" && "$tf" --msg "$msgdir/apart" 2>&1)"; rc=$?
check "--msg: Stage: test in its own paragraph is refused" 1 "$rc"
contains "--msg: the refusal says the line is outside the trailer block" "last paragraph" "$out"
contains "--msg: the refusal names Co-Authored-By" "Co-Authored-By" "$out"
out="$(cd "$tmp" && "$tf" --msg "$msgdir/good" 2>&1)"; rc=$?; check "--msg: Stage: test next to Co-Authored-By passes" 0 "$rc"
out="$(cd "$tmp" && "$tf" --msg "$msgdir/alone" 2>&1)"; rc=$?; check "--msg: Stage: test as the only trailer passes" 0 "$rc"
out="$(cd "$tmp" && "$tf" --msg "$msgdir/comment" 2>&1)"; rc=$?; check "--msg: a comment line after the trailers is ignored" 0 "$rc"
out="$(cd "$tmp" && "$tf" --msg "$msgdir/none" 2>&1)"; rc=$?; check "--msg: no Stage line is refused" 1 "$rc"
contains "--msg: no Stage line: says so" "Stage: test" "$out"
out="$(cd "$tmp" && "$tf" --msg "$msgdir/missing" 2>&1)"; rc=$?; check "--msg: a missing file" "$EXIT_USAGE" "$rc"
grep -qF 'test-first --msg' "$src/kit/agents/test-author.md" || { echo "  test-author.md does not run test-first --msg before its commit"; fails=$((fails+1)); }

# --- --red: the optional `static_checks` key runs before `check` ---------------------------------------------------------------
set_static() {   # set_static STATIC CHECK
  jq -nc --arg s "$1" --arg c "$2" --argjson t "$TEST_PATHS" '{test_paths: $t, check: $c, static_checks: $s}' >"$adapter"
  export AGENT_KIT_PROJECT="$adapter"
}
set_static "echo STATIC-OUTPUT-LINE; echo static >>$tmp/static_runs; exit 1" "$FAIL_CHECK"
rm -f "$tmp/static_runs"
mk sf; tc tests/a.test.sh; T="$(head_of)"
reset; t_run --red --base main
check "static_checks failing: exit 1" 1 "$rc"
contains "static_checks failing: names the key" "static_checks" "$out"
contains "static_checks failing: output shown" "STATIC-OUTPUT-LINE" "$out"
check "static_checks failing: check not run" 0 "$(ran)"
[ ! -e "$(red_rec "$T")" ] || { echo "  static_checks failing: a red record was written"; fails=$((fails+1)); }
is "static_checks failing: result" static-failed "$(last_result)"
tail -n 1 "$tlog" | jq -e "$LOAD_KEYS_NULL" >/dev/null 2>&1 || { echo "  static-failed row: the load keys are not null: $(tail -n 1 "$tlog")"; fails=$((fails+1)); }
set_static "echo static >>$tmp/static_runs; exit 0" "$FAIL_CHECK"
reset; t_run --red --base main
check "static_checks passing, check failing: red" 0 "$rc"
[ -s "$(red_rec "$T")" ] || { echo "  static_checks passing: no red record"; fails=$((fails+1)); }
check "static_checks passing: check ran" 1 "$(ran)"
is "static_checks passing: result" red "$(last_result)"
set_adapter "$FAIL_CHECK"
mk nostatic; tc tests/a.test.sh; T="$(head_of)"
reset; t_run --red --base main
check "no static_checks key: as before" 0 "$rc"
is "no static_checks key: result" red "$(last_result)"

# --- --red rows hold the run time and the machine load (#286) ------------------------------------------------------------------
now="$(date +%s)"
load_check="echo '$STUB_LOAD_END 1.00 1.00' >$stub/load; echo $((now + RAN_SECONDS)) >$stub/epoch"
load_want=".ran_s == $RAN_SECONDS and .load_start == $STUB_LOAD_START and .load_end == $STUB_LOAD_END and .cpus == $STUB_CPUS"
for pair in red:1 false-pass:0; do
  res="${pair%%:*}"; want_rc=0; [ "$res" = red ] || want_rc=1
  set_adapter "$load_check; exit ${pair#*:}"
  mk "load-$res"; tc tests/a.test.sh
  stub_load_line "$STUB_LOAD_START" >"$stub/load"; echo "$now" >"$stub/epoch"
  reset; t_run --red --base main
  check "load: $res exit" "$want_rc" "$rc"
  is "load: $res result" "$res" "$(last_result)"
  tail -n 1 "$tlog" | jq -e "$load_want" >/dev/null 2>&1 || { echo "  load: $res row lacks the run time and load: $(tail -n 1 "$tlog")"; fails=$((fails+1)); }
  tail -n 1 "$tlog" | jq -e '.waited_s == 0' >/dev/null 2>&1 || { echo "  load: $res row: waited_s is not 0: $(tail -n 1 "$tlog")"; fails=$((fails+1)); }
done
rm -f "$stub/epoch"
# unreadable numbers: null, same exit code and output
set_adapter "$FAIL_CHECK"
mk load-null; tc tests/a.test.sh
echo garbage >"$stub/load"; echo garbage >"$stub/cpus"
reset; t_run --red --base main
check "load: garbage numbers, exit" 0 "$rc"
contains "load: garbage numbers, still red" "is red" "$out"
tail -n 1 "$tlog" | jq -e '.load_start == null and .load_end == null and .cpus == null and has("cpus") and (.ran_s | type) == "number"' >/dev/null 2>&1 \
  || { echo "  load: garbage numbers are not null: $(tail -n 1 "$tlog")"; fails=$((fails+1)); }

exit "$fails"
