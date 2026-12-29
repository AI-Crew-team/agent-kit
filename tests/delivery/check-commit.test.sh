#!/usr/bin/env bash
# kit/bin/checks/check-commit SHA: the orchestrator's own check of "checks are green" on the exact commit.
# Fixture repo and adapter are made up; the adapter lives outside the repo (AGENT_KIT_PROJECT) so the tree stays clean.
source "$(dirname "$0")/../lib/lib.sh"
# shellcheck source=../lib/load-stub.sh
source "$(dirname "$0")/../lib/load-stub.sh"
readonly EXIT_REFUSED=2
readonly EXIT_CHECK_FAILS=3
readonly EXIT_CHECK_NEVER_USED=9
readonly SHA_ABBREV_LENGTH=9
readonly MODE_READ_ONLY=555
readonly MODE_RESTORED=755
readonly OLD_PASS_DAYS=8
readonly SECONDS_PER_DAY=86400
readonly DATE_PATTERN='[0-9]{4}-[0-9]{2}-[0-9]{2}'
readonly TS_PATTERN='^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$'
readonly WANT_RUNS_THIRD_COMMIT=2
readonly WANT_RUNS_CHECK_PASSED_ZERO=2
readonly WANT_RUNS_CHECK_PASSED_ONE=3
readonly WANT_RUNS_FAILING_RERUN=5
readonly WANT_RUNS_NO_KEY=6
readonly WANT_ROWS_DIRTY_MODIFIED=2
readonly WANT_ROWS_DIRTY_UNTRACKED=3
readonly WANT_ROWS_NO_CHECK_KEY=4
readonly WANT_ROWS_FAIL=5
readonly WANT_ROWS_PASS=6
readonly WANT_ROWS_PASS_RECORDED=7
readonly WANT_ROWS_PASS_ADAPTER=9
readonly WANT_ROWS_LINKED_WORKTREE=10
readonly WANT_TREE_RUNS_RERAN=2
readonly WANT_TREE_RUNS_PASSING=3
readonly WANT_TREE_RUNS_NEW_TREE=4
readonly WANT_TREE_RUNS_FAIL_ROW=5
readonly WANT_TREE_RUNS_RECORD_PASS=6
readonly WANT_TREE_RUNS_OLD_PASS=7
readonly RAN_SECONDS=100
readonly CLOCK_BACK_SECONDS=50
readonly REAL_SLEEP_SECONDS=2
readonly END_CPUS=8
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
unset AGENT_KIT_PROJECT AGENT_KIT_CHECK_LOG
cc="$src/kit/bin/checks/check-commit"

repo="$tmp/repo"
git init -q -b main "$repo"
git -C "$repo" config user.email t@example.com; git -C "$repo" config user.name t; git -C "$repo" config commit.gpgsign false
echo one >"$repo/f"; git -C "$repo" add f; git -C "$repo" commit -q -m first
first="$(git -C "$repo" rev-parse HEAD)"
echo two >>"$repo/f"; git -C "$repo" commit -q -am second
head="$(git -C "$repo" rev-parse HEAD)"

runs="$tmp/runs"      # the fake check appends a line here each time it runs
adapter="$tmp/adapter.json"
set_adapter() { printf '%s\n' "$1" >"$adapter"; export AGENT_KIT_PROJECT="$adapter"; }
ran() { if [ -f "$runs" ]; then wc -l <"$runs" | tr -d ' '; else echo 0; fi; }
record() { echo "$repo/.git/agent-kit/checks/$1"; }
run() { ( cd "${2:-$repo}" && "$cc" "$1" 2>&1 ); }   # run SHA [DIR]
pass_check="echo CHECK-OUTPUT-LINE; pwd >$tmp/cwd; echo run >>$runs"
set_adapter "$(jq -nc --arg c "$pass_check" '{check: $c}')"

# --- refuses: wrong sha, dirty tree, untracked file; the check never runs ----------------------------------
out="$(run "$first")"; rc=$?; check "HEAD is not that commit" "$EXIT_REFUSED" "$rc"
[ -n "$out" ] || { echo "  wrong sha: no reason printed"; fails=$((fails+1)); }
contains "wrong sha: reason says HEAD" "HEAD" "$out"
check "wrong sha: check not run" 0 "$(ran)"
[ ! -e "$(record "$first")" ] && [ ! -e "$(record "$head")" ] || { echo "  record written on a refusal"; fails=$((fails+1)); }

