#!/usr/bin/env bash
# kit/bin/gates/mutation-gate: runs the project's mutation tool, reads its report (Stryker, gremlins or mutmut), keeps the
# survivors on lines the change added or changed, drops approved exclusions, and exits 0 / 1 (survivor) / 2 (error).
# Fixture repo, adapters and reports are made up; fake mutation.tool and mutation.test commands write the fixture
# reports from tests/fixtures/mutation/. No mutation tool runs.
source "$(dirname "$0")/../lib/lib.sh"
# shellcheck source=../lib/load-stub.sh
source "$(dirname "$0")/../lib/load-stub.sh"
readonly EXIT_ERROR=2
readonly SHOW_BYTES=600
readonly CALC_BOUNDARY_LINE=10
readonly CALC_NO_COVERAGE_LINE=11
readonly CALC_TIMEOUT_LINE=12
readonly CALC_CHANGED_LINE=7
readonly CALC_EMPTY_STRING_LINE=16
readonly CALC_UNCHANGED_LINE=2
readonly CALC_MAIN_ONLY_LINE=8
readonly UTIL_BOUNDARY_LINE=11
readonly UTIL_THRESHOLD=3
readonly MUTMUT_NO_TESTS_CODE=33
readonly MUTMUT_SKIPPED_CODE=34
readonly MUTMUT_TIMEOUT_CODE=36
readonly STRYKER_EMPTY_REPORT='{"schemaVersion":"1.0","thresholds":{"high":80,"low":60},"files":{}}'
readonly TOOL_EXIT_NONZERO=3
readonly COLUMN_END=2
readonly STRYKER_CALC_HEAD='{"schemaVersion":"1.0","thresholds":{"high":80,"low":60},"files":{"src/calc.ts":{"language":"typescript","source":"x","mutants":['
readonly STRYKER_CALC_TAIL=']}}}'
readonly MUTANT_ID_SECOND=2
readonly WANT_TWIN_SURVIVORS=2
readonly WANT_TRIPLET_SURVIVORS=3
readonly WANT_SURVIVORS_SIX=6
readonly WANT_SURVIVORS_FOUR=4
readonly WANT_SURVIVORS_FIVE=5
readonly WANT_BASELINE_TEST_RUNS=2
readonly FAKE_RUN_SECONDS=7
readonly JQ_GREMLINS_TWIN='{go_module:"example.com/m", files:[{file_name:"src/calc.ts", mutations:[
  {line:10, column:5, type:"CONDITIONALS_BOUNDARY", status:"LIVED"},
  {line:10, column:9, type:"CONDITIONALS_BOUNDARY", status:"TIMED OUT"}]}]}'
readonly JQ_MUTMUT_TWO='{"src/calc.ts":{exit_code_by_key:{"src.calc.x_fee__mutmut_1":0,"src.calc.x_fee__mutmut_2":0},
  source_span_by_key:{"src.calc.x_fee__mutmut_1":[10,6,10,16],"src.calc.x_fee__mutmut_2":[10,6,10,16]}}}
  | {files: .}'
readonly JQ_SPACE_PATH_REPORT='def m(l; s): {mutatorName:"EqualityOperator", replacement:"x", location:{start:{line:l,column:1},end:{line:l,column:2}}, status:s};
  {schemaVersion:"1.0", thresholds:{high:80,low:60}, files:{
    "src/my dir/f.ts": {language:"typescript", source:"x", mutants:[m(2; "Survived"), m(1; "Survived"), m(4; "Killed")]},
    "src/my dir/g.ts": {language:"typescript", source:"x", mutants:[m(1; "Survived")]}}}'
readonly SPACE_DIR_SURVIVOR_LINE=2
readonly JQ_NOWHERE_REPORT='{schemaVersion:"1.0", thresholds:{high:80,low:60}, files:{"apps/web/zzz.ts":{language:"typescript", source:"x",
  mutants:[{id:"1", mutatorName:"LogicalOperator", replacement:"a || b", location:{start:{line:2,column:1},end:{line:2,column:5}}, status:"Survived"}]}}}'
readonly JQ_ELSEWHERE='.files["elsewhere/x.ts"] = {language:"typescript", source:"x", mutants:[
      {id:"90", mutatorName:"A", replacement:"1", location:{start:{line:1,column:1},end:{line:1,column:2}}, status:"Killed"},
      {id:"91", mutatorName:"B", replacement:"1", location:{start:{line:1,column:1},end:{line:1,column:2}}, status:"CompileError"},
      {id:"92", mutatorName:"C", replacement:"1", location:{start:{line:1,column:1},end:{line:1,column:2}}, status:"RuntimeError"},
      {id:"93", mutatorName:"D", replacement:"1", location:{start:{line:1,column:1},end:{line:1,column:2}}, status:"Ignored"}]}'
readonly UNRUN_MUTANT_FORMAT='{id:"%s", mutatorName:"EqualityOperator", replacement:"x", location:{start:{line:%s,column:1},end:{line:%s,column:2}}, status:"Pending"}'
readonly PENDING_ID_FIRST=31
readonly PENDING_ID_SECOND=32
readonly PENDING_ID_SINGLE=33
readonly PENDING_ID_ONLY=34
readonly WANT_PENDING_COUNT=2
readonly GREMLINS_COLUMN=5
readonly MUTMUT_EXIT_CODE_TWO=2
readonly MUTMUT_EXIT_CODE_SIGNAL=-11
readonly MUTMUT_SPAN='[10, 6, 10, 16]'
readonly SUMMARY_S6_K3_E0_N0="mutation-gate: 6 survivors, 3 killed, 0 excluded, 0 no-verdict"
readonly SUMMARY_S4_K3_E0_N1="mutation-gate: 4 survivors, 3 killed, 0 excluded, 1 no-verdict"
readonly SUMMARY_S0_K0_E0_N1="mutation-gate: 0 survivors, 0 killed, 0 excluded, 1 no-verdict"
readonly SUMMARY_S1_K0_E0_N0="mutation-gate: 1 survivors, 0 killed, 0 excluded, 0 no-verdict"
readonly SUMMARY_S5_K3_E0_N0="mutation-gate: 5 survivors, 3 killed, 0 excluded, 0 no-verdict"
readonly SUMMARY_S4_K3_E1_N0="mutation-gate: 4 survivors, 3 killed, 1 excluded, 0 no-verdict"
readonly SUMMARY_S0_K0_E0_N0="mutation-gate: 0 survivors, 0 killed, 0 excluded, 0 no-verdict"
readonly SUMMARY_S0_K3_E0_N0="mutation-gate: 0 survivors, 3 killed, 0 excluded, 0 no-verdict"
readonly SUMMARY_S5_K3_E1_N0="mutation-gate: 5 survivors, 3 killed, 1 excluded, 0 no-verdict"
readonly SUMMARY_S0_K3_E4_N1="mutation-gate: 0 survivors, 3 killed, 4 excluded, 1 no-verdict"
readonly SUMMARY_S2_K0_E0_N0="mutation-gate: 2 survivors, 0 killed, 0 excluded, 0 no-verdict"
readonly SUMMARY_S0_K0_E2_N0="mutation-gate: 0 survivors, 0 killed, 2 excluded, 0 no-verdict"
readonly SUMMARY_S3_K0_E0_N0="mutation-gate: 3 survivors, 0 killed, 0 excluded, 0 no-verdict"
readonly SUMMARY_S2_K0_E1_N0="mutation-gate: 2 survivors, 0 killed, 1 excluded, 0 no-verdict"
readonly SUMMARY_S0_K1_E1_N0="mutation-gate: 0 survivors, 1 killed, 1 excluded, 0 no-verdict"
readonly SUMMARY_S0_K0_E1_N1="mutation-gate: 0 survivors, 0 killed, 1 excluded, 1 no-verdict"
readonly SUMMARY_S0_K0_E1_N0="mutation-gate: 0 survivors, 0 killed, 1 excluded, 0 no-verdict"
readonly SUMMARY_S1_K0_E1_N0="mutation-gate: 1 survivors, 0 killed, 1 excluded, 0 no-verdict"
readonly SUMMARY_S1_K1_E0_N0="mutation-gate: 1 survivors, 1 killed, 0 excluded, 0 no-verdict"
readonly SUMMARY_S2_K1_E0_N0="mutation-gate: 2 survivors, 1 killed, 0 excluded, 0 no-verdict"
readonly SLOW_TOOL_SECONDS=2
readonly LONG_RUN_SECONDS=5000
readonly LONG_RUN_TIMEOUT=7500
readonly SHORT_RUN_SECONDS=100
readonly SHORT_RUN_TIMEOUT=150
readonly LONG_RUN_MUTANTS=23
readonly RECORD_FIELDS=7
readonly OLD_ROW_SECONDS=100
readonly BACKGROUND_CAP_SECONDS=7200
readonly PROGRESS_TOOL_SECONDS=4
readonly PROGRESS_MIN_LINES=2
readonly PROGRESS_SETTLE_SECONDS=2
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
unset AGENT_KIT_PROJECT
mg="$src/kit/bin/gates/mutation-gate"
fx="$src/tests/fixtures/mutation"
adapter="$tmp/agent-kit.json"
export TOOLDIR="$tmp/tool"; mkdir -p "$TOOLDIR"

# --- fixture repo ----------------------------------------------------------------------------------------------------
# base: calc.ts has 8 lines. feature c1 changes line 7 and adds lines 9-17; c2 adds util.ts (12 lines). After the
# branch point main changes line 8 (the three-dot diff must not count it as part of the change).
repo="$tmp/repo"
git init -q -b main "$repo"
git -C "$repo" config user.email t@example.com; git -C "$repo" config user.name t; git -C "$repo" config commit.gpgsign false
git -C "$repo" remote add origin "$tmp/origin.git"   # a remote named origin, so the default base stays origin/<branch> (the refs below fake its fetches)
mkdir -p "$repo/src"
cat >"$repo/src/calc.ts" <<'T'
export function clamp(x, lo, hi) {
  if (x < lo) return lo;
  if (x > hi) return hi;
  return x;
}

export const OPEN = true;
export const NAME = "calc";
T
git -C "$repo" add src; git -C "$repo" commit -q -m base
git -C "$repo" checkout -q -b feature
cat >"$repo/src/calc.ts" <<'T'
export function clamp(x, lo, hi) {
  if (x < lo) return lo;
  if (x > hi) return hi;
  return x;
}

export const OPEN = false;
export const NAME = "calc";
export function fee(n) {
  if (n >= LIMIT) return n * 2;
  if (n <= 0) return 0;
  return n + 1;
}

export function label(s) {
  return s + "!";
}
T
git -C "$repo" add src; git -C "$repo" commit -q -m "calc change"
git -C "$repo" branch mid
cat >"$repo/src/util.ts" <<'T'
export function check(x) {
  // 1
  // 2
  // 3
  // 4
  // 5
  // 6
  // 7
  // 8
  // 9
  if (x > 3) return true;
  return false;
}
T
git -C "$repo" add src; git -C "$repo" commit -q -m "util"
git -C "$repo" checkout -q main
sed 's/"calc"/"calc2"/' "$repo/src/calc.ts" >"$tmp/calc-main.ts"; cp "$tmp/calc-main.ts" "$repo/src/calc.ts"
git -C "$repo" add src; git -C "$repo" commit -q -m "main moves"
git -C "$repo" checkout -q feature
git -C "$repo" update-ref refs/remotes/origin/main main
git -C "$repo" update-ref refs/remotes/origin/develop "$(git -C "$repo" rev-parse main~1)"   # the branch point
sha="$(git -C "$repo" rev-parse HEAD)"
common="$(git -C "$repo" rev-parse --path-format=absolute --git-common-dir)"
outdir="$common/agent-kit/mutation/$sha"

