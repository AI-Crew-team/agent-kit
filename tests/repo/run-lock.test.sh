#!/usr/bin/env bash
# tests/run.sh runs under the machine-wide check lock (lib.sh check_lock_run, check-lock.pl), so two kit runs, or a kit run
# and a project check, never overlap. Fixture repo and suites are made up; each suite stamps start and end into one file.
# Covered: two runs together do not interleave and the second prints the waited line; a suite that starts check-commit or
# a nested run.sh with the default lock settings does not deadlock on the outer lock; AGENT_KIT_CHECK_LOCK=off takes no
# lock; a lock timeout exits 2 and runs no suite; --record still records after a wait.
source "$(dirname "$0")/../lib/lib.sh"
readonly EXIT_REFUSED=2
readonly TICK=0.1
readonly STATE_TIMEOUT=60
readonly LOCK_TIMEOUT_SECONDS=2
readonly RUN_LIMIT=2 STOP_GRACE=5 HANG_SECONDS=120
readonly TWICE_SECONDS=1 LONGER_SECONDS=3 ALL_THREE=3
readonly FEW_SUITES=45 MANY_SUITES_LIMIT=2760   # 46 suites at 60 seconds each
readonly LOCK_POLL_SECONDS=0.1
readonly GATE_TICKS=600
readonly WAITING_LINE='check lock: waiting for PID'
readonly WAITED_LINE='check lock: waited'
readonly GAVE_UP_LINE='check lock: gave up'
readonly SUITES_PER_RUN=2
readonly TWO_RUNS=2
readonly STAMPS_PER_SUITE=2
readonly HOLD_SECONDS=120
readonly RUN_A=A
readonly RUN_B=B
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"
started_pids=""
cleanup() {
  local p
  for p in $started_pids; do kill -KILL "$p" 2>/dev/null; done
  "$src/kit/bin/stages/scratch-clean" "$tmp" >/dev/null 2>&1
}
trap cleanup EXIT
export HOME="$tmp/home"; mkdir -p "$HOME"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
unset AGENT_KIT_PROJECT AGENT_KIT_CHECK_LOCK AGENT_KIT_CHECK_LOCK_PERL AGENT_KIT_LEDGER_NOW AGENT_KIT_CHECK_LOCK_RUN_LIMIT AGENT_KIT_SUITE_RUN_LIMIT
export AGENT_KIT_CHECK_LOCK_DIR="$tmp/lock"
export AGENT_KIT_CHECK_LOCK_TIMEOUT="$LOCK_TIMEOUT_SECONDS" AGENT_KIT_CHECK_LOCK_POLL="$LOCK_POLL_SECONDS"
export AGENT_KIT_CHECK_LOG="$tmp/state/checks.jsonl"
stamps="$tmp/stamps"; gate="$tmp/gate"
same() { [ "$2" = "$3" ] || { echo "  $1: want [$2], got [$3]"; fails=$((fails+1)); }; }
# wait_match REGEX FILE: until a line of FILE matches; a failure after STATE_TIMEOUT seconds
wait_match() {
  local began=$SECONDS
  while ! /usr/bin/grep -Eq -- "$1" "$2" 2>/dev/null; do
    [ $((SECONDS - began)) -lt "$STATE_TIMEOUT" ] || { echo "  timed out waiting for /$1/ in $2"; fails=$((fails+1)); return 1; }
    sleep "$TICK"
  done
}
mkrepo() {   # mkrepo NAME: a fixture with the runner, the lock code and the ledger tool, one commit
  repo="$tmp/$1"; git init -q -b main "$repo"
  git -C "$repo" config user.email t@example.com; git -C "$repo" config user.name t; git -C "$repo" config commit.gpgsign false
  mkdir -p "$repo/tests" "$repo/kit/bin"
  cp "$src/tests/run.sh" "$repo/tests/"
  mkdir -p "$repo/kit/bin/checks"; cp "$src/kit/bin/lib.sh" "$repo/kit/bin/"; cp "$src/kit/bin/checks/check-lock.pl" "$src/kit/bin/checks/check-ledger" "$repo/kit/bin/checks/"
}
commit_all() { git -C "$repo" add -A; git -C "$repo" commit -qm c; }
# a slow suite: stamps start, waits for the gate file, stamps end; the run id comes from TESTRUN
slow_suite() {
  printf '#!/usr/bin/env bash\necho "start $TESTRUN" >>%s\nn=0; while [ ! -e %s ] && [ $n -lt %s ]; do sleep %s; n=$((n+1)); done\necho "end $TESTRUN" >>%s\n' "$stamps" "$gate" "$GATE_TICKS" "$TICK" "$stamps" >"$repo/tests/$1.test.sh"
}