echo changed >>"$repo/f"
out="$(run "$head")"; rc=$?; check "modified tracked file" "$EXIT_REFUSED" "$rc"
[ -n "$out" ] || { echo "  dirty tree: no reason printed"; fails=$((fails+1)); }
check "dirty tree: check not run" 0 "$(ran)"
git -C "$repo" checkout -q -- f

echo scratch >"$repo/untracked.txt"
out="$(run "$head")"; rc=$?; check "untracked file counts as dirty" "$EXIT_REFUSED" "$rc"
[ -n "$out" ] || { echo "  untracked: no reason printed"; fails=$((fails+1)); }
check "untracked: check not run" 0 "$(ran)"
rm "$repo/untracked.txt"

# --- runs the adapter's check in the worktree, output streamed -------------------------------------------------
out="$(run "$head")"; rc=$?; check "passing check" 0 "$rc"
contains "check output shown" "CHECK-OUTPUT-LINE" "$out"
check "check ran once" 1 "$(ran)"
[ "$(cat "$tmp/cwd")" = "$repo" ] || { echo "  check ran in $(cat "$tmp/cwd"), not in the worktree"; fails=$((fails+1)); }
[ -s "$(record "$head")" ] || { echo "  no pass record at $(record "$head")"; fails=$((fails+1)); }
grep -qE "$DATE_PATTERN" "$(record "$head")" 2>/dev/null || { echo "  pass record holds no date"; fails=$((fails+1)); }

# --- cached pass: no second run with the same adapter --------------------------------------------------------------------
out="$(run "$head")"; rc=$?; check "cached pass" 0 "$rc"
contains "cached pass says so" "passed" "$out"
check "cached pass: check not rerun" 1 "$(ran)"
unset AGENT_KIT_PROJECT AGENT_KIT_CHECK_LOG
out="$(run "$head")"; rc=$?; check "cached pass without an adapter is refused" "$EXIT_REFUSED" "$rc"
export AGENT_KIT_PROJECT="$adapter"
out="$(run "${head:0:$SHA_ABBREV_LENGTH}")"; rc=$?; check "abbreviated sha resolves to the same record" 0 "$rc"
check "abbreviated sha: check not rerun" 1 "$(ran)"

# --- the record is per commit and shared with linked worktrees -----------------------------------------------------------
git -C "$repo" worktree add -q --detach "$tmp/wt" "$head"
out="$(run "$head" "$tmp/wt")"; rc=$?; check "linked worktree at the same commit" 0 "$rc"
check "linked worktree finds the record in the common git dir" 1 "$(ran)"
echo three >>"$repo/f"; git -C "$repo" commit -q -am third
third="$(git -C "$repo" rev-parse HEAD)"
out="$(run "$third")"; rc=$?; check "new commit has no record" 0 "$rc"
check "new commit runs the check" "$WANT_RUNS_THIRD_COMMIT" "$(ran)"
[ -s "$(record "$third")" ] || { echo "  no record for the new commit"; fails=$((fails+1)); }

# --- check_passed: the project's own recorded pass ----------------------------------------------------------------------------
echo four >>"$repo/f"; git -C "$repo" commit -q -am fourth
fourth="$(git -C "$repo" rev-parse HEAD)"
set_adapter "$(jq -nc --arg c "$pass_check" '{check: $c, check_passed: "exit 0"}')"
out="$(run "$fourth")"; rc=$?; check "check_passed exits 0" 0 "$rc"
check "check_passed 0: full check not run" "$WANT_RUNS_CHECK_PASSED_ZERO" "$(ran)"
[ -s "$(record "$fourth")" ] || { echo "  check_passed 0: no record written"; fails=$((fails+1)); }

echo five >>"$repo/f"; git -C "$repo" commit -q -am fifth
fifth="$(git -C "$repo" rev-parse HEAD)"
set_adapter "$(jq -nc --arg c "$pass_check" '{check: $c, check_passed: "exit 1"}')"
out="$(run "$fifth")"; rc=$?; check "check_passed exits 1, check passes" 0 "$rc"
check "check_passed 1: full check ran" "$WANT_RUNS_CHECK_PASSED_ONE" "$(ran)"
[ -s "$(record "$fifth")" ] || { echo "  no record after the full check"; fails=$((fails+1)); }