# --- fake commands ------------------------------------------------------------------------------------------------------
# faketool.sh FIXTURE [RC]: records MUTATION_BASE, MUTATION_REPORT and the file MUTATION_RANGES names, writes the fixture to $MUTATION_REPORT
#   ("-" writes nothing, "garbage" writes a file no reader can parse), exits RC.
cat >"$tmp/faketool.sh" <<'S'
#!/bin/sh
echo "${MUTATION_BASE-unset}" >"$TOOLDIR/base"
echo "${MUTATION_REPORT-unset}" >"$TOOLDIR/report"
cat "${MUTATION_RANGES-/dev/null}" >"$TOOLDIR/ranges" 2>/dev/null
echo x >>"$TOOLDIR/tool-count"
# a file named wipe-table in $TOOLDIR empties the gate's changed-line table, to drive the net no real input reaches
[ ! -e "$TOOLDIR/wipe-table" ] || : >"$(dirname "$MUTATION_REPORT")/changed.tsv"
case "$1" in
  -) ;;
  garbage) printf 'this is { not json' >"$MUTATION_REPORT" ;;
  *) cp "$1" "$MUTATION_REPORT" ;;
esac
exit "${2:-0}"
S
# faketest.sh SEQFILE COUNTFILE: the Nth call exits with the Nth number in SEQFILE (default 0).
cat >"$tmp/faketest.sh" <<'S'
#!/bin/sh
touch "$2"
n=$(wc -l <"$2" | tr -d ' '); n=$((n+1)); echo x >>"$2"
rc=$(cut -d' ' -f"$n" "$1")
exit "${rc:-0}"
S