# --- two full runs together: no overlap, both pass, the second waits ------------------------------------------------
mkrepo two; slow_suite a; slow_suite b; commit_all
rm -f "$stamps" "$gate"
( cd "$repo" && AGENT_KIT_CHECK_LOCK_TIMEOUT=$STATE_TIMEOUT TESTRUN=$RUN_A tests/run.sh >"$tmp/a.out" 2>"$tmp/a.err"; echo $? >"$tmp/a.rc" ) & started_pids="$started_pids $!"; pa=$!
wait_match "^start $RUN_A$" "$stamps"
( cd "$repo" && AGENT_KIT_CHECK_LOCK_TIMEOUT=$STATE_TIMEOUT TESTRUN=$RUN_B tests/run.sh >"$tmp/b.out" 2>"$tmp/b.err"; echo $? >"$tmp/b.rc" ) & started_pids="$started_pids $!"; pb=$!
wait_match "$WAITING_LINE" "$tmp/b.err"
touch "$gate"
wait "$pa" "$pb"
same "run A exit" 0 "$(cat "$tmp/a.rc" 2>/dev/null)"; same "run B exit" 0 "$(cat "$tmp/b.rc" 2>/dev/null)"
same "every suite stamped twice" $((TWO_RUNS * STAMPS_PER_SUITE * SUITES_PER_RUN)) "$(wc -l <"$stamps" | tr -d ' ')"
# one block per run: the run id changes once down the stamp file
same "the runs do not interleave" 1 "$(awk '$2 != prev && NR > 1 {n++} {prev = $2} END {print n + 0}' "$stamps")"
contains "the second run says it waited" "$WAITED_LINE" "$(cat "$tmp/b.err")"
lacks "the first run did not wait" "$WAITING_LINE" "$(cat "$tmp/a.err")"
contains "results still print" "pass tests/a.test.sh" "$(cat "$tmp/b.out")"

# --- inside a run: check-commit and a nested run.sh with the default lock settings do not wait on the outer lock ----------
# the project the nested check-commit verifies: its own repo and adapter
cc="$tmp/ccrepo"; git init -q -b main "$cc"
git -C "$cc" config user.email t@example.com; git -C "$cc" config user.name t; git -C "$cc" config commit.gpgsign false
echo x >"$cc/f"; git -C "$cc" add f; git -C "$cc" commit -qm first
jq -nc '{check: "true", test_paths: ["tests/**"]}' >"$tmp/adapter.json"
# a nested run.sh over a fixture of its own
mkrepo nested; printf '#!/usr/bin/env bash\nexit 0\n' >"$repo/tests/leaf.test.sh"; commit_all; nested="$repo"
mkrepo outer
printf '#!/usr/bin/env bash\ncd %s && AGENT_KIT_PROJECT=%s %s/kit/bin/checks/check-commit "$(git rev-parse HEAD)" >%s/cc.out 2>&1\necho $? >%s/cc.rc\n' "$cc" "$tmp/adapter.json" "$src" "$tmp" "$tmp" >"$repo/tests/cc.test.sh"
printf '#!/usr/bin/env bash\ncd %s && tests/run.sh >%s/nested.out 2>&1\necho $? >%s/nested.rc\n' "$nested" "$tmp" "$tmp" >"$repo/tests/nest.test.sh"
commit_all
rm -f "$tmp/cc.rc" "$tmp/nested.rc"
out="$(cd "$repo" && tests/run.sh 2>&1)"; rc=$?
check "inside a run: exit" 0 "$rc"
same "inside a run: check-commit exit" 0 "$(cat "$tmp/cc.rc" 2>/dev/null)"
same "inside a run: nested run.sh exit" 0 "$(cat "$tmp/nested.rc" 2>/dev/null)"
lacks "inside a run: no waiting line from the nested calls" "$WAITING_LINE" "$out$(cat "$tmp/cc.out" "$tmp/nested.out" 2>/dev/null)"

# --- each suite gets a lock folder of its own, not the outer one and not another suite's -------------------------------
mkrepo own
printf '#!/usr/bin/env bash\necho "$AGENT_KIT_CHECK_LOCK_DIR" >%s/dir-a\n' "$tmp" >"$repo/tests/a.test.sh"
printf '#!/usr/bin/env bash\necho "$AGENT_KIT_CHECK_LOCK_DIR" >%s/dir-b\n' "$tmp" >"$repo/tests/b.test.sh"
commit_all
( cd "$repo" && tests/run.sh >/dev/null 2>&1 )
dir_a="$(cat "$tmp/dir-a" 2>/dev/null)"; dir_b="$(cat "$tmp/dir-b" 2>/dev/null)"
[ -n "$dir_a" ] && [ -n "$dir_b" ] || { echo "  own folders: a suite saw no lock folder"; fails=$((fails+1)); }
[ "$dir_a" != "$dir_b" ] || { echo "  own folders: two suites share $dir_a"; fails=$((fails+1)); }
[ "$dir_a" != "$AGENT_KIT_CHECK_LOCK_DIR" ] || { echo "  own folders: a suite got the outer lock folder"; fails=$((fails+1)); }