# --- failing check: exit 1, no record, runs again next time --------------------------------------------------------------------------
echo six >>"$repo/f"; git -C "$repo" commit -q -am sixth
sixth="$(git -C "$repo" rev-parse HEAD)"
set_adapter "$(jq -nc --arg c "echo FAILING-LINE; echo run >>$runs; exit $EXIT_CHECK_FAILS" '{check: $c}')"
out="$(run "$sixth")"; rc=$?; check "failing check" 1 "$rc"
contains "failing output shown" "FAILING-LINE" "$out"
[ ! -e "$(record "$sixth")" ] || { echo "  record written for a failing check"; fails=$((fails+1)); }
out="$(run "$sixth")"; rc=$?; check "failing check again" 1 "$rc"
check "failing check reruns" "$WANT_RUNS_FAILING_RERUN" "$(ran)"
set_adapter "$(jq -nc --arg c "echo run >>$runs; exit 1" '{check: $c, check_passed: "exit 1"}')"
out="$(run "$sixth")"; rc=$?; check "check_passed and check both fail" 1 "$rc"

# --- missing key: exit 2 and name the key and the file -----------------------------------------------------------------------------------
set_adapter '{"base": "origin/main"}'
out="$(run "$sixth")"; rc=$?; check "adapter without check" "$EXIT_REFUSED" "$rc"
contains "names the key" "check" "$out"; contains "names the file" "agent-kit.json" "$out"
set_adapter '{"check_passed": "exit 1"}'
out="$(run "$sixth")"; rc=$?; check "check_passed failing, no check" "$EXIT_REFUSED" "$rc"
contains "names the key (no check)" "check" "$out"
unset AGENT_KIT_PROJECT AGENT_KIT_CHECK_LOG
out="$(run "$sixth")"; rc=$?; check "no adapter at all" "$EXIT_REFUSED" "$rc"
contains "names the key (no adapter)" "check" "$out"; contains "names the file (no adapter)" "agent-kit.json" "$out"
check "no check run without a key" "$WANT_RUNS_NO_KEY" "$(ran)"

# --- check log (#213): one JSON row per run in $AGENT_KIT_CHECK_LOG --------------------------------------------------------------
# Row: {ts, repo, sha, result, reason, waited_s, ran_s, load_start, load_end, cpus}; the last four are null when `check`
# did not run. result: pass | pass-recorded | pass-adapter | fail | refused. reason only for refused.
clog="$tmp/state/deeper/checks.jsonl"   # its folder does not exist yet
export AGENT_KIT_CHECK_LOG="$clog"
nrows() { if [ -f "$clog" ]; then wc -l <"$clog" | tr -d ' '; else echo 0; fi; }
last_is() {   # last_is LABEL JQ-EXPR: must be true for the newest row
  local r; r="$(tail -n 1 "$clog" 2>/dev/null)"
  [ -n "$r" ] && jq -e "$2" >/dev/null 2>&1 <<<"$r" || { echo "  $1: newest row fails '$2': ${r:-no row}"; fails=$((fails+1)); }
}
newcommit() { echo "$1" >>"$repo/f"; git -C "$repo" commit -q -am "$1"; git -C "$repo" rev-parse HEAD; }
cur="$(git -C "$repo" rev-parse HEAD)"   # sixth: clean tree, no record, still checked out

# exits that write nothing: usage error, not in a worktree, not a commit here
( cd "$repo" && "$cc" >/dev/null 2>&1 ); rc=$?; check "usage: no argument" "$EXIT_REFUSED" "$rc"
( cd "$repo" && "$cc" a b >/dev/null 2>&1 ); rc=$?; check "usage: two arguments" "$EXIT_REFUSED" "$rc"
out="$(run "$cur" "$tmp")"; rc=$?; check "not in a git worktree" "$EXIT_REFUSED" "$rc"
out="$(run no-such-ref)"; rc=$?; check "not a commit here" "$EXIT_REFUSED" "$rc"
[ ! -e "$clog" ] || { echo "  usage, not-a-worktree and not-a-commit exits wrote the check log: $(cat "$clog")"; fails=$((fails+1)); }