reset() { rm -f "$TOOLDIR"/*; echo "0 0" >"$tmp/seq"; }
# cfg READER FIXTURE [TOOLRC] [EXTRA]: write the adapter; EXTRA is a jq object merged in (default {"base":"main"}).
cfg() {
  local extra="${4:-}"; [ -n "$extra" ] || extra='{"base":"main"}'
  jq -n --arg r "$1" --arg t "sh $tmp/faketool.sh $2 ${3:-0}" --arg x "sh $tmp/faketest.sh $tmp/seq $TOOLDIR/test-count" \
    "{mutation:{tool:\$t, reader:\$r, test:\$x}} + $extra" >"$adapter"
  export AGENT_KIT_PROJECT="$adapter"
}
run() { out="$( cd "$repo" && "$mg" "$@" 2>&1 )"; rc=$?; }
line_in()  { grep -qxF -- "$2" <<<"$3" || { echo "  $1: no line '$2' in: $(head -c "$SHOW_BYTES" <<<"$3")"; fails=$((fails+1)); }; }
match_in() { grep -qE -- "$2" <<<"$3" || { echo "  $1: no line matching '$2' in: $(head -c "$SHOW_BYTES" <<<"$3")"; fails=$((fails+1)); }; }
count_is() { local n; n="$(grep -cE -- "$2" <<<"$3")"; [ "$n" = "$4" ] || { echo "  $1: $n lines match '$2', want $4 in: $(head -c "$SHOW_BYTES" <<<"$3")"; fails=$((fails+1)); }; }
file_is()  { [ "$(cat "$2" 2>/dev/null)" = "$3" ] || { echo "  $1: $2 holds '$(cat "$2" 2>/dev/null)', want '$3'"; fails=$((fails+1)); }; }
calls()    { wc -l <"$1" 2>/dev/null | tr -d ' '; }

# --- Stryker: every status, the changed-line filter, the output contract -------------------------------------------------
reset; cfg stryker "$fx/stryker.json"
run; check "stryker: survivors" 1 "$rc"
line_in "stryker: summary" "$SUMMARY_S6_K3_E0_N0" "$out"
count_is "stryker: six survivor lines" '^survivor ' "$out" "$WANT_SURVIVORS_SIX"
match_in "stryker: Survived on a changed line" '^survivor src/calc\.ts:'"$CALC_BOUNDARY_LINE"' EqualityOperator [^ ]+ n > LIMIT$' "$out"
match_in "stryker: NoCoverage is a survivor" '^survivor src/calc\.ts:'"$CALC_NO_COVERAGE_LINE"' EqualityOperator [^ ]+ n < 0$' "$out"
match_in "stryker: Timeout is a survivor" '^survivor src/calc\.ts:'"$CALC_TIMEOUT_LINE"' ArithmeticOperator [^ ]+ n - 1$' "$out"
match_in "stryker: a changed (not added) line counts" '^survivor src/calc\.ts:'"$CALC_CHANGED_LINE"' BooleanLiteral [^ ]+ true$' "$out"
match_in "stryker: empty-string replacement kept" '^survivor src/calc\.ts:'"$CALC_EMPTY_STRING_LINE"' StringLiteral [^ ]+ ""$' "$out"
match_in "stryker: second file" '^survivor src/util\.ts:'"$UTIL_BOUNDARY_LINE"' EqualityOperator [^ ]+ x >= '"$UTIL_THRESHOLD"'$' "$out"
lacks "stryker: Killed dropped" "ConditionalExpression" "$out"
lacks "stryker: Killed (util) dropped" "BlockStatement" "$out"
lacks "stryker: CompileError dropped" 'n + "1"' "$out"
lacks "stryker: RuntimeError dropped" "UnaryOperator" "$out"
lacks "stryker: Ignored dropped" "n * 1" "$out"
lacks "stryker: survivor on unchanged line 2 dropped" "LogicalOperator" "$out"
lacks "stryker: survivor on a line only main changed dropped (three-dot diff)" "src/calc.ts:$CALC_MAIN_ONLY_LINE" "$out"
report="$outdir/report.txt"
[ -f "$report" ] || { echo "  stryker: no report.txt at $report"; fails=$((fails+1)); }
rep="$(cat "$report" 2>/dev/null)"
match_in "stryker: report.txt has the kept rows" 'src/calc\.ts[[:space:]:]'"$CALC_BOUNDARY_LINE"'[[:space:]]+EqualityOperator' "$rep"
match_in "stryker: report.txt has the second file" 'src/util\.ts[[:space:]:]'"$UTIL_BOUNDARY_LINE"'[[:space:]]+EqualityOperator' "$rep"
lacks "stryker: report.txt has no unchanged-line row" "LogicalOperator" "$rep"
file_is "stryker: MUTATION_REPORT is <out>/raw" "$TOOLDIR/report" "$outdir/raw"
file_is "stryker: MUTATION_BASE is the base ref" "$TOOLDIR/base" "main"
[ -f "$outdir/raw" ] || { echo "  stryker: the tool's report is not at $outdir/raw"; fails=$((fails+1)); }
st="$(git -C "$repo" status --porcelain)"
[ -z "$st" ] || { echo "  worktree is not clean after a run: $st"; fails=$((fails+1)); }

# --- the changed line ranges handed to mutation.tool, and the note when the tool mutated outside them -------------------
reset; cfg stryker "$fx/stryker.json"
run
file_is "ranges: one path:start-end line per hunk, without the line only main changed" "$TOOLDIR/ranges" \
  "$(printf 'src/calc.ts:7-7\nsrc/calc.ts:9-17\nsrc/util.ts:1-13')"
match_in "ranges: a stryker run that mutated unchanged lines is named" \
  '^mutation-gate: [0-9]+ of [0-9]+ mutants ran outside the changed lines; pass \$MUTATION_RANGES to mutation.tool' "$out"
jq --argjson l "$CALC_BOUNDARY_LINE" '.files |= with_entries(.value.mutants |= map(select(.location.start.line == $l)))' "$fx/stryker.json" >"$tmp/stryker-inside.json"
reset; cfg stryker "$tmp/stryker-inside.json"
run
lacks "ranges: no note when every mutant is on a changed line" "outside the changed lines" "$out"
reset; cfg cargo-mutants "$fx/cargo-mutants.json"   # cargo-mutants starts a mutant above the hunk that touches it
run
lacks "ranges: no note for cargo-mutants" "outside the changed lines" "$out"
reset; cfg stryker "$fx/stryker.json" 0 '{"base":"feature"}'   # nothing changed: the file exists and is empty
run; check "ranges: empty diff" 0 "$rc"
file_is "ranges: no changed line, an empty ranges file" "$TOOLDIR/ranges" ""
[ -f "$outdir/ranges.txt" ] || { echo "  ranges: no $outdir/ranges.txt"; fails=$((fails+1)); }

# --- gremlins ---------------------------------------------------------------------------------------------------------
reset; cfg gremlins "$fx/gremlins.json"
run; check "gremlins: survivors" 1 "$rc"
line_in "gremlins: summary" "$SUMMARY_S4_K3_E0_N1" "$out"
count_is "gremlins: four survivor lines" '^survivor ' "$out" "$WANT_SURVIVORS_FOUR"
match_in "gremlins: LIVED" '^survivor src/calc\.ts:'"$CALC_BOUNDARY_LINE"' CONDITIONALS_BOUNDARY ' "$out"
match_in "gremlins: LIVED on a changed line" '^survivor src/calc\.ts:'"$CALC_CHANGED_LINE"' INCREMENT_DECREMENT ' "$out"
match_in "gremlins: NOT COVERED is a survivor" '^survivor src/calc\.ts:'"$CALC_NO_COVERAGE_LINE"' CONDITIONALS_BOUNDARY ' "$out"
match_in "gremlins: second file" '^survivor src/util\.ts:'"$UTIL_BOUNDARY_LINE"' CONDITIONALS_BOUNDARY ' "$out"
lacks "gremlins: TIMED OUT is no survivor" "survivor src/calc.ts:$CALC_TIMEOUT_LINE" "$out"
lacks "gremlins: TIMED OUT mutator not listed as a survivor" "ARITHMETIC_BASE" "$out"
lacks "gremlins: KILLED dropped" "CONDITIONALS_NEGATION" "$out"
lacks "gremlins: unchanged line 2 dropped" "src/calc.ts:$CALC_UNCHANGED_LINE " "$out"
lacks "gremlins: line only main changed dropped" "src/calc.ts:$CALC_MAIN_ONLY_LINE" "$out"
rep="$(cat "$report" 2>/dev/null)"
match_in "gremlins: report.txt lists the timeout as no-verdict" 'ARITHMETIC_BASE.*no-verdict|no-verdict.*ARITHMETIC_BASE' "$rep"
lacks "gremlins: report.txt replaced the previous run's rows" "EqualityOperator" "$rep"
# gremlins timeouts alone: no verdict, no survivor, exit 0
jq '.files |= map(.mutations |= map(select(.status == "TIMED OUT")))' "$fx/gremlins.json" >"$tmp/gremlins-timeout.json"
reset; cfg gremlins "$tmp/gremlins-timeout.json"
run; check "gremlins: only a timeout" 0 "$rc"
line_in "gremlins: only a timeout, summary" "$SUMMARY_S0_K0_E0_N1" "$out"
# a Stryker Timeout alone is a survivor
jq '.files |= with_entries(.value.mutants |= map(select(.status == "Timeout")))' "$fx/stryker.json" >"$tmp/stryker-timeout.json"
reset; cfg stryker "$tmp/stryker-timeout.json"
run; check "stryker: only a Timeout" 1 "$rc"
line_in "stryker: only a Timeout, summary" "$SUMMARY_S1_K0_E0_N0" "$out"

# --- mutmut (a JSON file of the mutants/*.meta files keyed by source path) -------------------------------------
reset; cfg mutmut "$fx/mutmut.json"
run; check "mutmut: survivors" 1 "$rc"
line_in "mutmut: summary" "$SUMMARY_S6_K3_E0_N0" "$out"
count_is "mutmut: six survivor lines" '^survivor ' "$out" "$WANT_SURVIVORS_SIX"
match_in "mutmut: survived (exit code 0)" '^survivor src/calc\.ts:'"$CALC_BOUNDARY_LINE"' ' "$out"
match_in "mutmut: changed line" '^survivor src/calc\.ts:'"$CALC_CHANGED_LINE"' ' "$out"
match_in "mutmut: no tests ($MUTMUT_NO_TESTS_CODE) is a survivor" '^survivor src/calc\.ts:'"$CALC_NO_COVERAGE_LINE"' ' "$out"
match_in "mutmut: timeout ($MUTMUT_TIMEOUT_CODE) is a survivor" '^survivor src/calc\.ts:'"$CALC_TIMEOUT_LINE"' ' "$out"
match_in "mutmut: second file" '^survivor src/util\.ts:'"$UTIL_BOUNDARY_LINE"' ' "$out"
count_is "mutmut: skipped ($MUTMUT_SKIPPED_CODE) dropped, the survived mutant on line $CALC_EMPTY_STRING_LINE stays" '^survivor src/calc\.ts:'"$CALC_EMPTY_STRING_LINE"' ' "$out" 1
lacks "mutmut: unchanged line 2 dropped" "src/calc.ts:$CALC_UNCHANGED_LINE " "$out"
lacks "mutmut: line only main changed dropped" "src/calc.ts:$CALC_MAIN_ONLY_LINE" "$out"
file_is "mutmut: MUTATION_REPORT is <out>/raw" "$TOOLDIR/report" "$outdir/raw"

# --- cargo-mutants (mutants.out/outcomes.json; the entry shape is from a real 27.1.0 run, the values are made up) -----------
reset; cfg cargo-mutants "$fx/cargo-mutants.json"
run; check "cargo-mutants: survivors" 1 "$rc"
line_in "cargo-mutants: summary" "$SUMMARY_S5_K3_E0_N0" "$out"
count_is "cargo-mutants: five survivor lines" '^survivor ' "$out" "$WANT_SURVIVORS_FIVE"
line_in "cargo-mutants: MissedMutant, genre and replacement" "survivor src/calc.ts:$CALC_BOUNDARY_LINE BinaryOperator survived <" "$out"
line_in "cargo-mutants: changed line" "survivor src/calc.ts:$CALC_CHANGED_LINE BinaryOperator survived ==" "$out"
line_in "cargo-mutants: Timeout is a survivor" "survivor src/calc.ts:$CALC_TIMEOUT_LINE BinaryOperator timeout -" "$out"
line_in "cargo-mutants: replacement with spaces and quotes" 'survivor src/calc.ts:'"$CALC_EMPTY_STRING_LINE"' FnValue survived "xyzzy".into()' "$out"
line_in "cargo-mutants: second file" "survivor src/util.ts:$UTIL_BOUNDARY_LINE BinaryOperator survived >=" "$out"
lacks "cargo-mutants: Unviable dropped" "Default::default()" "$out"
lacks "cargo-mutants: CaughtMutant dropped" "UnaryOperator" "$out"
lacks "cargo-mutants: unchanged line 2 dropped" "src/calc.ts:$CALC_UNCHANGED_LINE " "$out"
lacks "cargo-mutants: line only main changed dropped" "src/calc.ts:$CALC_MAIN_ONLY_LINE" "$out"
file_is "cargo-mutants: MUTATION_REPORT is <out>/raw" "$TOOLDIR/report" "$outdir/raw"
# the mutator in an exclusion line is the genre
mkdir -p "$tmp/cm-handoff"; printf -- '- src/util.ts:%s BinaryOperator: x >= %s and x > %s agree on every input the type allows\n' "$UTIL_BOUNDARY_LINE" "$UTIL_THRESHOLD" "$UTIL_THRESHOLD" >"$tmp/cm-handoff/mutation-exclusions.md"
reset; cfg cargo-mutants "$fx/cargo-mutants.json"
run --handoff "$tmp/cm-handoff"; check "cargo-mutants: one exclusion" 1 "$rc"
line_in "cargo-mutants: exclusion counted" "$SUMMARY_S4_K3_E1_N0" "$out"
# a run that did not finish (end_time null) is exit 2, never a pass on the mutants that did run
jq '.end_time = null | .outcomes |= map(select(.summary != "MissedMutant" and .summary != "Timeout"))' "$fx/cargo-mutants.json" >"$tmp/cm-unfinished.json"
reset; cfg cargo-mutants "$tmp/cm-unfinished.json"
run; check "cargo-mutants: unfinished run" "$EXIT_ERROR" "$rc"
contains "cargo-mutants unfinished: says so" "did not finish" "$out"
# a baseline that failed (cargo-mutants could not build or test the unmutated tree) ran no mutant: exit 2, never a pass
jq '.outcomes |= map(select(.scenario == "Baseline") | .summary = "Failure") | .total_mutants = 0' "$fx/cargo-mutants.json" >"$tmp/cm-baseline-failed.json"
reset; cfg cargo-mutants "$tmp/cm-baseline-failed.json"
run; check "cargo-mutants: failed baseline" "$EXIT_ERROR" "$rc"
contains "cargo-mutants failed baseline: says so" "baseline" "$out"
lacks "cargo-mutants failed baseline: no clean summary" "0 survivors" "$out"
# a run with no mutants (only the baseline) is zero rows
jq '.outcomes |= map(select(.scenario == "Baseline")) | .total_mutants = 0' "$fx/cargo-mutants.json" >"$tmp/cm-none.json"
reset; cfg cargo-mutants "$tmp/cm-none.json"
run; check "cargo-mutants: no mutants" 0 "$rc"
line_in "cargo-mutants no mutants: summary" "$SUMMARY_S0_K0_E0_N0" "$out"

# --- exit 0: nothing survives ------------------------------------------------------------------------------------------
jq '.files |= with_entries(.value.mutants |= map(select(.status == "Killed")))' "$fx/stryker.json" >"$tmp/stryker-killed.json"
reset; cfg stryker "$tmp/stryker-killed.json"
run; check "all killed" 0 "$rc"
line_in "all killed: summary" "$SUMMARY_S0_K3_E0_N0" "$out"
lacks "all killed: no survivor line" "survivor " "$out"
printf '%s\n' "$STRYKER_EMPTY_REPORT" >"$tmp/stryker-empty.json"
reset; cfg stryker "$tmp/stryker-empty.json"
run; check "a valid report with no mutants" 0 "$rc"
line_in "no mutants: summary" "$SUMMARY_S0_K0_E0_N0" "$out"
# a tool that exits non-zero is not an error by itself
reset; cfg stryker "$tmp/stryker-killed.json" "$TOOL_EXIT_NONZERO"
run; check "tool exit 3, report valid, nothing survives" 0 "$rc"
reset; cfg stryker "$fx/stryker.json" "$TOOL_EXIT_NONZERO"
run; check "tool exit 3, report valid, survivors" 1 "$rc"

# --- exclusions: <handoff>/mutation-exclusions.md ---------------------------------------------------------------------------
handoff="$tmp/handoff"; mkdir -p "$handoff"
cat >"$handoff/mutation-exclusions.md" <<E
# Approved equivalence claims (owner)

- src/calc.ts:$CALC_NO_COVERAGE_LINE EqualityOperator: n <= 0 and n < 0 differ only at 0, where both return 0
- src/calc.ts:$CALC_BOUNDARY_LINE ArithmeticOperator: right path and line, wrong mutator
- src/calc.ts:99 EqualityOperator: no such line
- src/other.ts:11 EqualityOperator: another path, same line and mutator as the util.ts survivor
E
reset; cfg stryker "$fx/stryker.json"
run --handoff "$handoff"; check "stryker: one exclusion" 1 "$rc"
line_in "stryker exclusion: summary" "$SUMMARY_S5_K3_E1_N0" "$out"
lacks "stryker exclusion: the excluded mutant is not listed" "survivor src/calc.ts:$CALC_NO_COVERAGE_LINE" "$out"
match_in "stryker exclusion: same mutator, other line stays" '^survivor src/calc\.ts:'"$CALC_BOUNDARY_LINE"' EqualityOperator ' "$out"
match_in "stryker exclusion: same line and mutator, other path stays" '^survivor src/util\.ts:'"$UTIL_BOUNDARY_LINE"' EqualityOperator ' "$out"
match_in "stryker exclusion: same line, other mutator stays" '^survivor src/calc\.ts:'"$CALC_TIMEOUT_LINE"' ArithmeticOperator ' "$out"
run; check "no --handoff: the file is ignored" 1 "$rc"
line_in "no --handoff: summary" "$SUMMARY_S6_K3_E0_N0" "$out"
cat >"$handoff/mutation-exclusions.md" <<E
- src/calc.ts:$CALC_CHANGED_LINE INCREMENT_DECREMENT: claim one
- src/calc.ts:$CALC_BOUNDARY_LINE CONDITIONALS_BOUNDARY: claim two: with a colon in the reason
- src/calc.ts:$CALC_NO_COVERAGE_LINE CONDITIONALS_BOUNDARY: claim three
- src/util.ts:$UTIL_BOUNDARY_LINE CONDITIONALS_BOUNDARY: claim four
E
reset; cfg gremlins "$fx/gremlins.json"
run --handoff "$handoff"; check "gremlins: every survivor excluded" 0 "$rc"
line_in "gremlins exclusions: summary" "$SUMMARY_S0_K3_E4_N1" "$out"
lacks "gremlins exclusions: no survivor line" "survivor " "$out"

# --- exclusions: one claim line per survivor (same path, line and mutator twice needs two claim lines; fail closed) ------------
# stryker_report ROW...: a Stryker report for src/calc.ts (line 10 is on a changed line); ROW is "id line mutator status replacement".
stryker_report() {
  local rows="" r id ln mu st rp
  for r in "$@"; do
    read -r id ln mu st rp <<<"$r"
    rows="$rows$(jq -nc --arg id "$id" --argjson l "$ln" --argjson ce "$COLUMN_END" --arg m "$mu" --arg s "$st" --arg rp "$rp" \
      '{id:$id, mutatorName:$m, replacement:$rp, location:{start:{line:$l,column:1},end:{line:$l,column:$ce}}, status:$s}'),"
  done
  printf '%s%s%s\n' "$STRYKER_CALC_HEAD" "${rows%,}" "$STRYKER_CALC_TAIL"
}
amb="mutation-gate: ambiguous exclusion src/calc.ts:$CALC_BOUNDARY_LINE ConditionalExpression"

# 1. two survivors of one mutator on one line, one claim: neither is excluded, the gate says why
stryker_report "1 $CALC_BOUNDARY_LINE ConditionalExpression Survived true" "$MUTANT_ID_SECOND $CALC_BOUNDARY_LINE ConditionalExpression Survived false" >"$tmp/stryker-two.json"
printf '%s\n' "- src/calc.ts:$CALC_BOUNDARY_LINE ConditionalExpression: the true mutant is equivalent" >"$handoff/mutation-exclusions.md"
reset; cfg stryker "$tmp/stryker-two.json"
run --handoff "$handoff"; check "two survivors, one claim" 1 "$rc"
line_in "two survivors, one claim: summary" "$SUMMARY_S2_K0_E0_N0" "$out"
count_is "two survivors, one claim: both stay survivors" '^survivor src/calc\.ts:'"$CALC_BOUNDARY_LINE"' ConditionalExpression ' "$out" "$WANT_TWIN_SURVIVORS"
match_in "two survivors, one claim: the true mutant is listed" '^survivor src/calc\.ts:'"$CALC_BOUNDARY_LINE"' ConditionalExpression [^ ]+ true$' "$out"
match_in "two survivors, one claim: the false mutant is listed" '^survivor src/calc\.ts:'"$CALC_BOUNDARY_LINE"' ConditionalExpression [^ ]+ false$' "$out"
line_in "two survivors, one claim: ambiguous line" "$amb: 1 claims for $WANT_TWIN_SURVIVORS survivors" "$out"
count_is "two survivors, one claim: ambiguous line is no survivor line" '^survivor ' "$out" "$WANT_TWIN_SURVIVORS"
count_is "two survivors, one claim: one ambiguous line per key" '^mutation-gate: ambiguous exclusion ' "$out" 1

# 2. two identical claim lines cover both survivors
printf '%s\n' "- src/calc.ts:$CALC_BOUNDARY_LINE ConditionalExpression: the true mutant is equivalent" \
  "- src/calc.ts:$CALC_BOUNDARY_LINE ConditionalExpression: the false mutant is equivalent" >"$handoff/mutation-exclusions.md"
reset; cfg stryker "$tmp/stryker-two.json"
run --handoff "$handoff"; check "two survivors, two claims" 0 "$rc"
line_in "two survivors, two claims: summary" "$SUMMARY_S0_K0_E2_N0" "$out"
lacks "two survivors, two claims: no survivor line" "survivor " "$out"
lacks "two survivors, two claims: not ambiguous" "ambiguous" "$out"

# 2b. more claim lines than survivors still excludes them all (a claim for a mutant that no longer survives is harmless)
printf '%s\n' "- src/calc.ts:$CALC_BOUNDARY_LINE ConditionalExpression: first" "- src/calc.ts:$CALC_BOUNDARY_LINE ConditionalExpression: second" \
  "- src/calc.ts:$CALC_BOUNDARY_LINE ConditionalExpression: third" >"$handoff/mutation-exclusions.md"
reset; cfg stryker "$tmp/stryker-two.json"
run --handoff "$handoff"; check "two survivors, three claims" 0 "$rc"
line_in "two survivors, three claims: summary" "$SUMMARY_S0_K0_E2_N0" "$out"
lacks "two survivors, three claims: not ambiguous" "ambiguous" "$out"

# 2c. three survivors, two claims: fewer claims than survivors, none excluded
stryker_report "1 $CALC_BOUNDARY_LINE ConditionalExpression Survived true" "$MUTANT_ID_SECOND $CALC_BOUNDARY_LINE ConditionalExpression Survived false" \
  "3 10 ConditionalExpression NoCoverage n > 0" >"$tmp/stryker-three.json"
printf '%s\n' "- src/calc.ts:$CALC_BOUNDARY_LINE ConditionalExpression: first" "- src/calc.ts:$CALC_BOUNDARY_LINE ConditionalExpression: second" >"$handoff/mutation-exclusions.md"
reset; cfg stryker "$tmp/stryker-three.json"
run --handoff "$handoff"; check "three survivors, two claims" 1 "$rc"
line_in "three survivors, two claims: summary" "$SUMMARY_S3_K0_E0_N0" "$out"
count_is "three survivors, two claims: all three listed" '^survivor src/calc\.ts:'"$CALC_BOUNDARY_LINE"' ConditionalExpression ' "$out" "$WANT_TRIPLET_SURVIVORS"
line_in "three survivors, two claims: ambiguous line" "$amb: $WANT_TWIN_SURVIVORS claims for $WANT_TRIPLET_SURVIVORS survivors" "$out"

# 2d. an ambiguous key does not spoil a key whose claims match: only the ambiguous key's survivors stay
stryker_report "1 $CALC_BOUNDARY_LINE ConditionalExpression Survived true" "$MUTANT_ID_SECOND $CALC_BOUNDARY_LINE ConditionalExpression Survived false" \
  "3 11 EqualityOperator NoCoverage n < 0" >"$tmp/stryker-mixed.json"
printf '%s\n' "- src/calc.ts:$CALC_BOUNDARY_LINE ConditionalExpression: only one" "- src/calc.ts:$CALC_NO_COVERAGE_LINE EqualityOperator: equivalent" >"$handoff/mutation-exclusions.md"
reset; cfg stryker "$tmp/stryker-mixed.json"
run --handoff "$handoff"; check "one ambiguous key, one matched key" 1 "$rc"
line_in "mixed keys: summary" "$SUMMARY_S2_K0_E1_N0" "$out"
line_in "mixed keys: ambiguous line" "$amb: 1 claims for $WANT_TWIN_SURVIVORS survivors" "$out"
lacks "mixed keys: the matched key is excluded" "survivor src/calc.ts:$CALC_NO_COVERAGE_LINE" "$out"

# 3. a killed mutant of the same key does not count: one claim, one survivor, one killed -> excluded
stryker_report "1 $CALC_BOUNDARY_LINE ConditionalExpression Survived true" "$MUTANT_ID_SECOND $CALC_BOUNDARY_LINE ConditionalExpression Killed false" >"$tmp/stryker-killed-twin.json"
printf '%s\n' "- src/calc.ts:$CALC_BOUNDARY_LINE ConditionalExpression: the true mutant is equivalent" >"$handoff/mutation-exclusions.md"
reset; cfg stryker "$tmp/stryker-killed-twin.json"
run --handoff "$handoff"; check "one survivor, one killed twin, one claim" 0 "$rc"
line_in "killed twin: summary" "$SUMMARY_S0_K1_E1_N0" "$out"
lacks "killed twin: not ambiguous" "ambiguous" "$out"
lacks "killed twin: no survivor line" "survivor " "$out"

# 4. gremlins: a TIMED OUT row (no-verdict) with the key of a LIVED survivor does not make the one claim ambiguous
jq -n "$JQ_GREMLINS_TWIN" >"$tmp/gremlins-twin.json"
printf '%s\n' "- src/calc.ts:$CALC_BOUNDARY_LINE CONDITIONALS_BOUNDARY: equivalent" >"$handoff/mutation-exclusions.md"
reset; cfg gremlins "$tmp/gremlins-twin.json"
run --handoff "$handoff"; check "gremlins: LIVED plus TIMED OUT, one claim" 0 "$rc"
line_in "gremlins no-verdict twin: summary" "$SUMMARY_S0_K0_E1_N1" "$out"
lacks "gremlins no-verdict twin: not ambiguous" "ambiguous" "$out"
lacks "gremlins no-verdict twin: no survivor line" "survivor " "$out"
# 4b. the same with an unrun (Pending) twin in Stryker: still exit 2 for the incomplete run, but the claim is not ambiguous
stryker_report "1 $CALC_BOUNDARY_LINE ConditionalExpression Survived true" "$MUTANT_ID_SECOND $CALC_BOUNDARY_LINE ConditionalExpression Pending false" >"$tmp/stryker-pending-twin.json"
printf '%s\n' "- src/calc.ts:$CALC_BOUNDARY_LINE ConditionalExpression: equivalent" >"$handoff/mutation-exclusions.md"
reset; cfg stryker "$tmp/stryker-pending-twin.json"
run --handoff "$handoff"; check "stryker: survivor plus Pending twin, one claim" "$EXIT_ERROR" "$rc"
line_in "pending twin: summary" "$SUMMARY_S0_K0_E1_N0" "$out"
lacks "pending twin: not ambiguous" "ambiguous" "$out"

# 5. mutmut: the mutator column is the unique mutant key, so a claim for one mutant on a shared line excludes only that one
jq -n "$JQ_MUTMUT_TWO" >"$tmp/mutmut-two.json"
printf '%s\n' "- src/calc.ts:$CALC_BOUNDARY_LINE src.calc.x_fee__mutmut_1: equivalent" >"$handoff/mutation-exclusions.md"
reset; cfg mutmut "$tmp/mutmut-two.json"
run --handoff "$handoff"; check "mutmut: two mutants on one line, one claim" 1 "$rc"
line_in "mutmut two on a line: summary" "$SUMMARY_S1_K0_E1_N0" "$out"
match_in "mutmut two on a line: the unclaimed mutant stays" '^survivor src/calc\.ts:'"$CALC_BOUNDARY_LINE"' src\.calc\.x_fee__mutmut_2 ' "$out"
lacks "mutmut two on a line: the claimed mutant is gone" "src.calc.x_fee__mutmut_1" "$out"
lacks "mutmut two on a line: not ambiguous" "ambiguous" "$out"

# --- the base ref ------------------------------------------------------------------------------------------------------------
rm -f "$handoff/mutation-exclusions.md"
reset; cfg stryker "$fx/stryker.json" 0 '{}'      # no .base, no environments: origin/main
run; check "base: origin/main by default" 1 "$rc"
file_is "base: default is origin/main" "$TOOLDIR/base" "origin/main"
reset; cfg stryker "$fx/stryker.json" 0 '{"environments":{"dev":{"branch":"develop"}}}'
run; check "base: origin/<dev branch>" 1 "$rc"
file_is "base: origin/<environments.dev.branch>" "$TOOLDIR/base" "origin/develop"
reset; cfg stryker "$fx/stryker.json" 0 '{"base":"mid","environments":{"dev":{"branch":"develop"}}}'
run; check "base: .base narrows the diff to util.ts" 1 "$rc"
file_is "base: .base beats the dev branch" "$TOOLDIR/base" "mid"
line_in "base: only the util.ts change counts" "$SUMMARY_S1_K1_E0_N0" "$out"
lacks "base: calc.ts survivors dropped" "src/calc.ts" "$out"
match_in "base: util.ts survivor kept" '^survivor src/util\.ts:'"$UTIL_BOUNDARY_LINE"' ' "$out"
reset; cfg stryker "$fx/stryker.json" 0 '{"base":"no-such-ref"}'
run --base main; check "base: --base beats .base" 1 "$rc"
file_is "base: --base is MUTATION_BASE" "$TOOLDIR/base" "main"
line_in "base: --base main sees the whole change" "$SUMMARY_S6_K3_E0_N0" "$out"

# /playtest runs the gate on the integration branch's worktree. Its base must be the dev branch: with the integration branch
# (here `feature`, the checked-out head) as base, base and head are one commit, no line counts as changed and a survivor goes unseen.
reset; cfg stryker "$fx/stryker.json" 0 '{"environments":{"dev":{"branch":"develop"}}}'
run --base origin/develop; check "playtest base: the dev branch finds the planted survivors" 1 "$rc"
match_in "playtest base: the dev branch names a survivor" '^survivor src/calc\.ts:' "$out"
run --base feature; check "playtest base: the integration branch finds nothing, exit 0" 0 "$rc"
lacks "playtest base: no survivor is named with the integration branch as base" "survivor " "$out"

# --- baseline: mutation.test twice before the tool --------------------------------------------------------------------------
reset; cfg stryker "$fx/stryker.json"
run; check "baseline green: tests ran twice" 1 "$rc"
[ "$(calls "$TOOLDIR/test-count")" = "$WANT_BASELINE_TEST_RUNS" ] || { echo "  baseline green: mutation.test ran $(calls "$TOOLDIR/test-count") times, want $WANT_BASELINE_TEST_RUNS"; fails=$((fails+1)); }
[ "$(calls "$TOOLDIR/tool-count")" = 1 ] || { echo "  baseline green: mutation.tool ran $(calls "$TOOLDIR/tool-count") times, want 1"; fails=$((fails+1)); }
reset; echo "1 1" >"$tmp/seq"; cfg stryker "$fx/stryker.json"
run; check "baseline red" "$EXIT_ERROR" "$rc"
contains "baseline red: says so" "baseline red" "$out"
lacks "baseline red: is not flaky" "baseline flaky" "$out"
[ "$(calls "$TOOLDIR/test-count")" = "$WANT_BASELINE_TEST_RUNS" ] || { echo "  baseline red: mutation.test ran $(calls "$TOOLDIR/test-count") times, want $WANT_BASELINE_TEST_RUNS"; fails=$((fails+1)); }
[ ! -e "$TOOLDIR/tool-count" ] || { echo "  baseline red: mutation.tool ran anyway"; fails=$((fails+1)); }
reset; echo "0 1" >"$tmp/seq"; cfg stryker "$fx/stryker.json"
run; check "baseline flaky (pass, fail)" "$EXIT_ERROR" "$rc"
contains "baseline flaky: says so" "baseline flaky" "$out"
[ ! -e "$TOOLDIR/tool-count" ] || { echo "  baseline flaky: mutation.tool ran anyway"; fails=$((fails+1)); }
reset; echo "1 0" >"$tmp/seq"; cfg stryker "$fx/stryker.json"
run; check "baseline flaky (fail, pass)" "$EXIT_ERROR" "$rc"
contains "baseline flaky (fail, pass): says so" "baseline flaky" "$out"
[ ! -e "$TOOLDIR/tool-count" ] || { echo "  baseline flaky (fail, pass): mutation.tool ran anyway"; fails=$((fails+1)); }

# --- not configured, missing keys ---------------------------------------------------------------------------------------------
reset; echo '{"base":"main"}' >"$adapter"; export AGENT_KIT_PROJECT="$adapter"
run; check "no mutation key" 0 "$rc"
[ -z "$out" ] || { echo "  no mutation key: want no stdout and no stderr, got: $(head -c "$SHOW_BYTES" <<<"$out")"; fails=$((fails+1)); }
[ ! -e "$TOOLDIR/test-count" ] && [ ! -e "$TOOLDIR/tool-count" ] || { echo "  no mutation key: something ran"; fails=$((fails+1)); }
reset; echo '{"base":"main","mutation":false}' >"$adapter"
run; check "mutation off" 0 "$rc"
line_in "mutation off: message" 'Mutation gate: off ("mutation": false in agent-kit.json)' "$out"
[ ! -e "$TOOLDIR/test-count" ] && [ ! -e "$TOOLDIR/tool-count" ] || { echo "  mutation off: something ran"; fails=$((fails+1)); }
unset AGENT_KIT_PROJECT
run; check "no adapter at all" 0 "$rc"
[ -z "$out" ] || { echo "  no adapter: want no output, got: $(head -c "$SHOW_BYTES" <<<"$out")"; fails=$((fails+1)); }
t="sh $tmp/faketest.sh $tmp/seq $TOOLDIR/test-count"; tl="sh $tmp/faketool.sh $fx/stryker.json 0"
export AGENT_KIT_PROJECT="$adapter"
reset; jq -n --arg t "$tl" --arg x "$t" '{base:"main", mutation:{tool:$t, test:$x}}' >"$adapter"
run; check "missing mutation.reader" "$EXIT_ERROR" "$rc"
contains "missing reader: names the key" "mutation.reader" "$out"
reset; jq -n --arg t "$tl" --arg r stryker '{base:"main", mutation:{tool:$t, reader:$r}}' >"$adapter"
run; check "missing mutation.test" "$EXIT_ERROR" "$rc"
contains "missing test: names the key" "mutation.test" "$out"
reset; jq -n --arg x "$t" --arg r stryker '{base:"main", mutation:{test:$x, reader:$r}}' >"$adapter"
run; check "missing mutation.tool" "$EXIT_ERROR" "$rc"
contains "missing tool: names the key" "mutation.tool" "$out"
reset; jq -n --arg t "$tl" --arg x "$t" '{base:"main", mutation:{tool:$t, test:$x, reader:"pytest"}}' >"$adapter"
run; check "unknown mutation.reader" "$EXIT_ERROR" "$rc"
contains "unknown reader: names the key" "mutation.reader" "$out"
[ ! -e "$TOOLDIR/tool-count" ] || { echo "  missing key: mutation.tool ran anyway"; fails=$((fails+1)); }

# --- tool and input errors: exit 2 -------------------------------------------------------------------------------------------
# a good run first, so a stale <out>/raw is on disk: the gate must not read it
reset; cfg stryker "$fx/stryker.json"; run
reset; cfg stryker - 0
run; check "tool writes no report (a stale one is on disk)" "$EXIT_ERROR" "$rc"
[ -n "$out" ] || { echo "  no report: no message"; fails=$((fails+1)); }
reset; cfg stryker - 1
run; check "tool fails and writes no report" "$EXIT_ERROR" "$rc"
reset; cfg stryker garbage 0
run; check "unparsable report" "$EXIT_ERROR" "$rc"
[ -n "$out" ] || { echo "  unparsable report: no message"; fails=$((fails+1)); }
reset; cfg stryker "$fx/stryker.json" 0 '{"base":"no-such-ref"}'
run; check "unknown base ref" "$EXIT_ERROR" "$rc"
[ -n "$out" ] || { echo "  unknown base: no message"; fails=$((fails+1)); }
reset; cfg stryker "$fx/stryker.json"
run --no-such-flag; check "unknown argument" "$EXIT_ERROR" "$rc"
mkdir -p "$tmp/nogit"
out="$( cd "$tmp/nogit" && "$mg" 2>&1 )"; rc=$?; check "outside a git worktree" "$EXIT_ERROR" "$rc"

# --- a linked worktree: the report goes to the shared git dir, the worktree stays clean ---------------------------------------
git -C "$repo" worktree add -q -b linked "$tmp/wt" feature
reset; cfg stryker "$fx/stryker.json"
rm -rf "$common/agent-kit"
out="$( cd "$tmp/wt" && "$mg" 2>&1 )"; rc=$?; check "linked worktree" 1 "$rc"
line_in "linked worktree: summary" "$SUMMARY_S6_K3_E0_N0" "$out"
[ -f "$outdir/report.txt" ] || { echo "  linked worktree: no report.txt at $outdir"; fails=$((fails+1)); }
file_is "linked worktree: MUTATION_REPORT" "$TOOLDIR/report" "$outdir/raw"
st="$(git -C "$tmp/wt" status --porcelain)"
[ -z "$st" ] || { echo "  linked worktree is not clean after a run: $st"; fails=$((fails+1)); }

# ======================================================= more cases ====================================

# --- paths with spaces: git prints "+++ b/<path><TAB>" for them; the tab must not end up in the path ---------------------------
repo_main="$repo"; repo="$tmp/repo-space"
git init -q -b main "$repo"
git -C "$repo" config user.email t@example.com; git -C "$repo" config user.name t; git -C "$repo" config commit.gpgsign false
mkdir -p "$repo/src/my dir"
printf 'a\nb\nc\n' >"$repo/src/my dir/f.ts"
git -C "$repo" add src; git -C "$repo" commit -q -m base
git -C "$repo" checkout -q -b feature
printf 'a\nB\nc\nd\n' >"$repo/src/my dir/f.ts"           # line 2 changed, line 4 added; line 1 unchanged
printf 'x\ny\n' >"$repo/src/my dir/g.ts"                  # a new file, both lines added
git -C "$repo" add src; git -C "$repo" commit -q -m change
jq -n "$JQ_SPACE_PATH_REPORT" >"$tmp/stryker-space.json"
jq -e . "$tmp/stryker-space.json" >/dev/null || { echo "  test setup: stryker-space.json is not valid JSON"; fails=$((fails+1)); }
reset; cfg stryker "$tmp/stryker-space.json"
run; check "path with a space: survivor on a changed line" 1 "$rc"
match_in "path with a space: modified file, changed line" '^survivor src/my dir/f\.ts:'"$SPACE_DIR_SURVIVOR_LINE"' EqualityOperator ' "$out"
match_in "path with a space: new file" '^survivor src/my dir/g\.ts:1 EqualityOperator ' "$out"
lacks "path with a space: unchanged line 1 dropped" "src/my dir/f.ts:1 " "$out"
line_in "path with a space: summary" "$SUMMARY_S2_K1_E0_N0" "$out"
repo="$repo_main"

# --- a report row that is not killed and names a path that is not a file at HEAD: exit 2, never a silent drop -----------------
# absolute path (a tool that reports absolute paths)
jq --arg r "$repo" '.files |= with_entries(.key = $r + "/" + .key)' "$fx/stryker.json" >"$tmp/stryker-abs.json"
reset; cfg stryker "$tmp/stryker-abs.json"
run; check "stryker: absolute report paths" "$EXIT_ERROR" "$rc"
contains "stryker absolute: names the path" "$repo/src/calc.ts" "$out"
lacks "stryker absolute: no survivor line" "survivor " "$out"
jq --arg r "$repo" '.files |= map(.file_name = $r + "/" + .file_name)' "$fx/gremlins.json" >"$tmp/gremlins-abs.json"
reset; cfg gremlins "$tmp/gremlins-abs.json"
run; check "gremlins: absolute report paths" "$EXIT_ERROR" "$rc"
contains "gremlins absolute: names the path" "$repo/src/calc.ts" "$out"
jq --arg r "$repo" '.files |= with_entries(.key = $r + "/" + .key)' "$fx/mutmut.json" >"$tmp/mutmut-abs.json"
reset; cfg mutmut "$tmp/mutmut-abs.json"
run; check "mutmut: absolute report paths" "$EXIT_ERROR" "$rc"
contains "mutmut absolute: names the path" "$repo/src/calc.ts" "$out"
# relative to a subfolder: the tool ran inside src/, the file at HEAD is src/calc.ts
jq '.files |= with_entries(.key |= ltrimstr("src/"))' "$fx/stryker.json" >"$tmp/stryker-sub.json"
reset; cfg stryker "$tmp/stryker-sub.json"
run; check "stryker: paths relative to a subfolder" "$EXIT_ERROR" "$rc"
match_in "stryker subfolder: names the path" '(^|[^/a-z])calc\.ts' "$out"
lacks "stryker subfolder: no survivor line" "survivor " "$out"
jq '.files |= map(.file_name |= ltrimstr("src/"))' "$fx/gremlins.json" >"$tmp/gremlins-sub.json"
reset; cfg gremlins "$tmp/gremlins-sub.json"
run; check "gremlins: paths relative to a subfolder" "$EXIT_ERROR" "$rc"
# a path that exists nowhere, on an unchanged-looking line: still exit 2 (the row is not dropped for its line either)
jq -n "$JQ_NOWHERE_REPORT" \
  >"$tmp/stryker-nowhere.json"
reset; cfg stryker "$tmp/stryker-nowhere.json"
run; check "stryker: survivor on a path that is not a file" "$EXIT_ERROR" "$rc"
contains "stryker nowhere: names the path" "apps/web/zzz.ts" "$out"
# a NoCoverage / Timeout row counts as not killed too
jq '.files["apps/web/zzz.ts"].mutants[0].status = "NoCoverage"' "$tmp/stryker-nowhere.json" >"$tmp/stryker-nowhere2.json"
reset; cfg stryker "$tmp/stryker-nowhere2.json"
run; check "stryker: NoCoverage on a path that is not a file" "$EXIT_ERROR" "$rc"
# killed and dropped statuses on a path that is not a file are not an error (only non-killed rows are)
jq "$JQ_ELSEWHERE" \
  "$tmp/stryker-killed.json" >"$tmp/stryker-killed-elsewhere.json"
reset; cfg stryker "$tmp/stryker-killed-elsewhere.json"
run; check "stryker: killed and dropped rows on a path that is not a file" 0 "$rc"
lacks "stryker killed elsewhere: no survivor line" "survivor " "$out"

# --- a mutant that never ran: exit 2 "incomplete run", counted in the message ---------------------------------------------------
jq "$(printf '.files["src/calc.ts"].mutants += [%s, %s]' "$(printf "$UNRUN_MUTANT_FORMAT" "$PENDING_ID_FIRST" "$CALC_BOUNDARY_LINE" "$CALC_BOUNDARY_LINE")" "$(printf "$UNRUN_MUTANT_FORMAT" "$PENDING_ID_SECOND" "$CALC_NO_COVERAGE_LINE" "$CALC_NO_COVERAGE_LINE")")" "$fx/stryker.json" >"$tmp/stryker-pending.json"
reset; cfg stryker "$tmp/stryker-pending.json"
run; check "stryker: two Pending mutants, survivors too (incomplete beats exit 1)" "$EXIT_ERROR" "$rc"
contains "stryker pending: says incomplete run" "incomplete run" "$out"
match_in "stryker pending: names how many" 'incomplete run.*(^|[^0-9])'"$WANT_PENDING_COUNT"'([^0-9]|$)|(^|[^0-9])'"$WANT_PENDING_COUNT"'([^0-9]|$).*incomplete run' "$out"
jq "$(printf '.files["src/calc.ts"].mutants = [%s]' "$(printf "$UNRUN_MUTANT_FORMAT" "$PENDING_ID_SINGLE" "$CALC_TIMEOUT_LINE" "$CALC_TIMEOUT_LINE")")" "$fx/stryker.json" >"$tmp/stryker-pending1.json"
reset; cfg stryker "$tmp/stryker-pending1.json"
run; check "stryker: one Pending mutant, nothing else" "$EXIT_ERROR" "$rc"
match_in "stryker pending: names how many (one)" 'incomplete run.*(^|[^0-9])1([^0-9]|$)|(^|[^0-9])1([^0-9]|$).*incomplete run' "$out"
for st in RUNNABLE ERRORED; do
  jq --arg s "$st" --argjson l "$CALC_BOUNDARY_LINE" --argjson c "$GREMLINS_COLUMN" '.files[0].mutations += [{line:$l, column:$c, type:"CONDITIONALS_BOUNDARY", status:$s}]' "$fx/gremlins.json" >"$tmp/gremlins-unrun.json"
  reset; cfg gremlins "$tmp/gremlins-unrun.json"
  run; check "gremlins: $st is an incomplete run" "$EXIT_ERROR" "$rc"
  contains "gremlins $st: says incomplete run" "incomplete run" "$out"
done
for code in null "$MUTMUT_EXIT_CODE_TWO" "$MUTMUT_EXIT_CODE_SIGNAL"; do
  jq --argjson c "$code" --argjson span "$MUTMUT_SPAN" '.files["src/calc.ts"] |= (.exit_code_by_key["src.calc.x_fee__mutmut_9"] = $c
      | .source_span_by_key["src.calc.x_fee__mutmut_9"] = $span)' "$fx/mutmut.json" >"$tmp/mutmut-unrun.json"
  reset; cfg mutmut "$tmp/mutmut-unrun.json"
  run; check "mutmut: exit code $code is an incomplete run" "$EXIT_ERROR" "$rc"
  contains "mutmut $code: says incomplete run" "incomplete run" "$out"
done
# the unrun mutants are in the gate's failure, not in a clean pass: nothing survives and one mutant never ran is still exit 2
jq "$(printf '.files["src/calc.ts"].mutants = [%s]' "$(printf "$UNRUN_MUTANT_FORMAT" "$PENDING_ID_ONLY" "$CALC_BOUNDARY_LINE" "$CALC_BOUNDARY_LINE")") | .files |= with_entries(select(.key == \"src/calc.ts\"))" "$fx/stryker.json" >"$tmp/stryker-only-pending.json"
reset; cfg stryker "$tmp/stryker-only-pending.json"
run; check "stryker: only a Pending mutant" "$EXIT_ERROR" "$rc"

# --- an agent-kit.json that is not valid JSON: exit 2, never "not configured" -------------------------------------------------
reset; export AGENT_KIT_PROJECT="$adapter"
printf '{"base":"main","mutation":{"tool":"x","reader":"stryker","test":' >"$adapter"
run; check "adapter cut off mid-way" "$EXIT_ERROR" "$rc"
lacks "adapter cut off: not 'not configured'" "not configured" "$out"
[ -n "$out" ] || { echo "  adapter cut off: no message"; fails=$((fails+1)); }
printf '{"base":"main",}\n' >"$adapter"
run; check "adapter with a trailing comma and no mutation key" "$EXIT_ERROR" "$rc"
lacks "adapter trailing comma: not 'not configured'" "not configured" "$out"
[ ! -e "$TOOLDIR/test-count" ] && [ ! -e "$TOOLDIR/tool-count" ] || { echo "  invalid adapter: something ran"; fails=$((fails+1)); }

# --- gremlins "files": null (a run with no mutants) is zero rows, not an error -----------------------------------------------
reset; cfg gremlins "$fx/gremlins-no-mutants.json"
run; check "gremlins: files null" 0 "$rc"
line_in "gremlins files null: summary" "$SUMMARY_S0_K0_E0_N0" "$out"
lacks "gremlins files null: no survivor line" "survivor " "$out"

# ======================================================= mutation testing as a choice ===================================
# "mutation": {"enabled": false, ...} is set up and off by default; <handoff>/item.md holds the owner's choice for one item
# (`Mutation: on|off`).
ih="$tmp/item-handoff"; mkdir -p "$ih"
item()   { printf '%s\n' "$@" >"$ih/item.md"; }      # item LINE...: write the item's item.md
noitem() { rm -f "$ih/item.md"; }
plain()  { reset; cfg stryker "$fx/stryker.json"; }  # a complete mutation object, the state "on"
# enabled JSON: the same adapter with .mutation.enabled set to the JSON value
enabled() { plain; jq --argjson e "$1" '.mutation.enabled = $e' "$adapter" >"$adapter.tmp" && mv "$adapter.tmp" "$adapter"; }
never()  { reset; echo '{"base":"main","mutation":false}' >"$adapter"; export AGENT_KIT_PROJECT="$adapter"; }   # never set up
nokey()  { reset; echo '{"base":"main"}' >"$adapter"; export AGENT_KIT_PROJECT="$adapter"; }                    # nobody decided
idle()   { [ ! -e "$TOOLDIR/test-count" ] && [ ! -e "$TOOLDIR/tool-count" ] || { echo "  $1: mutation.test or mutation.tool ran"; fails=$((fails+1)); }; }
gated()  {   # gated LABEL: the tool ran and its survivors fail the gate
  check "$1" 1 "$rc"
  line_in "$1: summary" "$SUMMARY_S6_K3_E0_N0" "$out"
  [ "$(calls "$TOOLDIR/tool-count")" = 1 ] || { echo "  $1: mutation.tool ran $(calls "$TOOLDIR/tool-count") times, want 1"; fails=$((fails+1)); }
}
default_off='Mutation gate: off (mutation.enabled is false in agent-kit.json)'
item_off="Mutation gate: off for this item (Mutation: off in $ih/item.md)"
none_set="mutation-gate: this item asks for mutation testing (Mutation: on in $ih/item.md) and the project has none set up: put tool, reader and test under \"mutation\" in agent-kit.json (docs/project-adapter.md)"
skipped() {   # skipped LABEL LINE: exit 0, the one off line, nothing ran
  check "$1" 0 "$rc"; line_in "$1: message" "$2" "$out"; idle "$1"; lacks "$1: no survivor line" "survivor " "$out"
}

# --- 1: set up, off by default -----------------------------------------------------------------------------------------------
noitem
enabled false; run; skipped "enabled false" "$default_off"
enabled false; run --handoff "$ih"; skipped "enabled false, a handoff with no item.md" "$default_off"
item "Title: add a fee" "Size: S"
enabled false; run --handoff "$ih"; skipped "enabled false, item.md with no Mutation line" "$default_off"
noitem
enabled true; run; gated "enabled true runs"
enabled true; run --handoff "$ih"; gated "enabled true, no item.md, runs"
# "set up" means complete: with no item line, a missing key is still an error
for k in tool reader test; do
  enabled false; jq "del(.mutation.$k)" "$adapter" >"$adapter.tmp" && mv "$adapter.tmp" "$adapter"
  run --handoff "$ih"; check "enabled false without mutation.$k" "$EXIT_ERROR" "$rc"
  contains "enabled false without mutation.$k: names the key" "mutation.$k" "$out"; idle "enabled false without mutation.$k"
done

# --- 2: the item line `on` runs the gate on a project that is off by default -------------------------------------------------
item "Mutation: on (owner, /build, 2026-12-11)"
enabled false; run --handoff "$ih"; gated "enabled false, item on"
plain; run --handoff "$ih"; gated "plain object, item on"
enabled true; run --handoff "$ih"; gated "enabled true, item on"
item "Mutation: on (from parent 12)"
enabled false; run --handoff "$ih"; gated "enabled false, item on from the parent"
item "Title: add a fee" "Size: S" "Mutation: on (owner, /planning, 2026-12-11)"
enabled false; run --handoff "$ih"; gated "enabled false, item on below Title and Size"
item "Title: describe the Mutation: off flag" "Mutation: on (owner, /build, 2026-12-11)"
enabled false; run --handoff "$ih"; gated "a title that names the flag is not the Mutation line"
enabled false; jq 'del(.mutation.reader)' "$adapter" >"$adapter.tmp" && mv "$adapter.tmp" "$adapter"
run --handoff "$ih"; check "item on, set up without a reader" "$EXIT_ERROR" "$rc"; contains "item on without a reader: names the key" "mutation.reader" "$out"

# --- 3: the item line `off`, whatever the project says ---------------------------------------------------------------------------
item "Mutation: off (owner, /build, 2026-12-11)"
plain; run --handoff "$ih"; skipped "plain object, item off" "$item_off"
enabled true; run --handoff "$ih"; skipped "enabled true, item off" "$item_off"
enabled false; run --handoff "$ih"; skipped "enabled false, item off" "$item_off"
never; run --handoff "$ih"; skipped "mutation false, item off" "$item_off"
nokey; run --handoff "$ih"; skipped "no mutation key, item off" "$item_off"
reset; unset AGENT_KIT_PROJECT; run --handoff "$ih"; skipped "no adapter, item off" "$item_off"
item "Mutation: off (from parent 12)"
plain; run --handoff "$ih"; skipped "item off from the parent" "$item_off"
# the first Mutation: line is the one that counts
item "Mutation: off (owner, /build, 2026-12-11)" "Mutation: on (owner, /planning, 2026-12-10)"
plain; run --handoff "$ih"; skipped "two lines, off first" "$item_off"
item "Mutation: on (owner, /build, 2026-12-11)" "Mutation: off (owner, /planning, 2026-12-10)"
enabled false; run --handoff "$ih"; gated "two lines, on first"

# --- 4: `on` where the project has none set up ------------------------------------------------------------------------------------
item "Mutation: on (owner, /build, 2026-12-11)"
never; run --handoff "$ih"; check "mutation false, item on" "$EXIT_ERROR" "$rc"; line_in "mutation false, item on: message" "$none_set" "$out"; idle "mutation false, item on"
nokey; run --handoff "$ih"; check "no mutation key, item on" "$EXIT_ERROR" "$rc"; line_in "no mutation key, item on: message" "$none_set" "$out"; idle "no mutation key, item on"
reset; unset AGENT_KIT_PROJECT; run --handoff "$ih"; check "no adapter, item on" "$EXIT_ERROR" "$rc"; line_in "no adapter, item on: message" "$none_set" "$out"
# with no item line, false and no key behave as before
noitem
never; run --handoff "$ih"; skipped "mutation false, no item.md" 'Mutation gate: off ("mutation": false in agent-kit.json)'
nokey; run --handoff "$ih"; check "no mutation key, no item.md" 0 "$rc"; [ -z "$out" ] || { echo "  no mutation key, no item.md: want no output, got: $(head -c "$SHOW_BYTES" <<<"$out")"; fails=$((fails+1)); }; idle "no mutation key, no item.md"

# --- 5: a word that is neither on nor off, and an enabled that is not a boolean ----------------------------------------------------
item "Mutation: maybe"
for state in plain "enabled false" never; do
  $state; run --handoff "$ih"; check "item says maybe ($state)" "$EXIT_ERROR" "$rc"
  line_in "item says maybe ($state): names the word" "mutation-gate: item.md says 'Mutation: maybe': use on or off" "$out"
  idle "item says maybe ($state)"
done
noitem
for bad in '"no"' '"false"' '"true"' '0'; do
  enabled "$bad"; run; check "enabled is $bad" "$EXIT_ERROR" "$rc"; contains "enabled is $bad: names the key" "enabled" "$out"; idle "enabled is $bad"
done

# --- 6: without --handoff no item.md is read, wherever it lies ---------------------------------------------------------------------
item "Mutation: off (owner, /build, 2026-12-11)"
cp "$ih/item.md" "$repo/item.md"
plain; run; gated "no --handoff: an item off is ignored"
rm -f "$repo/item.md"
item "Mutation: on (owner, /build, 2026-12-11)"
enabled false; run; skipped "no --handoff: an item on is ignored (off by default)" "$default_off"
never; run; skipped "no --handoff: an item on is ignored (never set up)" 'Mutation gate: off ("mutation": false in agent-kit.json)'
item "Mutation: maybe"
plain; run; gated "no --handoff: a bad word is ignored"
noitem

# --- --help covers the new states, and its range still reaches the exit codes --------------------------------------------------------
run --help; check "--help" 0 "$rc"
contains "--help names item.md" "item.md" "$out"
contains "--help names enabled" "enabled" "$out"
contains "--help still reaches the exit codes" "Exit 0 no survivor" "$out"
lacks "--help prints no code" "set -uo pipefail" "$out"

# --- --handoff names a folder that does not exist: exit 2 and the folder, never a silent skip of item.md --------------------------
# Before, the gate skipped item.md without a word, so the owner's `Mutation: on` was dropped (part 1 defect).
nodir="$tmp/no-such-handoff"
for state in plain "enabled false" never nokey; do
  $state; run --handoff "$nodir"; check "missing --handoff folder ($state)" "$EXIT_ERROR" "$rc"
  contains "missing --handoff folder ($state): names the folder" "$nodir" "$out"
  lacks "missing --handoff folder ($state): no survivor line" "survivor " "$out"
  idle "missing --handoff folder ($state)"
done
reset; unset AGENT_KIT_PROJECT; run --handoff "$nodir"; check "missing --handoff folder (no adapter)" "$EXIT_ERROR" "$rc"
contains "missing --handoff folder (no adapter): names the folder" "$nodir" "$out"
run --handoff "$nodir/"; check "missing --handoff folder, trailing slash" "$EXIT_ERROR" "$rc"
contains "missing --handoff folder, trailing slash: names the folder" "$nodir" "$out"
# a folder that exists without item.md is still fine (item.md is optional)
plain; run --handoff "$ih"; check "an existing folder with no item.md still runs" 1 "$rc"

# --- each run's wall-clock seconds and mutant count are recorded; --last prints them and the background timeout to set ---------
# Dmytro's reviewer gave a 39-minute gate a 30-minute background timeout, and it was killed at mutant 17 of 23.
runs="$common/agent-kit/mutation/runs.tsv"
rm -f "$runs"
run --last; check "--last with no run recorded" 0 "$rc"
contains "--last with no run recorded says so" "no run recorded" "$out"
reset; cfg stryker "$fx/stryker.json"
jq --arg t "sleep $SLOW_TOOL_SECONDS; sh $tmp/faketool.sh $fx/stryker.json 0" '.mutation.tool = $t' "$adapter" >"$adapter.tmp" && mv "$adapter.tmp" "$adapter"
run; check "a recorded run: survivors" 1 "$rc"
[ -f "$runs" ] || { echo "  a recorded run: $runs was not written"; fails=$((fails+1)); }
rec="$(tail -n 1 "$runs" 2>/dev/null)"
[ "$(awk -F'\t' '{ print NF }' <<<"$rec")" = "$RECORD_FIELDS" ] || { echo "  a recorded run: the line is not time, head, seconds, mutants, load start, load end and cpus: '$rec'"; fails=$((fails+1)); }
[ "$(cut -f2 <<<"$rec")" = "$sha" ] || { echo "  a recorded run: the head is '$(cut -f2 <<<"$rec")', want $sha"; fails=$((fails+1)); }
secs="$(cut -f3 <<<"$rec")"
[[ "$secs" =~ ^[0-9]+$ ]] && [ "$secs" -ge "$SLOW_TOOL_SECONDS" ] || { echo "  a recorded run: seconds is '$secs', want at least $SLOW_TOOL_SECONDS"; fails=$((fails+1)); }
[ "$(cut -f4 <<<"$rec")" = "$(wc -l <"$outdir/rows.tsv" | tr -d ' ')" ] || { echo "  a recorded run: mutants is '$(cut -f4 <<<"$rec")', want the report's $(wc -l <"$outdir/rows.tsv" | tr -d ' ') rows"; fails=$((fails+1)); }
run --last; check "--last after a run" 0 "$rc"
match_in "--last names the seconds and the mutants" "last run took $secs s for [0-9]+ mutants" "$out"
idle_last="$(calls "$TOOLDIR/tool-count")"
# the next run prints the last one before it starts
run; match_in "a run prints the last run first" "^mutation-gate: last run took [0-9]+ s for [0-9]+ mutants" "$out"
[ "$(calls "$TOOLDIR/tool-count")" -gt "$idle_last" ] || { echo "  a run after --last: the tool did not run"; fails=$((fails+1)); }
# the timeout to set is 1.5 times the last run; past the 2-hour cap on a background command the gate warns
printf '%s\t%s\t%s\t%s\n' 1 "$sha" "$SHORT_RUN_SECONDS" "$LONG_RUN_MUTANTS" >>"$runs"
run --last; contains "--last: the timeout is 1.5 times the last run" "timeout of at least $SHORT_RUN_TIMEOUT s" "$out"
lacks "--last: no warning under the cap" "warning" "$out"
printf '%s\t%s\t%s\t%s\n' 1 "$sha" "$LONG_RUN_SECONDS" "$LONG_RUN_MUTANTS" >>"$runs"
run --last; check "--last past the cap" 0 "$rc"
contains "--last past the cap: the timeout" "timeout of at least $LONG_RUN_TIMEOUT s" "$out"
contains "--last past the cap: the mutants" "for $LONG_RUN_MUTANTS mutants" "$out"
match_in "--last past the cap warns about the 2-hour cap" "warning:.*(2-hour|$BACKGROUND_CAP_SECONDS)" "$out"
# the reviewer and the stage doc tell the reviewer to read --last and set the background timeout from it
for doc in kit/agents/reviewer.md kit/docs/stages.md; do
  t="$(grep -F -- 'mutation-gate --last' "$src/$doc")"
  [ -n "$t" ] || { echo "  $doc does not name mutation-gate --last"; fails=$((fails+1)); continue; }
  grep -qE '1\.5 times' <<<"$t" || { echo "  $doc: the --last line does not say 1.5 times the last run"; fails=$((fails+1)); }
  grep -qiE 'background' <<<"$t" || { echo "  $doc: the --last line does not name the background command's timeout"; fails=$((fails+1)); }
done
grep -qF -- '--last' "$src/kit/docs/project-adapter.md" || { echo "  project-adapter.md does not name mutation-gate --last"; fails=$((fails+1)); }
rm -f "$runs"

# --- the three load columns of runs.tsv: load at the start, load at the end, CPUs, `null` when unread (#286) ----------------------
# --last reads an old 4-column row and a new 7-column row the same way
printf '%s\t%s\t%s\t%s\n' 1 "$sha" "$OLD_ROW_SECONDS" "$LONG_RUN_MUTANTS" >"$runs"
run --last; check "--last on a 4-column row" 0 "$rc"; last_old="$out"
printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' 1 "$sha" "$OLD_ROW_SECONDS" "$LONG_RUN_MUTANTS" "$STUB_LOAD_START" null "$STUB_CPUS" >"$runs"
run --last; check "--last on a 7-column row" 0 "$rc"
[ "$out" = "$last_old" ] || { echo "  --last prints another text for a 7-column row: '$out' and '$last_old'"; fails=$((fails+1)); }
rm -f "$runs"
stub="$tmp/stub"; install_load_stub "$stub"
saved_path="$PATH"
export PATH="$stub:$PATH" AGENT_KIT_LOADAVG_FILE="$stub/load"
load_cols() { tail -n 1 "$runs" 2>/dev/null | cut -f5-7 | tr '\t' ' '; }
# the tool changes the load, so the start and end columns differ
reset; cfg stryker "$fx/stryker.json"
jq --arg t "echo '$STUB_LOAD_END 1.00 1.00' >$stub/load; sh $tmp/faketool.sh $fx/stryker.json 0" '.mutation.tool = $t' "$adapter" >"$adapter.tmp" && mv "$adapter.tmp" "$adapter"
run; check "load columns: survivors" 1 "$rc"
[ "$(load_cols)" = "$STUB_LOAD_START $STUB_LOAD_END $STUB_CPUS" ] || { echo "  load columns: '$(load_cols)', want '$STUB_LOAD_START $STUB_LOAD_END $STUB_CPUS'"; fails=$((fails+1)); }
# unreadable numbers: null, same exit code and summary
reset; cfg stryker "$fx/stryker.json"
echo garbage >"$stub/load"; echo garbage >"$stub/cpus"
run; check "load columns, garbage numbers: survivors" 1 "$rc"
line_in "load columns, garbage numbers: summary" "$SUMMARY_S6_K3_E0_N0" "$out"
[ "$(load_cols)" = "null null null" ] || { echo "  load columns, garbage numbers: '$(load_cols)'"; fails=$((fails+1)); }
# a kit copy without machine-load: null, same exit code and summary
cp -R "$src/kit" "$tmp/kit-copy"; rm -f "$tmp/kit-copy/bin/checks/machine-load" "$runs"
stub_load_line "$STUB_LOAD_START" >"$stub/load"; echo "$STUB_CPUS" >"$stub/cpus"
reset; cfg stryker "$fx/stryker.json"
mg_saved="$mg"; mg="$tmp/kit-copy/bin/gates/mutation-gate"
run; check "load columns, no machine-load: survivors" 1 "$rc"
line_in "load columns, no machine-load: summary" "$SUMMARY_S6_K3_E0_N0" "$out"
[ "$(load_cols)" = "null null null" ] || { echo "  load columns, no machine-load: '$(load_cols)'"; fails=$((fails+1)); }
lacks "load columns, no machine-load: no error about it" "machine-load" "$out"
mg="$mg_saved"
# the sampler's own time is not part of the seconds column: with $stub/slow, reading the CPU count takes STUB_SAMPLE_COST
# seconds on the fake clock, and the tool moves it FAKE_RUN_SECONDS
reset; cfg stryker "$fx/stryker.json"
jq --arg t "read -r now <$stub/epoch; echo \$((now + $FAKE_RUN_SECONDS)) >$stub/epoch; sh $tmp/faketool.sh $fx/stryker.json 0" '.mutation.tool = $t' "$adapter" >"$adapter.tmp" && mv "$adapter.tmp" "$adapter"
date +%s >"$stub/epoch"; : >"$stub/slow"
run; check "slow sampler: survivors" 1 "$rc"
check "slow sampler: the seconds column is the run's own time" "$FAKE_RUN_SECONDS" "$(tail -n 1 "$runs" 2>/dev/null | cut -f3)"
rm -f "$stub/slow" "$stub/epoch"
export PATH="$saved_path"; unset AGENT_KIT_LOADAVG_FILE
rm -f "$runs"

# --- with --handoff, a progress file grows while mutation.tool runs and stops when it exits ----------------------------------------
# A headless claude -p session writes nothing to its stream while it waits on a background command (measured 2026-12-15:
# no byte in 10 minutes), so the loop's stall check needs a file under the handoff folder that changes during a long run.
noitem; plain
jq --arg t "sleep $PROGRESS_TOOL_SECONDS; sh $tmp/faketool.sh $fx/stryker.json 0" '.mutation.tool = $t' "$adapter" >"$adapter.tmp" && mv "$adapter.tmp" "$adapter"
prog="$ih/mutation-progress.log"; rm -f "$prog"
AGENT_KIT_MUTATION_PROGRESS=1 run --handoff "$ih"; check "progress: the run" 1 "$rc"
[ -f "$prog" ] || { echo "  progress: $prog was not written"; fails=$((fails+1)); }
n_prog="$(grep -cE 'mutation.tool pid [0-9]+ has run [0-9]+ s' "$prog" 2>/dev/null)"
[ "${n_prog:-0}" -ge "$PROGRESS_MIN_LINES" ] || { echo "  progress: $n_prog progress lines for a $PROGRESS_TOOL_SECONDS s tool at 1 s, want at least $PROGRESS_MIN_LINES: $(cat "$prog" 2>/dev/null)"; fails=$((fails+1)); }
[ "$(sed -nE 's/.* has run ([0-9]+) s.*/\1/p' "$prog" | sort -n | uniq | wc -l | tr -d ' ')" = "${n_prog:-0}" ] || { echo "  progress: the elapsed seconds do not grow line by line: $(cat "$prog")"; fails=$((fails+1)); }
size_end="$(wc -c <"$prog" 2>/dev/null | tr -d ' ')"
sleep "$PROGRESS_SETTLE_SECONDS"
[ "$(wc -c <"$prog" 2>/dev/null | tr -d ' ')" = "$size_end" ] || { echo "  progress: the file still grows after the gate ended"; fails=$((fails+1)); }
# without --handoff there is no folder to write to, and nothing is written
rm -f "$prog"; AGENT_KIT_MUTATION_PROGRESS=1 run; [ ! -e "$prog" ] || { echo "  progress: written without --handoff"; fails=$((fails+1)); }
grep -qF 'AGENT_KIT_MUTATION_PROGRESS' "$src/kit/docs/project-adapter.md" || { echo "  project-adapter.md does not name AGENT_KIT_MUTATION_PROGRESS"; fails=$((fails+1)); }
grep -qF 'mutation-progress.log' "$src/kit/docs/stages.md" || { echo "  stages.md does not name mutation-progress.log"; fails=$((fails+1)); }
rm -f "$runs" "$prog"

# ======================================================= a file name git prints C-quoted ==================================
# git writes `+++ "b/we\"ird.ts"` for a name with a double quote, backslash, tab or newline. The gate used to miss the
# header, drop the file's changed lines and pass its survivor as "not on a changed line" (exit 0).
readonly SUMMARY_S0_K1_E0_N0="mutation-gate: 0 survivors, 1 killed, 0 excluded, 0 no-verdict"
readonly QUOTED_CHANGED_LINE=2
readonly QUOTED_KILLED_LINE=4
readonly QUOTED_NAME_QUOTE=$'we"ird.ts'
readonly QUOTED_NAME_BACKSLASH='we\ird.ts'
readonly QUOTED_NAME_TAB=$'we\tird.ts'
readonly QUOTED_NAME_NEWLINE=$'we\nird.ts'
readonly QUOTED_NAME_NON_ASCII='café.ts'
readonly QUOTED_NAME_PLAIN='plain.ts'
readonly QUOTED_MODE_NAME='mode-only.ts'
readonly QUOTED_RENAMED_NAME='renamed.ts'
readonly QUOTED_BINARY_NAME='blob.bin'
readonly QUOTED_NAME_SPACE='we x.ts'
readonly QUOTED_NAME_SPACE_QUOTE='we "x".ts'
readonly JQ_QUOTED_REPORT='def m(l; s): {mutatorName:"EqualityOperator", replacement:"x", location:{start:{line:l,column:1},end:{line:l,column:2}}, status:s};
  {schemaVersion:"1.0", thresholds:{high:80,low:60}, files:{($n): {language:"typescript", source:"x", mutants:[$m]}}}'
# quoted_repo NAME: a repo whose src/NAME has line 2 changed and line 4 added (line 1 unchanged), on a branch off main.
quoted_repo() {
  repo="$tmp/repo-quoted"; rm -rf "$repo"; git init -q -b main "$repo"
  git -C "$repo" config user.email t@example.com; git -C "$repo" config user.name t; git -C "$repo" config commit.gpgsign false
  mkdir -p "$repo/src"; printf 'a\nb\nc\n' >"$repo/src/$1"
  git -C "$repo" add src; git -C "$repo" commit -q -m base
  git -C "$repo" checkout -q -b feature
  printf 'a\nB\nc\nd\n' >"$repo/src/$1"
  git -C "$repo" add src; git -C "$repo" commit -q -m change
}
# quoted_report NAME LINE STATUS: a Stryker report with one mutant in src/NAME.
quoted_report() { jq -n --arg n "src/$1" --argjson m "$(jq -n "$JQ_QUOTED_REPORT_MUTANT" --argjson l "$2" --arg s "$3")" "$JQ_QUOTED_REPORT" >"$tmp/stryker-quoted.json"; }
readonly JQ_QUOTED_REPORT_MUTANT='{mutatorName:"EqualityOperator", replacement:"x", location:{start:{line:$l,column:1},end:{line:$l,column:2}}, status:$s}'
repo_main="$repo"
# the double quote is read: a survivor on a changed line is exit 1, one on an unchanged line is dropped
quoted_repo "$QUOTED_NAME_QUOTE"
quoted_report "$QUOTED_NAME_QUOTE" "$QUOTED_CHANGED_LINE" Survived
reset; cfg stryker "$tmp/stryker-quoted.json"
run; check "quoted name (double quote): survivor on a changed line" 1 "$rc"
match_in "quoted name (double quote): the survivor line names the file" '^survivor src/we"ird\.ts:'"$QUOTED_CHANGED_LINE"' EqualityOperator ' "$out"
file_is "quoted name (double quote): ranges name the file unquoted" "$TOOLDIR/ranges" "$(printf 'src/we"ird.ts:2-2\nsrc/we"ird.ts:4-4')"
quoted_report "$QUOTED_NAME_QUOTE" 1 Survived
reset; cfg stryker "$tmp/stryker-quoted.json"
run; check "quoted name (double quote): survivor on an unchanged line" 0 "$rc"
lacks "quoted name (double quote): unchanged line dropped" "survivor " "$out"
quoted_report "$QUOTED_NAME_QUOTE" "$QUOTED_KILLED_LINE" Killed
reset; cfg stryker "$tmp/stryker-quoted.json"
run; check "quoted name (double quote): killed mutant" 0 "$rc"
line_in "quoted name (double quote): killed is counted" "$SUMMARY_S0_K1_E0_N0" "$out"
# a plain name: unchanged results
quoted_repo "$QUOTED_NAME_PLAIN"
quoted_report "$QUOTED_NAME_PLAIN" "$QUOTED_CHANGED_LINE" Survived
reset; cfg stryker "$tmp/stryker-quoted.json"
run; check "plain name: survivor on a changed line" 1 "$rc"
line_in "plain name: summary" "$SUMMARY_S1_K0_E0_N0" "$out"
quoted_report "$QUOTED_NAME_PLAIN" "$QUOTED_KILLED_LINE" Killed
reset; cfg stryker "$tmp/stryker-quoted.json"
run; check "plain name: clean run" 0 "$rc"
# a non-ASCII name was never quoted (the gate diffs with core.quotepath=false): it keeps working
quoted_repo "$QUOTED_NAME_NON_ASCII"
quoted_report "$QUOTED_NAME_NON_ASCII" "$QUOTED_CHANGED_LINE" Survived
reset; cfg stryker "$tmp/stryker-quoted.json"
run; check "non-ASCII name: survivor on a changed line" 1 "$rc"
match_in "non-ASCII name: the survivor line names the file" '^survivor src/café\.ts:'"$QUOTED_CHANGED_LINE"' ' "$out"
# a backslash, a tab and a newline in a name: never a pass, and the path is named
for quoted_name in "$QUOTED_NAME_BACKSLASH" "$QUOTED_NAME_TAB" "$QUOTED_NAME_NEWLINE"; do
  quoted_repo "$quoted_name"
  quoted_report "$quoted_name" "$QUOTED_CHANGED_LINE" Survived
  reset; cfg stryker "$tmp/stryker-quoted.json"
  run; check "special name ($(printf %q "$quoted_name")): survivor on a changed line" "$EXIT_ERROR" "$rc"
  match_in "special name ($(printf %q "$quoted_name")): the path is named" 'we.*ird\.ts' "$out"
  quoted_report "$quoted_name" "$QUOTED_KILLED_LINE" Killed
  reset; cfg stryker "$tmp/stryker-quoted.json"
  run; check "special name ($(printf %q "$quoted_name")): killed mutant" 0 "$rc"
done
# a name with a space and a double quote: git prints `+++ "b/src/we \"x\".ts"<TAB>`; the tab must go before the unquoting
quoted_repo "$QUOTED_NAME_SPACE_QUOTE"
quoted_report "$QUOTED_NAME_SPACE_QUOTE" "$QUOTED_CHANGED_LINE" Survived
reset; cfg stryker "$tmp/stryker-quoted.json"
run; check "space and quote name: survivor on a changed line" 1 "$rc"
match_in "space and quote name: the survivor line names the real file" '^survivor src/we "x"\.ts:'"$QUOTED_CHANGED_LINE"' EqualityOperator ' "$out"
file_is "space and quote name: ranges name the real file" "$TOOLDIR/ranges" "$(printf 'src/we "x".ts:2-2\nsrc/we "x".ts:4-4')"
quoted_report "$QUOTED_NAME_SPACE_QUOTE" 1 Survived
reset; cfg stryker "$tmp/stryker-quoted.json"
run; check "space and quote name: survivor on an unchanged line" 0 "$rc"
# a name with a space and no quote: git adds the tab there too; the tab is stripped, the file is read
quoted_repo "$QUOTED_NAME_SPACE"
quoted_report "$QUOTED_NAME_SPACE" "$QUOTED_CHANGED_LINE" Survived
reset; cfg stryker "$tmp/stryker-quoted.json"
run; check "space name: survivor on a changed line" 1 "$rc"
match_in "space name: the survivor line names the real file" '^survivor src/we x\.ts:'"$QUOTED_CHANGED_LINE"' ' "$out"
file_is "space name: ranges name the real file" "$TOOLDIR/ranges" "$(printf 'src/we x.ts:2-2\nsrc/we x.ts:4-4')"
# the net: a path with added lines and no entry in the changed-line table is exit 2 naming the path, after the summary line.
# No real input gets there since quoted names are read (a tab or newline name never matches a report row), so the fake tool
# empties the table after the gate built it.
quoted_repo "$QUOTED_NAME_PLAIN"
quoted_report "$QUOTED_NAME_PLAIN" "$QUOTED_CHANGED_LINE" Survived
reset; cfg stryker "$tmp/stryker-quoted.json"; touch "$TOOLDIR/wipe-table"
run; check "net: added lines and no table entry" "$EXIT_ERROR" "$rc"
match_in "net: names the path" "src/$QUOTED_NAME_PLAIN" "$out"
line_in "net: the summary line comes first" "$SUMMARY_S0_K0_E0_N0" "$out"
quoted_report "$QUOTED_NAME_PLAIN" "$QUOTED_KILLED_LINE" Killed
reset; cfg stryker "$tmp/stryker-quoted.json"; touch "$TOOLDIR/wipe-table"
run; check "net: a killed row there changes nothing" 0 "$rc"
# a mode-only change has no added line: its row is dropped as before, exit 0
quoted_repo "$QUOTED_MODE_NAME"
git -C "$repo" reset -q --hard main; git -C "$repo" update-index --chmod=+x "src/$QUOTED_MODE_NAME"; git -C "$repo" commit -q -m mode
quoted_report "$QUOTED_MODE_NAME" "$QUOTED_CHANGED_LINE" Survived
reset; cfg stryker "$tmp/stryker-quoted.json"
run; check "mode-only change: the row is dropped" 0 "$rc"
lacks "mode-only change: no survivor" "survivor " "$out"
# a pure rename has no added line either
quoted_repo "$QUOTED_MODE_NAME"
git -C "$repo" reset -q --hard main; git -C "$repo" mv "src/$QUOTED_MODE_NAME" "src/$QUOTED_RENAMED_NAME"; git -C "$repo" commit -q -m rename
quoted_report "$QUOTED_RENAMED_NAME" "$QUOTED_CHANGED_LINE" Survived
reset; cfg stryker "$tmp/stryker-quoted.json"
run; check "pure rename: the row is dropped" 0 "$rc"
lacks "pure rename: no survivor" "survivor " "$out"
# a rename with an edit has added lines: numstat -z prints three fields, and the net names the new path, not the old one
quoted_repo "$QUOTED_MODE_NAME"
git -C "$repo" reset -q --hard main; git -C "$repo" mv "src/$QUOTED_MODE_NAME" "src/$QUOTED_RENAMED_NAME"
printf 'a\nb\nc\nd\n' >"$repo/src/$QUOTED_RENAMED_NAME"; git -C "$repo" add src; git -C "$repo" commit -q -m rename-edit
quoted_report "$QUOTED_RENAMED_NAME" "$QUOTED_CHANGED_LINE" Survived
reset; cfg stryker "$tmp/stryker-quoted.json"; touch "$TOOLDIR/wipe-table"
run; check "rename with an edit: added lines and no table entry" "$EXIT_ERROR" "$rc"
match_in "rename with an edit: names the new path" "src/$QUOTED_RENAMED_NAME" "$out"
lacks "rename with an edit: not the old path" "src/$QUOTED_MODE_NAME" "$out"
# a binary file changed in the range: numstat prints "-", no line to judge, the row is dropped
quoted_repo "$QUOTED_BINARY_NAME"
git -C "$repo" reset -q --hard main
printf 'a\0b\0c\0d\0' >"$repo/src/$QUOTED_BINARY_NAME"; git -C "$repo" add src; git -C "$repo" commit -q -m binary
quoted_report "$QUOTED_BINARY_NAME" "$QUOTED_CHANGED_LINE" Survived
reset; cfg stryker "$tmp/stryker-quoted.json"
run; check "binary file: the row is dropped" 0 "$rc"
lacks "binary file: no survivor" "survivor " "$out"
repo="$repo_main"

exit "$fails"