# --- the limit on running time: more suites get a longer one, a few keep the check's -----------------------------------------
mkrepo limits
printf '#!/usr/bin/env bash\necho "${AGENT_KIT_CHECK_LOCK_RUN_LIMIT:-default}" >%s/limit\n' "$tmp" >"$repo/tests/a.test.sh"
n=1; while [ "$n" -lt "$FEW_SUITES" ]; do printf '#!/usr/bin/env bash\n' >"$repo/tests/b$n.test.sh"; n=$((n+1)); done; commit_all
( cd "$repo" && tests/run.sh >/dev/null 2>&1 )
same "run limit: $FEW_SUITES suites" default "$(cat "$tmp/limit" 2>/dev/null)"
printf '#!/usr/bin/env bash\n' >"$repo/tests/c.test.sh"; commit_all
( cd "$repo" && tests/run.sh >/dev/null 2>&1 )
same "run limit: one suite more" "$MANY_SUITES_LIMIT" "$(cat "$tmp/limit" 2>/dev/null)"
( cd "$repo" && AGENT_KIT_CHECK_LOCK_RUN_LIMIT="$HANG_SECONDS" tests/run.sh >/dev/null 2>&1 )
same "run limit: the caller's value wins" "$HANG_SECONDS" "$(cat "$tmp/limit" 2>/dev/null)"
mkrepo hung
# a suite that hangs: the run is stopped, the suite too, and no result line or row says it passed
printf '#!/usr/bin/env bash\necho $$ >%s/hung.pid\nsleep %s\n' "$tmp" "$HANG_SECONDS" >"$repo/tests/a.test.sh"; commit_all
out="$(cd "$repo" && AGENT_KIT_CHECK_LOCK_RUN_LIMIT="$RUN_LIMIT" AGENT_KIT_CHECK_LOCK_STOP_GRACE="$STOP_GRACE" tests/run.sh --record 2>&1)"; rc=$?
check "a hung suite: exit" "$EXIT_REFUSED" "$rc"; contains "a hung suite: says why" "stopped after" "$out"
lacks "a hung suite: no pass" "pass tests/" "$out"
! kill -0 "$(cat "$tmp/hung.pid")" 2>/dev/null || { echo "  a hung suite still runs after its run was stopped"; fails=$((fails+1)); }
same "a hung suite: no row in the ledger" "" "$(cd "$repo" && kit/bin/checks/check-ledger list)"

# --- one suite that hangs is stopped alone, with what it started: a fail with its reason, and the others go on ----------------
mkrepo alone
printf '#!/usr/bin/env bash\nsleep %s & echo $! >%s/alone.pids\necho $$ >>%s/alone.pids\nwait\n' "$HANG_SECONDS" "$tmp" "$tmp" >"$repo/tests/a.test.sh"
printf '#!/usr/bin/env bash\nexit 0\n' >"$repo/tests/b.test.sh"; commit_all
out="$(cd "$repo" && AGENT_KIT_SUITE_JOBS=1 AGENT_KIT_SUITE_RUN_LIMIT="$RUN_LIMIT" AGENT_KIT_CHECK_LOCK_STOP_GRACE="$STOP_GRACE" tests/run.sh --record 2>&1)"; rc=$?
check "one hung suite: exit" 1 "$rc"
contains "one hung suite: it fails" "FAIL tests/a.test.sh" "$out"; contains "one hung suite: the next one runs" "pass tests/b.test.sh" "$out"
contains "one hung suite: the reason" "stopped at the limit of one suite, ${RUN_LIMIT}s (AGENT_KIT_SUITE_RUN_LIMIT)" "$out"
same "one hung suite: the ledger" "tests/a.test.sh fail tests/b.test.sh pass" "$(cd "$repo" && kit/bin/checks/check-ledger list | awk -F'\t' '{ print $1 " " $3 }' | sort | xargs)"
for p in $(cat "$tmp/alone.pids"); do
  ! kill -0 "$p" 2>/dev/null || { echo "  one hung suite: process $p of it still runs"; kill -KILL "$p"; fails=$((fails+1)); }