# refused: head-mismatch, dirty-tree (modified and untracked), no-check-key
set_adapter '{"check": "true"}'
out="$(run "$first")"; rc=$?; check "log: head mismatch" "$EXIT_REFUSED" "$rc"
check "head-mismatch: one row" 1 "$(nrows)"
last_is "head-mismatch row" '.result == "refused" and .reason == "head-mismatch" and .sha == "'"$first"'"'
last_is "row has exactly the ten keys" 'keys == ["cpus","load_end","load_start","ran_s","reason","repo","result","sha","ts","waited_s"]'
last_is "head-mismatch row: the load keys are null" "$LOAD_KEYS_NULL"
last_is "ts is UTC ISO 8601 to the second" '.ts | test("'"$TS_PATTERN"'")'
last_is "repo is the folder name, not a path" '.repo == "repo"'
[ -f "$clog" ] && [ -z "$(tail -c 1 "$clog")" ] || { echo "  row missing or not newline-terminated"; fails=$((fails+1)); }

echo changed >>"$repo/f"
out="$(run "$cur")"; rc=$?; check "log: modified tracked file" "$EXIT_REFUSED" "$rc"
check "dirty-tree (modified): one more row" "$WANT_ROWS_DIRTY_MODIFIED" "$(nrows)"
last_is "dirty-tree row" '.result == "refused" and .reason == "dirty-tree" and .sha == "'"$cur"'"'
last_is "dirty-tree row: the load keys are null" "$LOAD_KEYS_NULL"
git -C "$repo" checkout -q -- f
echo scratch >"$repo/untracked.txt"
out="$(run "$cur")"; rc=$?; check "log: untracked file" "$EXIT_REFUSED" "$rc"
check "dirty-tree (untracked): one more row" "$WANT_ROWS_DIRTY_UNTRACKED" "$(nrows)"
last_is "dirty-tree row (untracked)" '.result == "refused" and .reason == "dirty-tree"'
rm "$repo/untracked.txt"

set_adapter '{"base": "origin/main"}'
out="$(run "$cur")"; rc=$?; check "log: no check key" "$EXIT_REFUSED" "$rc"
check "no-check-key: one more row" "$WANT_ROWS_NO_CHECK_KEY" "$(nrows)"
last_is "no-check-key row" '.result == "refused" and .reason == "no-check-key" and .sha == "'"$cur"'"'
last_is "no-check-key row: the load keys are null" "$LOAD_KEYS_NULL"

# fail
set_adapter "$(jq -nc --arg c "exit $EXIT_CHECK_FAILS" '{check: $c}')"
out="$(run "$cur")"; rc=$?; check "log: failing check" 1 "$rc"
check "fail: one more row" "$WANT_ROWS_FAIL" "$(nrows)"
last_is "fail row" '.result == "fail" and .reason == null and .sha == "'"$cur"'"'

# pass, then pass-recorded (full and abbreviated sha: the row holds the full sha)
set_adapter '{"check": "true"}'
out="$(run "$cur")"; rc=$?; check "log: passing check" 0 "$rc"
check "pass: one more row" "$WANT_ROWS_PASS" "$(nrows)"
last_is "pass row" '.result == "pass" and .reason == null and .sha == "'"$cur"'"'
out="$(run "$cur")"; rc=$?; check "log: recorded pass" 0 "$rc"
check "pass-recorded: one more row" "$WANT_ROWS_PASS_RECORDED" "$(nrows)"
last_is "pass-recorded row" '.result == "pass-recorded" and .reason == null and .sha == "'"$cur"'"'
last_is "pass-recorded row: the load keys are null" "$LOAD_KEYS_NULL"
out="$(run "${cur:0:$SHA_ABBREV_LENGTH}")"; rc=$?; check "log: recorded pass by abbreviated sha" 0 "$rc"
last_is "abbreviated sha: the row holds the full sha" '.result == "pass-recorded" and .sha == "'"$cur"'"'

# pass-adapter
cur="$(newcommit seventh)"
set_adapter "$(jq -nc --arg c "exit $EXIT_CHECK_NEVER_USED" '{check: $c, check_passed: "exit 0"}')"
out="$(run "$cur")"; rc=$?; check "log: check_passed says yes" 0 "$rc"
check "pass-adapter: one more row" "$WANT_ROWS_PASS_ADAPTER" "$(nrows)"
last_is "pass-adapter row" '.result == "pass-adapter" and .reason == null and .sha == "'"$cur"'"'
last_is "pass-adapter row: the load keys are null" "$LOAD_KEYS_NULL"

# linked worktree: repo is the main repo's folder name
cur="$(newcommit eighth)"
set_adapter '{"check": "true"}'
git -C "$repo" worktree add -q --detach "$tmp/linked-wt" "$cur"
out="$(run "$cur" "$tmp/linked-wt")"; rc=$?; check "log: run in a linked worktree" 0 "$rc"
check "linked worktree: one more row" "$WANT_ROWS_LINKED_WORKTREE" "$(nrows)"
last_is "linked worktree logs the main repo's folder name" '.repo == "repo" and .result == "pass" and .sha == "'"$cur"'"'

# default log path under HOME when AGENT_KIT_CHECK_LOG is unset
unset AGENT_KIT_CHECK_LOG
rm -rf "$HOME/.local"
out="$(run "$first")"; rc=$?; check "log: default path, refusal" "$EXIT_REFUSED" "$rc"
dlog="$HOME/.local/state/agent-kit/checks.jsonl"
clog="$dlog"; check "default path ~/.local/state/agent-kit/checks.jsonl: one row" 1 "$(nrows)"
jq -e '.result == "refused" and .reason == "head-mismatch" and .repo == "repo"' "$dlog" >/dev/null 2>&1 || { echo "  default log row wrong: $(cat "$dlog" 2>/dev/null)"; fails=$((fails+1)); }

# an unwritable log never changes exit code, stdout or stderr
runsplit() { ( cd "$repo" && "$cc" "$1" >"$tmp/o" 2>"$tmp/e" ); echo $?; }   # prints the exit code; stdout in $tmp/o, stderr in $tmp/e
touch "$tmp/notadir"; mkdir -p "$tmp/adir" "$tmp/rodir"
bad_paths=("$tmp/notadir/sub/checks.jsonl" "$tmp/adir")
if [ "$(id -u)" != 0 ]; then chmod "$MODE_READ_ONLY" "$tmp/rodir"; bad_paths+=("$tmp/rodir/checks.jsonl"); fi
for bad in "${bad_paths[@]}"; do
  lbl="unwritable ${bad#"$tmp"/}"
  cur="$(newcommit "log-$RANDOM")"
  set_adapter '{"check": "true"}'
  # refusal: same exit, stdout and stderr as with a good log
  export AGENT_KIT_CHECK_LOG="$tmp/good.jsonl"; rc="$(runsplit "$first")"; good_o="$(cat "$tmp/o")"; good_e="$(cat "$tmp/e")"
  export AGENT_KIT_CHECK_LOG="$bad"; rc2="$(runsplit "$first")"
  check "$lbl: refusal exit" "$rc" "$rc2"
  [ "$good_o" = "$(cat "$tmp/o")" ] || { echo "  $lbl: refusal stdout changed"; fails=$((fails+1)); }
  [ "$good_e" = "$(cat "$tmp/e")" ] && [ -n "$good_e" ] || { echo "  $lbl: refusal stderr changed: $(cat "$tmp/e")"; fails=$((fails+1)); }
  # pass, then pass-recorded
  rc="$(runsplit "$cur")"; check "$lbl: pass exit" 0 "$rc"
  [ "$(cat "$tmp/o")" = "check-commit: $cur passed" ] || { echo "  $lbl: pass stdout: $(cat "$tmp/o")"; fails=$((fails+1)); }
  [ ! -s "$tmp/e" ] || { echo "  $lbl: pass wrote to stderr: $(cat "$tmp/e")"; fails=$((fails+1)); }
  [ -s "$(record "$cur")" ] || { echo "  $lbl: pass record missing"; fails=$((fails+1)); }
  rc="$(runsplit "$cur")"; check "$lbl: pass-recorded exit" 0 "$rc"
  contains "$lbl: pass-recorded stdout" "check-commit: $cur passed before (" "$(cat "$tmp/o")"
  [ ! -s "$tmp/e" ] || { echo "  $lbl: pass-recorded wrote to stderr: $(cat "$tmp/e")"; fails=$((fails+1)); }
  # fail
  cur="$(newcommit "log-$RANDOM")"
  set_adapter "$(jq -nc --arg c "exit $EXIT_CHECK_FAILS" '{check: $c}')"
  rc="$(runsplit "$cur")"; check "$lbl: fail exit" 1 "$rc"
  [ ! -s "$tmp/o" ] || { echo "  $lbl: fail stdout: $(cat "$tmp/o")"; fails=$((fails+1)); }
  [ "$(cat "$tmp/e")" = "check-commit: the check failed on $cur" ] || { echo "  $lbl: fail stderr: $(cat "$tmp/e")"; fails=$((fails+1)); }