done
# a suite named twice (a folder and a file in it) runs twice at once: neither start is in the way of the other
mkrepo twice
printf '#!/usr/bin/env bash\nsleep %s\n' "$TWICE_SECONDS" >"$repo/tests/b.test.sh"
printf '#!/usr/bin/env bash\nsleep %s\n' "$LONGER_SECONDS" >"$repo/tests/c.test.sh"; commit_all   # results are recorded while it runs
out="$(cd "$repo" && AGENT_KIT_SUITE_JOBS="$ALL_THREE" tests/run.sh --record tests/b.test.sh tests/b.test.sh tests/c.test.sh 2>&1)"; rc=$?
check "a suite named twice: exit" 0 "$rc"
same "a suite named twice: no fail in the ledger" "" "$(cd "$repo" && kit/bin/checks/check-ledger list | awk -F'\t' '$3 != "pass"')"
( cd "$repo" && AGENT_KIT_SUITE_RUN_LIMIT=soon tests/run.sh tests/b.test.sh >/dev/null 2>&1 ); check "a suite limit that is no number" "$EXIT_REFUSED" "$?"

# --- AGENT_KIT_CHECK_LOCK=off takes no lock ----------------------------------------------------------------------------
mkrepo off; printf '#!/usr/bin/env bash\nexit 0\n' >"$repo/tests/ok.test.sh"; commit_all
rm -rf "$AGENT_KIT_CHECK_LOCK_DIR"
out="$(cd "$repo" && AGENT_KIT_CHECK_LOCK=off tests/run.sh 2>&1)"; rc=$?
check "lock off: exit" 0 "$rc"; contains "lock off: suites run" "pass tests/ok.test.sh" "$out"
[ ! -e "$AGENT_KIT_CHECK_LOCK_DIR/lock" ] || { echo "  lock off: a lock file was made"; fails=$((fails+1)); }

# --- a lock timeout exits 2 and runs no suite -------------------------------------------------------------------------
rm -f "$tmp/ran"
printf '#!/usr/bin/env bash\ntouch %s/ran\n' "$tmp" >"$repo/tests/marker.test.sh"; commit_all
lockfile="$AGENT_KIT_CHECK_LOCK_DIR/lock"; mkdir -p "$AGENT_KIT_CHECK_LOCK_DIR"
perl -e 'use Fcntl ":flock"; open(my $f, ">>", $ARGV[0]) or die; flock($f, LOCK_EX) or die; $| = 1; print "ready\n"; sleep $ARGV[1]' "$lockfile" "$HOLD_SECONDS" >"$tmp/holder.out" 2>&1 &
holder=$!; started_pids="$started_pids $holder"
wait_match '^ready$' "$tmp/holder.out"
out="$(cd "$repo" && tests/run.sh 2>&1)"; rc=$?
check "lock timeout: exit" "$EXIT_REFUSED" "$rc"; contains "lock timeout: says why" "$GAVE_UP_LINE" "$out"
[ ! -e "$tmp/ran" ] || { echo "  lock timeout: a suite ran"; fails=$((fails+1)); }
kill -KILL "$holder" 2>/dev/null; wait "$holder" 2>/dev/null

# --- --record after a wait records at the HEAD the run ran on ---------------------------------------------------------
mkrepo rec; slow_suite a; commit_all
rm -f "$stamps" "$gate"
perl -e 'use Fcntl ":flock"; open(my $f, ">>", $ARGV[0]) or die; flock($f, LOCK_EX) or die; $| = 1; print "ready\n"; sleep $ARGV[1]' "$lockfile" "$HOLD_SECONDS" >"$tmp/holder2.out" 2>&1 &
holder=$!; started_pids="$started_pids $holder"
wait_match '^ready$' "$tmp/holder2.out"
( cd "$repo" && AGENT_KIT_CHECK_LOCK_TIMEOUT=$STATE_TIMEOUT TESTRUN=$RUN_A tests/run.sh --record >"$tmp/r.out" 2>"$tmp/r.err"; echo $? >"$tmp/r.rc" ) & rp=$!; started_pids="$started_pids $rp"
wait_match "$WAITING_LINE" "$tmp/r.err"
touch "$gate"; kill -KILL "$holder" 2>/dev/null; wait "$holder" 2>/dev/null
wait "$rp"
same "--record after a wait: exit" 0 "$(cat "$tmp/r.rc" 2>/dev/null)"
contains "--record after a wait: recorded" "run.sh: recorded 1 passed suite" "$(cat "$tmp/r.out")"
same "--record after a wait: nothing missing" "" "$(cd "$repo" && kit/bin/checks/check-ledger missing tests/a.test.sh 2>/dev/null)"

exit "$fails"