done
# control: the same failing run with a writable log does log (so the cases above are about the log, not a dead feature)
export AGENT_KIT_CHECK_LOG="$tmp/control.jsonl"; rc="$(runsplit "$cur")"; check "control: fail exit" 1 "$rc"
[ "$(jq -r .result "$tmp/control.jsonl" 2>/dev/null)" = "fail" ] || { echo "  control: no fail row in $tmp/control.jsonl"; fails=$((fails+1)); }
[ "$(id -u)" = 0 ] || chmod "$MODE_RESTORED" "$tmp/rodir"


# --- tree ledger: a pass belongs to the files, not to the commit ------------------------------------------------------------
# After `check` passes, check-commit records a pass in tree mode (check-ledger record --tree); before it runs `check`, it asks
# check-ledger has --tree. A rebase or an amend that keeps the tree needs no second run. The per-sha record and `check_passed` above
# keep working. The run counter lives outside the repo, so the tree stays clean.
cl="$src/kit/bin/checks/check-ledger"
export AGENT_KIT_CHECK_LOG="$tmp/tree-checks.jsonl"
r2="$tmp/repo2"; git init -q -b main "$r2"
git -C "$r2" config user.email t@example.com; git -C "$r2" config user.name t; git -C "$r2" config commit.gpgsign false
echo one >"$r2/f"; git -C "$r2" add f; git -C "$r2" commit -q -m first
git -C "$r2" checkout -q -b topic; echo two >>"$r2/f"; git -C "$r2" commit -q -am topic-work
truns="$tmp/tree-runs"; : >"$truns"
nruns() { wc -l <"$truns" | tr -d ' '; }
tree_has() { ( cd "$r2" && "$cl" has --tree >/dev/null 2>&1 ); echo $?; }
head2() { git -C "$r2" rev-parse HEAD; }
set_adapter "$(jq -nc --arg c "echo run >>$truns; exit $EXIT_CHECK_FAILS" '{check: $c}')"
out="$(run "$(head2)" "$r2")"; rc=$?; check "tree ledger: a failing check" 1 "$rc"
check "tree ledger: the failing check ran" 1 "$(nruns)"
check "tree ledger: a failed check records no pass" 1 "$(tree_has)"
out="$(run "$(head2)" "$r2")"; rc=$?; check "tree ledger: a failing check again" 1 "$rc"
check "tree ledger: it reran" "$WANT_TREE_RUNS_RERAN" "$(nruns)"
set_adapter "$(jq -nc --arg c "echo run >>$truns" '{check: $c}')"
out="$(run "$(head2)" "$r2")"; rc=$?; check "tree ledger: a passing check" 0 "$rc"
check "tree ledger: it ran" "$WANT_TREE_RUNS_PASSING" "$(nruns)"
check "tree ledger: a tree pass is recorded after check passes" 0 "$(tree_has)"
# an amended message: a new sha, the same tree
git -C "$r2" commit -q --amend -m "topic-work, reworded"
sha_amended="$(head2)"
out="$(run "$sha_amended" "$r2")"; rc=$?; check "tree ledger: after an amend" 0 "$rc"
check "tree ledger: the amend kept the pass, check not run" "$WANT_TREE_RUNS_PASSING" "$(nruns)"
contains "tree ledger: says it passed" "passed" "$out"
[ "$(tail -n 1 "$AGENT_KIT_CHECK_LOG" | jq -r .result 2>/dev/null)" = "pass-ledger" ] || { echo "  tree ledger: newest log row is not pass-ledger: $(tail -n 1 "$AGENT_KIT_CHECK_LOG")"; fails=$((fails+1)); }
tail -n 1 "$AGENT_KIT_CHECK_LOG" | jq -e "$LOAD_KEYS_NULL" >/dev/null 2>&1 || { echo "  tree ledger: the pass-ledger row has no null load keys: $(tail -n 1 "$AGENT_KIT_CHECK_LOG")"; fails=$((fails+1)); }
[ "$(tail -n 1 "$AGENT_KIT_CHECK_LOG" | jq -r .sha 2>/dev/null)" = "$sha_amended" ] || { echo "  tree ledger: the log row does not hold the amended sha"; fails=$((fails+1)); }
# a rebase to a new sha with the same tree
GIT_COMMITTER_DATE="2030-01-01T00:00:00" git -C "$r2" rebase -q --force-rebase main
[ "$(head2)" != "$sha_amended" ] || { echo "  precondition: the rebase did not change the sha"; fails=$((fails+1)); }
out="$(run "$(head2)" "$r2")"; rc=$?; check "tree ledger: after a rebase to a new sha" 0 "$rc"
check "tree ledger: the rebase kept the pass, check not run" "$WANT_TREE_RUNS_PASSING" "$(nruns)"
# an unclean tree is still refused first
echo scratch >"$r2/untracked.txt"
out="$(run "$(head2)" "$r2")"; rc=$?; check "tree ledger: an untracked file still refuses" "$EXIT_REFUSED" "$rc"
rm "$r2/untracked.txt"
# a new tree runs the check again
echo three >>"$r2/f"; git -C "$r2" commit -q -am "more work"
out="$(run "$(head2)" "$r2")"; rc=$?; check "tree ledger: a new tree" 0 "$rc"
check "tree ledger: a new tree runs the check" "$WANT_TREE_RUNS_NEW_TREE" "$(nruns)"
# a fail row in the ledger is not a pass
echo four >>"$r2/f"; git -C "$r2" commit -q -am "even more work"
( cd "$r2" && "$cl" record --tree --result fail >/dev/null 2>&1 )
out="$(run "$(head2)" "$r2")"; rc=$?; check "tree ledger: a tree with a fail row" 0 "$rc"
check "tree ledger: a fail row does not skip the check" "$WANT_TREE_RUNS_FAIL_ROW" "$(nruns)"
# a pass older than 7 days does not count
echo five >>"$r2/f"; git -C "$r2" commit -q -am "and more"
out="$(run "$(head2)" "$r2")"; rc=$?; check "tree ledger: record a pass for the tree" 0 "$rc"
check "tree ledger: it ran" "$WANT_TREE_RUNS_RECORD_PASS" "$(nruns)"
git -C "$r2" commit -q --amend -m "and more, reworded"
export AGENT_KIT_LEDGER_NOW=$(( $(date +%s) + OLD_PASS_DAYS * SECONDS_PER_DAY ))
out="$(run "$(head2)" "$r2")"; rc=$?; check "tree ledger: a pass 8 days old" 0 "$rc"
check "tree ledger: an old pass does not skip the check" "$WANT_TREE_RUNS_OLD_PASS" "$(nruns)"
unset AGENT_KIT_LEDGER_NOW

# The same commit needs fresh evidence when an external adapter changes.
same_head="$(head2)"
set_adapter '{"check": "echo ADAPTER-CHANGED; exit 1"}'
out="$(run "$same_head" "$r2")"; rc=$?
check "same SHA with a changed adapter: new check fails" 1 "$rc"
contains "same SHA with a changed adapter: new check ran" "ADAPTER-CHANGED" "$out"

# --- run time and machine load (#286) ----------------------------------------------------------------------------------------
# A row of a run where `check` ran holds ran_s (whole seconds of the command), load_start and load_end (right before and
# right after it) and cpus. Load and CPUs come from fakes; the fake `date +%s` reads $stub/epoch when it exists.
stub="$tmp/stub"; install_load_stub "$stub"
export PATH="$stub:$PATH" AGENT_KIT_LOADAVG_FILE="$stub/load"
export AGENT_KIT_CHECK_LOG="$tmp/load-checks.jsonl"
clog="$AGENT_KIT_CHECK_LOG"
reset_stub() { stub_load_line "$STUB_LOAD_START" >"$stub/load"; echo "$STUB_CPUS" >"$stub/cpus"; rm -f "$stub/epoch"; }
# load_run LABEL CHECK: a new commit, the adapter's check is CHECK; sets rc, $tmp/o and $tmp/e
load_run() {
  cur="$(newcommit "$1")"
  set_adapter "$(jq -nc --arg c "$2" '{check: $c}')"
  rc="$(runsplit "$cur")"
}
now="$(date +%s)"
change="echo '$STUB_LOAD_END 1.00 1.00' >$stub/load; echo $((now + RAN_SECONDS)) >$stub/epoch"
want=".ran_s == $RAN_SECONDS and .load_start == $STUB_LOAD_START and .load_end == $STUB_LOAD_END and .cpus == $STUB_CPUS"

reset_stub; echo "$now" >"$stub/epoch"
load_run load-pass "$change; echo OUT; echo ERR >&2"
check "load: passing check" 0 "$rc"
last_is "load: pass row holds the run time and both loads" ".result == \"pass\" and $want"
[ "$(cat "$tmp/o")" = "OUT
check-commit: $cur passed" ] || { echo "  load: pass stdout: $(cat "$tmp/o")"; fails=$((fails+1)); }
[ "$(cat "$tmp/e")" = ERR ] || { echo "  load: pass stderr: $(cat "$tmp/e")"; fails=$((fails+1)); }

reset_stub; echo "$now" >"$stub/epoch"
load_run load-fail "$change; exit $EXIT_CHECK_FAILS"
check "load: failing check" 1 "$rc"
last_is "load: fail row holds the run time and both loads" ".result == \"fail\" and $want"

reset_stub; echo "$now" >"$stub/epoch"
load_run load-quick true
last_is "load: a check under a second has ran_s 0" '.ran_s == 0'

reset_stub
load_run load-real-clock "sleep $REAL_SLEEP_SECONDS"
last_is "load: ran_s on the real clock counts the sleep" '(.ran_s | type) == "number" and .ran_s >= 1'

reset_stub; echo "$now" >"$stub/epoch"
load_run load-clock-back "echo $((now - CLOCK_BACK_SECONDS)) >$stub/epoch"
check "load: clock moved back, exit" 0 "$rc"
last_is "load: a negative run time is null" "has(\"ran_s\") and .ran_s == null and .load_start == $STUB_LOAD_START and .cpus == $STUB_CPUS"

reset_stub
load_run load-cpus-end "echo $END_CPUS >$stub/cpus"
last_is "load: cpus comes from the end sample" ".cpus == $END_CPUS"
reset_stub
load_run load-cpus-start "echo bad >$stub/cpus"
last_is "load: cpus falls back to the start sample" ".cpus == $STUB_CPUS"

# garbage or unreadable numbers: null, and the check's exit code, stdout and stderr are what they are without logging
# quiet_pass LABEL: rc 0, stdout and stderr exactly the check's own and check-commit's
quiet_pass() {
  check "$1: exit" 0 "$rc"
  [ "$(cat "$tmp/o")" = "OUT
check-commit: $cur passed" ] || { echo "  $1: stdout: $(cat "$tmp/o")"; fails=$((fails+1)); }
  [ "$(cat "$tmp/e")" = ERR ] || { echo "  $1: stderr: $(cat "$tmp/e")"; fails=$((fails+1)); }
}
nonumbers='has("load_start") and .load_start == null and has("load_end") and .load_end == null and has("cpus") and .cpus == null and (.ran_s | type) == "number"'
reset_stub; echo 'garbage' >"$stub/load"; echo 'garbage' >"$stub/cpus"
load_run load-garbage "echo OUT; echo ERR >&2"
quiet_pass "load: garbage numbers"
last_is "load: garbage numbers are null" "$nonumbers"
reset_stub; rm -f "$stub/load"; mkdir "$stub/load"; echo 'garbage' >"$stub/cpus"
load_run load-unreadable "echo OUT; echo ERR >&2"
quiet_pass "load: unreadable load file"
last_is "load: an unreadable load file gives null" "$nonumbers"
rmdir "$stub/load"

# a kit copy whose machine-load is missing, then one whose machine-load fails
cp -R "$src/kit" "$tmp/kit-copy"
ml_copy="$tmp/kit-copy/bin/checks/machine-load"
cc="$tmp/kit-copy/bin/checks/check-commit"
reset_stub; rm -f "$ml_copy"
load_run load-no-sampler "echo OUT; echo ERR >&2"
quiet_pass "load: machine-load missing"
last_is "load: a missing machine-load gives null" "$nonumbers"
printf '#!/usr/bin/env bash\nexit 1\n' >"$ml_copy"; chmod +x "$ml_copy"
load_run load-failing-sampler "echo OUT; echo ERR >&2"
quiet_pass "load: machine-load failing"
last_is "load: a failing machine-load gives null" "$nonumbers"
load_run load-failing-sampler-fail "exit $EXIT_CHECK_FAILS"
check "load: machine-load failing, failing check" 1 "$rc"
[ "$(cat "$tmp/e")" = "check-commit: the check failed on $cur" ] || { echo "  load: failing sampler, fail stderr: $(cat "$tmp/e")"; fails=$((fails+1)); }

exit "$fails"
