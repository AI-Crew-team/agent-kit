#!/usr/bin/env bash
# One full check at a time: check-commit and test-first --red run the adapter's `check` under a machine-wide kernel
# file lock (flock, taken by check-lock.pl). The lock file is $AGENT_KIT_CHECK_LOCK_DIR/lock; the kernel frees it when
# no process holds the file open, so these tests kill holders with kill -KILL and expect no stale state.
# Turns: every runner holds a ticket in $AGENT_KIT_CHECK_LOCK_DIR/lock.queue while it waits, oldest first.
# STRESS_LOCK_OFF=1 runs the stress case without the lock, to show that it can fail (it must then report overlaps).
source "$(dirname "$0")/../lib/lib.sh"
# shellcheck source=../lib/load-stub.sh
source "$(dirname "$0")/../lib/load-stub.sh"
readonly LOAD_AFTER_WAIT=4.25
readonly WAIT_CLOCK_JUMP=1000
readonly RAN_SECONDS=7
readonly CALLER_V=caller-v
readonly CALLER_SAMPLER=caller-sampler
readonly EXIT_REFUSED=2
readonly EXIT_RUNNER_TIMEOUT=75
readonly EXIT_SIGKILL=137
readonly SEVEN=7
readonly LOCK_TIMEOUT_SECONDS=1
readonly LOCK_POLL_SECONDS=0.2
readonly STRESS_POLL_SECONDS=0.05
readonly GATE_TICKS=1200
readonly LONG_HOLD_SECONDS=60
readonly HOLDER_TIMEOUT=5
readonly STAMP_LINES=4
readonly SHORT_RUN_TIMEOUT=20
readonly RUN_TIMEOUT=60
readonly STATE_TIMEOUT=120
readonly WAITING_LINE='check lock: waiting for PID'
readonly PID_LINE='^[0-9]+$'
readonly TICK=0.1
readonly TICKS_PER_SECOND=10
readonly WAIT_COUNT_ARGS=2
readonly OBSERVE_SECONDS=1.5
readonly TAKE_OVER_LIMIT_SECONDS=3
readonly STAMPS_PER_RUN=2
readonly THREE_RUNS=3
readonly STRESS_REPOS=8 STRESS_ROUNDS=3 STRESS_KILL_ROUND=2 STRESS_SLEEP=0.15 STRESS_LIMIT=90
readonly OLD_HOLDER_RECORD="1\n1\nthe epoch\n"
readonly WAITERS_OF_THREE=2
readonly EXIT_RUNNER_ERROR=70
readonly LEFTOVER_SECONDS=60
readonly LEFTOVER_LIMIT_SECONDS=20
# turns: a waiter with a slow poll loses against faster ones unless the order of arrival decides
readonly SLOW_WAITER_POLL=2 MIDDLE_WAITER_POLL=1 FAST_WAITER_POLL=0.05
readonly NEWCOMERS=3
# sorts before the ticket of any real runner, however wide the time in its name is padded
readonly OLDEST_TICKET=000000000000000000000000-1
readonly STALE_TICKET_AGE=120
readonly FRESH_TICKET_AGE=30
readonly FIRST_INHERITED_FD=3
readonly LAST_INHERITED_FD=254
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"
started_pids=""
cleanup() {
  local p
  for p in $started_pids; do kill -KILL "$p" 2>/dev/null; done
  "$src/kit/bin/stages/scratch-clean" "$tmp" >/dev/null 2>&1
}
trap cleanup EXIT
export HOME="$tmp/home"; mkdir -p "$HOME"
# fake load and CPUs for the run time and load keys of the logs (#286); the clock is real unless $stub/epoch exists
stub="$tmp/stub"; install_load_stub "$stub"
export PATH="$stub:$PATH" AGENT_KIT_LOADAVG_FILE="$stub/load"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
unset AGENT_KIT_PROJECT AGENT_KIT_CHECK_LOG AGENT_KIT_CHECK_LOCK AGENT_KIT_CHECK_LOCK_TIMEOUT AGENT_KIT_CHECK_LOCK_PERL
export AGENT_KIT_CHECK_LOCK_DIR="$tmp/lock"
export AGENT_KIT_CHECK_LOCK_POLL="$LOCK_POLL_SECONDS"
export AGENT_KIT_CHECK_LOG="$tmp/state/checks.jsonl"
cc="$src/kit/bin/checks/check-commit"
tf="$src/kit/bin/gates/test-first"
runner="$src/kit/bin/checks/check-lock.pl"
lockfile="$AGENT_KIT_CHECK_LOCK_DIR/lock"
if [ -x /usr/bin/perl ]; then perl_bin=/usr/bin/perl; else perl_bin="$(command -v perl)"; fi
stamps="$tmp/stamps"
adapter="$tmp/adapter.json"
gate="$tmp/gate"
# slow_check holds the lock until the test creates $gate (it gives up after GATE_TICKS ticks); the test decides when it ends
slow_check="echo start \$(basename \"\$PWD\") >>$stamps; n=0; while [ ! -e $gate ] && [ \$n -lt $GATE_TICKS ]; do sleep $TICK; n=\$((n+1)); done; echo end \$(basename \"\$PWD\") >>$stamps"
jq -nc --arg c "$slow_check" '{check: $c, test_paths: ["tests/**"]}' >"$adapter"
export AGENT_KIT_PROJECT="$adapter"

mkrepo() {   # mkrepo NAME: a repo with one commit on main
  local r="$tmp/$1"
  git init -q -b main "$r"
  git -C "$r" config user.email t@example.com; git -C "$r" config user.name t; git -C "$r" config commit.gpgsign false
  echo one >"$r/f"; git -C "$r" add f; git -C "$r" commit -q -m first
}
sha() { git -C "$tmp/$1" rev-parse HEAD; }
newcommit() { echo "$2" >>"$tmp/$1/f"; git -C "$tmp/$1" commit -q -am "$2"; }
last_waited() { tail -n 1 "$AGENT_KIT_CHECK_LOG" | jq -r '.waited_s'; }
# row_is LABEL FILE JQ-EXPR: must be true for the newest row of FILE
row_is() {
  tail -n 1 "$2" | jq -e "$3" >/dev/null 2>&1 || { echo "  $1: newest row fails '$3': $(tail -n 1 "$2")"; fails=$((fails+1)); }
}
# interleaved FILE: how many times two equal first words follow each other (start start, end end)
interleaved() { awk '$1 == prev {n++} {prev = $1} END {print n + 0}' "$1"; }
# hold_lock SECONDS: a runner holds the lock for a child that sleeps SECONDS; sets holder_runner and holder_child
hold_lock() {
  : >"$tmp/holder.child"
  "$perl_bin" "$runner" "$lockfile" "$HOLDER_TIMEOUT" "$TICK" "$tmp/hold.status" -- sh -c "echo \$\$ >$tmp/holder.child; exec sleep $1" >/dev/null 2>&1 &
  holder_runner=$!
  wait_count 1 "$PID_LINE" "$tmp/holder.child"
  holder_child="$(cat "$tmp/holder.child")"
  started_pids="$started_pids $holder_runner $holder_child"
}
free_holder() { kill -KILL "$holder_runner" "$holder_child" 2>/dev/null; wait "$holder_runner" 2>/dev/null; true; }
wait_gone() {   # wait_gone PID: until the process is gone, or STATE_TIMEOUT seconds
  local i=0
  while kill -0 "$1" 2>/dev/null && [ "$i" -lt $((STATE_TIMEOUT * TICKS_PER_SECOND)) ]; do sleep "$TICK"; i=$((i+1)); done
}
# wait_count N REGEX FILE...: until at least N of the files have a line matching REGEX; a failure after STATE_TIMEOUT seconds
wait_count() {
  local need="$1" re="$2" f n began=$SECONDS
  shift "$WAIT_COUNT_ARGS"
  while :; do
    n=0; for f in "$@"; do /usr/bin/grep -Eq -- "$re" "$f" 2>/dev/null && n=$((n+1)); done
    [ "$n" -ge "$need" ] && return 0
    [ $((SECONDS - began)) -lt "$STATE_TIMEOUT" ] || { echo "  timed out waiting for $need of ($*) to match: $re"; fails=$((fails+1)); return 1; }
    sleep "$TICK"
  done
}

stress() {
  local stress_stamps bad_rc expected overlaps n round
  stress_stamps="$tmp/stress-stamps"
  jq -nc --arg c "echo start >>$stress_stamps; sleep $STRESS_SLEEP; echo end >>$stress_stamps" '{check: $c, test_paths: ["tests/**"]}' >"$adapter"
  n=1; while [ "$n" -le "$STRESS_REPOS" ]; do mkrepo "s$n"; n=$((n+1)); done
  : >"$stress_stamps"
  round=1
  while [ "$round" -le "$STRESS_ROUNDS" ]; do
    if [ "$round" -eq "$STRESS_KILL_ROUND" ]; then hold_lock "$LONG_HOLD_SECONDS"; fi
    n=1; while [ "$n" -le "$STRESS_REPOS" ]; do
      newcommit "s$n" "round $round"
      ( cd "$tmp/s$n" && env AGENT_KIT_CHECK_LOCK_POLL="$STRESS_POLL_SECONDS" ${STRESS_LOCK_OFF:+AGENT_KIT_CHECK_LOCK=off} timeout "$STRESS_LIMIT" "$cc" "$(sha "s$n")" >"$tmp/s$n.out.$round" 2>&1; echo $? >"$tmp/s$n.rc.$round" ) &
      n=$((n+1))
    done
    if [ "$round" -eq "$STRESS_KILL_ROUND" ]; then
      # kill the holder once a waiter is waiting for it (with the lock off nobody waits)
      [ -n "${STRESS_LOCK_OFF:-}" ] || wait_count 1 "$WAITING_LINE" "$tmp"/s*.out."$round"
      kill -KILL "$holder_runner" "$holder_child"
    fi
    wait
    round=$((round+1))
  done
  bad_rc="$(cat "$tmp"/s*.rc.* | /usr/bin/grep -vc '^0$')"
  check "stress: every run passed" 0 "$bad_rc"
  expected=$((STRESS_REPOS * STRESS_ROUNDS * STAMPS_PER_RUN))
  [ "$(wc -l <"$stress_stamps" | tr -d ' ')" = "$expected" ] || { echo "  stress: expected $expected stamp lines, got $(wc -l <"$stress_stamps" | tr -d ' ')"; fails=$((fails+1)); }
  overlaps="$(interleaved "$stress_stamps")"
  [ "$overlaps" -eq 0 ] || { echo "  stress: $overlaps overlaps (two starts or two ends in a row)"; fails=$((fails+1)); }
}

mkrepo a; mkrepo b; mkrepo c3

# --- two runs together do not overlap, both pass, the second waits ------------------------------------------------
( cd "$tmp/a" && "$cc" "$(sha a)" >"$tmp/a.out" 2>&1; echo $? >"$tmp/a.rc" ) &
pa=$!
wait_count 1 '^start a$' "$stamps"
: >"$tmp/b.out"
( cd "$tmp/b" && "$cc" "$(sha b)" >"$tmp/b.out" 2>&1; echo $? >"$tmp/b.rc" ) &
pb=$!
wait_count 1 "$WAITING_LINE" "$tmp/b.out"
: >"$gate"
wait "$pa" "$pb"
check "run a passes" 0 "$(cat "$tmp/a.rc")"
check "run b passes" 0 "$(cat "$tmp/b.rc")"
check "four stamps" "$STAMP_LINES" "$(wc -l <"$stamps" | tr -d ' ')"
check "two runs do not interleave" 0 "$(interleaved "$stamps")"
s1="$(sed -n 1p "$stamps")"
waiter="b"; [ "${s1#start }" = "b" ] && waiter="a"
contains "the waiter says how long it waited" "check lock: waited" "$(cat "$tmp/$waiter.out")"
lacks "the first run does not say it waited" "check lock: waited" "$(cat "$tmp/${s1#start }.out")"
[ "$(jq -r 'select(.waited_s > 0) | .repo' "$AGENT_KIT_CHECK_LOG" | wc -l | tr -d ' ')" = 1 ] || { echo "  expected exactly one row with waited_s above 0"; fails=$((fails+1)); }
[ "$(jq -r 'select(.waited_s == 0) | .repo' "$AGENT_KIT_CHECK_LOG" | wc -l | tr -d ' ')" = 1 ] || { echo "  expected exactly one row with waited_s 0"; fails=$((fails+1)); }

# --- three runs together ----------------------------------------------------------------------------------------------
newcommit a two; newcommit b two; newcommit c3 two
: >"$stamps"; : >"$AGENT_KIT_CHECK_LOG"; rm -f "$gate"
for r in a b c3; do : >"$tmp/$r.out"; done
for r in a b c3; do
  ( cd "$tmp/$r" && "$cc" "$(sha "$r")" >"$tmp/$r.out" 2>&1; echo $? >"$tmp/$r.rc" ) &
done
wait_count "$WAITERS_OF_THREE" "$WAITING_LINE" "$tmp/a.out" "$tmp/b.out" "$tmp/c3.out"
: >"$gate"
wait
for r in a b c3; do check "three runs: $r passes" 0 "$(cat "$tmp/$r.rc")"; done
check "three runs do not interleave" 0 "$(interleaved "$stamps")"
check "three runs: six stamps" $((THREE_RUNS * STAMPS_PER_RUN)) "$(wc -l <"$stamps" | tr -d ' ')"
check "three runs: rows with waited_s above 0" "$WAITERS_OF_THREE" "$(jq -r 'select(.waited_s > 0) | .repo' "$AGENT_KIT_CHECK_LOG" | wc -l | tr -d ' ')"
check "three runs: waiters that print the waited line" "$WAITERS_OF_THREE" "$(/usr/bin/grep -l 'check lock: waited' "$tmp/a.out" "$tmp/b.out" "$tmp/c3.out" | wc -l | tr -d ' ')"

# --- a recorded pass never waits, even while the lock is held ----------------------------------------------------------
hold_lock "$LONG_HOLD_SECONDS"
out="$( cd "$tmp/a" && "$cc" "$(sha a)" 2>&1 )"; rc=$?
check "recorded pass while locked" 0 "$rc"
contains "recorded pass" "passed before" "$out"
lacks "recorded pass does not wait" "check lock" "$out"
check "recorded pass logs waited_s 0" 0 "$(last_waited)"

# --- a tree pass in the ledger never waits -----------------------------------------------------------------------------------
git -C "$tmp/a" commit -q --amend -m "two, reworded"
out="$( cd "$tmp/a" && timeout "$SHORT_RUN_TIMEOUT" "$cc" "$(sha a)" 2>&1 )"; rc=$?
check "ledger pass while locked" 0 "$rc"
lacks "ledger pass does not wait" "check lock: waited" "$out"

# --- a lock held by a live process times out: exit 2, holder named, waited seconds logged --------------------------------------
echo three >>"$tmp/b/f"; git -C "$tmp/b" commit -q -am third
: >"$stamps"
out="$( cd "$tmp/b" && AGENT_KIT_CHECK_LOCK_TIMEOUT="$LOCK_TIMEOUT_SECONDS" "$cc" "$(sha b)" 2>&1 )"; rc=$?
check "timeout" "$EXIT_REFUSED" "$rc"
contains "timeout names the holder pid" "$holder_runner" "$out"
contains "timeout says how long it waited" "gave up after" "$out"
row_is "lock timeout row: the load keys are null" "$AGENT_KIT_CHECK_LOG" "$LOAD_KEYS_NULL"
[ "$(jq -r '.result' <"$AGENT_KIT_CHECK_LOG" | tail -n 1)" = refused ] || { echo "  timeout not logged as refused"; fails=$((fails+1)); }
[ "$(last_waited)" -ge "$LOCK_TIMEOUT_SECONDS" ] || { echo "  timeout row logged waited_s $(last_waited), expected at least $LOCK_TIMEOUT_SECONDS"; fails=$((fails+1)); }
[ ! -s "$stamps" ] || { echo "  the check ran after a lock timeout"; fails=$((fails+1)); }

# --- off skips the lock ---------------------------------------------------------------------------------------------------------
out="$( cd "$tmp/b" && AGENT_KIT_CHECK_LOCK=off "$cc" "$(sha b)" 2>&1 )"; rc=$?
check "off while locked" 0 "$rc"
lacks "off: no waiting" "check lock" "$out"
row_is "off: the run is sampled too" "$AGENT_KIT_CHECK_LOG" "($LOAD_KEYS_NUMBERS) and .load_start == $STUB_LOAD_START and .cpus == $STUB_CPUS"
free_holder

# --- the holder and its check killed with kill -KILL: the next waiter takes the lock within a few polls, no grace period -------------
newcommit b four
: >"$stamps"
hold_lock "$LONG_HOLD_SECONDS"
jq -nc --arg c "date +%s >>$stamps" '{check: $c, test_paths: ["tests/**"]}' >"$adapter"
: >"$tmp/b.out"
( cd "$tmp/b" && timeout "$RUN_TIMEOUT" "$cc" "$(sha b)" >"$tmp/b.out" 2>&1; echo $? >"$tmp/b.rc" ) &
pb=$!
wait_count 1 "$WAITING_LINE" "$tmp/b.out"
[ ! -s "$stamps" ] || { echo "  the waiter ran its check while the holder was alive"; fails=$((fails+1)); }
killed_at="$(date +%s)"
kill -KILL "$holder_runner" "$holder_child"
wait "$pb"
check "waiter after kill -KILL passes" 0 "$(cat "$tmp/b.rc")"
took=$(( $(cat "$stamps") - killed_at ))
[ "$took" -le "$TAKE_OVER_LIMIT_SECONDS" ] || { echo "  the waiter took ${took}s to get a lock its holder lost to kill -KILL"; fails=$((fails+1)); }
contains "waiter after kill -KILL says it waited" "check lock: waited" "$(cat "$tmp/b.out")"

# --- only the runner killed with kill -KILL, its check child still runs: a waiter does not start until the child ends -------------------
newcommit b five
: >"$stamps"
hold_lock "$LONG_HOLD_SECONDS"
: >"$tmp/b.out"
( cd "$tmp/b" && timeout "$RUN_TIMEOUT" "$cc" "$(sha b)" >"$tmp/b.out" 2>&1; echo $? >"$tmp/b.rc" ) &
pb=$!
wait_count 1 "$WAITING_LINE" "$tmp/b.out"
kill -KILL "$holder_runner"; wait "$holder_runner" 2>/dev/null
# a negative needs a window: the waiter polls every LOCK_POLL_SECONDS, so it must stay out for several polls
sleep "$OBSERVE_SECONDS"
kill -0 "$holder_child" 2>/dev/null || { echo "  the check child ended before the observation window; the test proves nothing"; fails=$((fails+1)); }
[ ! -s "$stamps" ] || { echo "  the waiter started its check while the orphaned check child still ran"; fails=$((fails+1)); }
kill -KILL "$holder_child"
wait_gone "$holder_child"
wait "$pb"
check "waiter after the child ends passes" 0 "$(cat "$tmp/b.rc")"
[ -s "$stamps" ] || { echo "  the waiter never ran its check after the child ended"; fails=$((fails+1)); }

# --- the runner passes the check's exit status through and frees the lock ------------------------------------------------------------
"$perl_bin" "$runner" "$lockfile" "$HOLDER_TIMEOUT" "$TICK" "$tmp/s.status" -- sh -c "exit $SEVEN" >/dev/null 2>&1; rc=$?
check "runner passes the exit status" "$SEVEN" "$rc"
contains "runner says it ran" "ran" "$(cat "$tmp/s.status")"
"$perl_bin" "$runner" "$lockfile" "$HOLDER_TIMEOUT" "$TICK" "$tmp/s.status" -- sh -c 'kill -KILL $$' >/dev/null 2>&1; rc=$?
check "a check killed by a signal maps to 128 plus the signal" "$EXIT_SIGKILL" "$rc"
jq -nc '{check: "exit 1", test_paths: ["tests/**"]}' >"$adapter"
newcommit b six
out="$( cd "$tmp/b" && timeout "$SHORT_RUN_TIMEOUT" "$cc" "$(sha b)" 2>&1 )"; rc=$?
check "a failing check passes exit 1 through" 1 "$rc"
lacks "a failing check does not wait on a free lock" "check lock: waited" "$out"
"$perl_bin" "$runner" "$lockfile" "$LOCK_TIMEOUT_SECONDS" "$TICK" "$tmp/s.status" -- true >/dev/null 2>&1; rc=$?
check "the lock is free after a failing check" 0 "$rc"
hold_lock "$LONG_HOLD_SECONDS"
"$perl_bin" "$runner" "$lockfile" "$LOCK_TIMEOUT_SECONDS" "$TICK" "$tmp/s.status" -- true >/dev/null 2>&1; rc=$?
check "the runner's timeout exit code" "$EXIT_RUNNER_TIMEOUT" "$rc"
contains "the runner's timeout marker" "timeout" "$(cat "$tmp/s.status")"
free_holder
jq -nc --arg c "$slow_check" '{check: $c, test_paths: ["tests/**"]}' >"$adapter"

# --- Perl missing, or the lock file not openable: exit 2 and the check did not run --------------------------------------------------------
newcommit b seven
: >"$stamps"
out="$( cd "$tmp/b" && AGENT_KIT_CHECK_LOCK_PERL="$tmp/no-such-perl" "$cc" "$(sha b)" 2>&1 )"; rc=$?
check "Perl missing" "$EXIT_REFUSED" "$rc"
contains "Perl missing says how to turn the lock off" "AGENT_KIT_CHECK_LOCK=off" "$out"
[ ! -s "$stamps" ] || { echo "  the check ran without Perl"; fails=$((fails+1)); }
[ "$(jq -r '.reason' <"$AGENT_KIT_CHECK_LOG" | tail -n 1)" = lock-error ] || { echo "  Perl missing not logged as lock-error"; fails=$((fails+1)); }
row_is "lock error row: the load keys are null" "$AGENT_KIT_CHECK_LOG" "$LOAD_KEYS_NULL"
echo plain >"$tmp/not-a-folder"
out="$( cd "$tmp/b" && AGENT_KIT_CHECK_LOCK_DIR="$tmp/not-a-folder" "$cc" "$(sha b)" 2>&1 )"; rc=$?
check "lock file not openable" "$EXIT_REFUSED" "$rc"
contains "unopenable lock says how to turn the lock off" "AGENT_KIT_CHECK_LOCK=off" "$out"
[ ! -s "$stamps" ] || { echo "  the check ran without a lock file"; fails=$((fails+1)); }

# --- an old lock folder from the earlier implementation at the same path does not break the lock -------------------------------------------
mkdir -p "$AGENT_KIT_CHECK_LOCK_DIR/takeover"
printf "$OLD_HOLDER_RECORD" >"$AGENT_KIT_CHECK_LOCK_DIR/holder"
out="$( cd "$tmp/b" && timeout "$RUN_TIMEOUT" "$cc" "$(sha b)" 2>&1 )"; rc=$?
check "an old lock folder does not block" 0 "$rc"
lacks "an old lock folder is not waited for" "check lock: waited" "$out"

# --- stress: eight runs on eight repos, three rounds, one holder killed with kill -KILL in round two: never two starts in a row ----------------
stress

# --- test-first --red takes the same lock -----------------------------------------------------------------------------------------------------
mkrepo c
git -C "$tmp/c" checkout -q -b slice
mkdir -p "$tmp/c/tests"; echo t >"$tmp/c/tests/x.test.sh"; git -C "$tmp/c" add -A
printf 'tests\n\nStage: test\n' | git -C "$tmp/c" commit -q -F -
jq -nc '{check: "exit 1", test_paths: ["tests/**"]}' >"$adapter"
hold_lock "$LONG_HOLD_SECONDS"
: >"$tmp/tf.out"
( cd "$tmp/c" && timeout "$RUN_TIMEOUT" "$tf" --red --base main >"$tmp/tf.out" 2>&1; echo $? >"$tmp/tf.rc" ) &
pt=$!
wait_count 1 "$WAITING_LINE" "$tmp/tf.out"
free_holder
wait "$pt"
rc="$(cat "$tmp/tf.rc")"; out="$(cat "$tmp/tf.out")"
check "test-first --red after the lock is freed" 0 "$rc"
contains "test-first --red waited" "check lock: waited" "$out"
contains "test-first --red recorded red" "is red" "$out"


# --- a process the check leaves behind in the background does not hold the lock ------------------------------------------------------------
mkrepo d
git -C "$tmp/d" checkout -q -b slice
mkdir -p "$tmp/d/tests"; echo t >"$tmp/d/tests/x.test.sh"; git -C "$tmp/d" add -A
printf 'tests\n\nStage: test\n' | git -C "$tmp/d" commit -q -F -
newcommit b eight
jq -nc --arg c "sleep $LEFTOVER_SECONDS >/dev/null 2>&1 & echo \$! >$tmp/leftover.pid; exit 0" '{check: $c, test_paths: ["tests/**"]}' >"$adapter"
( cd "$tmp/b" && timeout "$RUN_TIMEOUT" "$cc" "$(sha b)" >/dev/null 2>&1 )
check "a check that leaves a background process passes" 0 "$?"
leftover="$(cat "$tmp/leftover.pid")"; started_pids="$started_pids $leftover"
jq -nc --arg c "date +%s >>$stamps" '{check: $c, test_paths: ["tests/**"]}' >"$adapter"
newcommit b nine
: >"$stamps"
began="$(date +%s)"
out="$( cd "$tmp/b" && AGENT_KIT_CHECK_LOCK_TIMEOUT="$LEFTOVER_LIMIT_SECONDS" "$cc" "$(sha b)" 2>&1 )"; rc=$?
check "a leftover background process does not hold the lock" 0 "$rc"
[ -s "$stamps" ] && [ $(( $(cat "$stamps") - began )) -lt "$LEFTOVER_LIMIT_SECONDS" ] || { echo "  the next check waited for the leftover process"; fails=$((fails+1)); }
kill "$leftover" 2>/dev/null
jq -nc --arg c "$slow_check" '{check: $c, test_paths: ["tests/**"]}' >"$adapter"

# --- INT sent to the process group reaches the check once, not twice ----------------------------------------------------------------------------
rm -f "$tmp/int.count" "$tmp/int.ready"
int_check="exec $perl_bin -e '\$SIG{INT} = sub { open(my \$f, q(>>), q($tmp/int.count)); print \$f qq(i\\n); close \$f }; open(my \$r, q(>), q($tmp/int.ready)); print \$r qq(ready\\n); close \$r; select(undef, undef, undef, 0.05) for 1 .. 60'"
"$perl_bin" -e '$SIG{INT} = "DEFAULT"; setpgrp(0, 0); exec @ARGV' "$perl_bin" "$runner" "$lockfile" "$HOLDER_TIMEOUT" "$TICK" "$tmp/int.status" -- sh -c "$int_check" >/dev/null 2>&1 &
int_pid=$!
started_pids="$started_pids $int_pid"
wait_count 1 ready "$tmp/int.ready"
kill -INT -- "-$int_pid"
wait "$int_pid" 2>/dev/null; int_rc=$?
check "the runner reports the check's exit status after INT" 0 "$int_rc"
check "one INT to the group reaches the check once" 1 "$(wc -l <"$tmp/int.count" 2>/dev/null | tr -d ' ')"

# --- a check that exits with the runner's own codes is a failed check ---------------------------------------------------------------------------------
for code in "$EXIT_RUNNER_TIMEOUT" "$EXIT_RUNNER_ERROR"; do
  jq -nc --arg c "exit $code" '{check: $c, test_paths: ["tests/**"]}' >"$adapter"
  newcommit b "code $code"
  out="$( cd "$tmp/b" && timeout "$SHORT_RUN_TIMEOUT" "$cc" "$(sha b)" 2>&1 )"; rc=$?
  check "a check exiting $code is a failed check" 1 "$rc"
  [ "$(jq -r '.result' <"$AGENT_KIT_CHECK_LOG" | tail -n 1)" = fail ] || { echo "  a check exiting $code not logged as fail"; fails=$((fails+1)); }
  lacks "a check exiting $code is not a lock problem" "check lock" "$out"
  common_d="$(git -C "$tmp/d" rev-parse --path-format=absolute --git-common-dir)"
  rm -f "$common_d/agent-kit/red/"*
  out="$( cd "$tmp/d" && "$tf" --red --base main 2>&1 )"; rc=$?
  check "test-first --red with a check exiting $code" 0 "$rc"
  contains "test-first --red with a check exiting $code is red" "is red" "$out"
  [ "$(jq -r '.result' <"$tmp/state/test-first.jsonl" | tail -n 1)" = red ] || { echo "  test-first with a check exiting $code not logged as red"; fails=$((fails+1)); }
done

# --- test-first --red on a lock timeout and a lock error: exit 2, no red record, waited_s logged ------------------------------------------------
jq -nc '{check: "exit 1", test_paths: ["tests/**"]}' >"$adapter"
rm -f "$common_d/agent-kit/red/"*
hold_lock "$LONG_HOLD_SECONDS"
out="$( cd "$tmp/d" && AGENT_KIT_CHECK_LOCK_TIMEOUT="$LOCK_TIMEOUT_SECONDS" "$tf" --red --base main 2>&1 )"; rc=$?
check "test-first --red on a lock timeout" "$EXIT_REFUSED" "$rc"
[ -z "$(/bin/ls "$common_d/agent-kit/red/" 2>/dev/null)" ] || { echo "  a red record was written after a lock timeout"; fails=$((fails+1)); }
[ "$(jq -r '.waited_s' <"$tmp/state/test-first.jsonl" | tail -n 1)" -ge "$LOCK_TIMEOUT_SECONDS" ] || { echo "  timeout row logged waited_s $(jq -r '.waited_s' <"$tmp/state/test-first.jsonl" | tail -n 1)"; fails=$((fails+1)); }
contains "the timeout message says the PID may be gone" "lsof" "$out"
row_is "test-first lock timeout row: the load keys are null" "$tmp/state/test-first.jsonl" "$LOAD_KEYS_NULL"
free_holder
out="$( cd "$tmp/d" && AGENT_KIT_CHECK_LOCK_PERL="$tmp/no-such-perl" "$tf" --red --base main 2>&1 )"; rc=$?
check "test-first --red with Perl missing" "$EXIT_REFUSED" "$rc"
[ -z "$(/bin/ls "$common_d/agent-kit/red/" 2>/dev/null)" ] || { echo "  a red record was written with Perl missing"; fails=$((fails+1)); }

# --- test-first --red logs waited_s: 0 when it did not wait, the seconds when it did ---------------------------------------------------------------
out="$( cd "$tmp/d" && "$tf" --red --base main 2>&1 )"; rc=$?
check "test-first --red on a free lock" 0 "$rc"
check "test-first --red without a wait logs waited_s 0" 0 "$(jq -r '.waited_s' <"$tmp/state/test-first.jsonl" | tail -n 1)"
rm -f "$common_d/agent-kit/red/"*
hold_lock "$LONG_HOLD_SECONDS"
: >"$tmp/tf.out"
( cd "$tmp/d" && timeout "$RUN_TIMEOUT" "$tf" --red --base main >"$tmp/tf.out" 2>&1; echo $? >"$tmp/tf.rc" ) &
pt=$!
wait_count 1 "$WAITING_LINE" "$tmp/tf.out"
free_holder
wait "$pt"
check "test-first --red after a wait" 0 "$(cat "$tmp/tf.rc")"
[ "$(jq -r '.waited_s' <"$tmp/state/test-first.jsonl" | tail -n 1)" -ge 1 ] || { echo "  test-first --red after a wait did not log waited_s above 0"; fails=$((fails+1)); }

# --- ran_s leaves out the wait, and load_start is read after it (#286) ----------------------------------------------------------
# While the run waits for the lock the test changes the load and jumps the fake clock; the check then changes both again.
# So load_start must be the value set during the wait, ran_s the check's own jump, and load_end the value the check wrote.
# waited_run LABEL COMMAND...: hold the lock, start COMMAND in $tmp/$repo_name, change load and clock while it waits
waited_run() {
  local label="$1" began
  shift
  began="$(date +%s)"
  stub_load_line "$STUB_LOAD_START" >"$stub/load"
  echo "$began" >"$stub/epoch"
  jq -nc --arg c "$(printf "echo '%s 1.00 1.00' >%s; echo %s >%s; exit %s" "$STUB_LOAD_END" "$stub/load" \
    $((began + WAIT_CLOCK_JUMP + RAN_SECONDS)) "$stub/epoch" "$waited_exit")" '{check: $c, test_paths: ["tests/**"]}' >"$adapter"
  hold_lock "$LONG_HOLD_SECONDS"
  : >"$tmp/w.out"
  ( cd "$tmp/$repo_name" && timeout "$RUN_TIMEOUT" "$@" >"$tmp/w.out" 2>&1; echo $? >"$tmp/w.rc" ) &
  local pid=$!
  wait_count 1 "$WAITING_LINE" "$tmp/w.out"
  stub_load_line "$LOAD_AFTER_WAIT" >"$stub/load"
  echo $((began + WAIT_CLOCK_JUMP)) >"$stub/epoch"
  free_holder
  wait "$pid"
  check "$label: exit" 0 "$(cat "$tmp/w.rc")"
  rm -f "$stub/epoch"
}
want_waited=".ran_s == $RAN_SECONDS and .load_start == $LOAD_AFTER_WAIT and .load_end == $STUB_LOAD_END and .cpus == $STUB_CPUS and .waited_s >= 1"
newcommit b waited
repo_name=b waited_exit=0
waited_run "check-commit after a wait" "$cc" "$(sha b)"
row_is "check-commit: start sample taken after the wait" "$AGENT_KIT_CHECK_LOG" "$want_waited"
rm -f "$common_d/agent-kit/red/"*
repo_name=d waited_exit=1
waited_run "test-first --red after a wait" "$tf" --red --base main
row_is "test-first: start sample taken after the wait" "$tmp/state/test-first.jsonl" "$want_waited"

# --- variables the caller exported reach the check unchanged (#286 review) ------------------------------------------------------
# `v` and `sampler` are names the sampling code uses itself.
vars_file="$tmp/caller-vars"
jq -nc --arg c "printf '%s %s\n' \"\$v\" \"\$sampler\" >$vars_file" '{check: $c, test_paths: ["tests/**"]}' >"$adapter"
for lock in on off; do
  newcommit b "vars-$lock"
  : >"$vars_file"
  out="$( cd "$tmp/b" && env v="$CALLER_V" sampler="$CALLER_SAMPLER" AGENT_KIT_CHECK_LOCK="$lock" "$cc" "$(sha b)" 2>&1 )"; rc=$?
  check "exported variables, lock $lock: exit" 0 "$rc"
  check "exported variables, lock $lock: the check sees v and sampler" "$CALLER_V $CALLER_SAMPLER" "$(cat "$vars_file")"
done

# --- the sampler's own time is not part of ran_s (#286 review) ------------------------------------------------------------------
# With $stub/slow, reading the CPU count takes STUB_SAMPLE_COST seconds on the fake clock; the check moves it RAN_SECONDS.
jq -nc --arg c "read -r now <$stub/epoch; echo \$((now + $RAN_SECONDS)) >$stub/epoch" '{check: $c, test_paths: ["tests/**"]}' >"$adapter"
: >"$stub/slow"
for lock in on off; do
  newcommit b "slow-$lock"
  date +%s >"$stub/epoch"
  out="$( cd "$tmp/b" && env AGENT_KIT_CHECK_LOCK="$lock" "$cc" "$(sha b)" 2>&1 )"; rc=$?
  check "slow sampler, lock $lock: exit" 0 "$rc"
  row_is "slow sampler, lock $lock: ran_s is the check's own time" "$AGENT_KIT_CHECK_LOG" ".ran_s == $RAN_SECONDS"
done
rm -f "$stub/slow" "$stub/epoch"

# --- turns: first come, first served ------------------------------------------------------------------------------------------
queue="$lockfile.queue"
order="$tmp/order"
jq -nc --arg c "$slow_check" '{check: $c, test_paths: ["tests/**"]}' >"$adapter"
queue_list() { /bin/ls -A "$queue" 2>/dev/null; }
# tickets_of PID: how many tickets name that runner
tickets_of() { queue_list | /usr/bin/grep -Ec "^[0-9]+-$1\$"; }
order_now() { tr '\n' ' ' <"$order" | sed 's/ $//'; }
queue_empty() {   # queue_empty LABEL: the queue folder is there and holds nothing
  [ -d "$queue" ] || { echo "  $1: there is no queue folder"; fails=$((fails+1)); return; }
  [ -z "$(queue_list)" ] || { echo "  $1: tickets left in the queue: $(queue_list | tr '\n' ' ')"; fails=$((fails+1)); }
}
# wait_until LABEL COMMAND...: until COMMAND succeeds; a failure after STATE_TIMEOUT seconds
wait_until() {
  local label="$1" began=$SECONDS
  shift
  until "$@"; do
    [ $((SECONDS - began)) -lt "$STATE_TIMEOUT" ] || { echo "  $label: timed out waiting"; fails=$((fails+1)); return 1; }
    sleep "$TICK"
  done
}
# run_queued NAME TIMEOUT POLL: a runner in the foreground whose command appends NAME to $order
run_queued() {
  "$perl_bin" "$runner" "$lockfile" "$2" "$3" "$tmp/q.$1.status" -- sh -c "echo $1 >>$order" >"$tmp/q.$1.out" 2>&1
}
# start_waiter NAME POLL [TIMEOUT]: the same in the background, returning once it says it waits; sets waiter_pid
start_waiter() {
  : >"$tmp/q.$1.out"
  "$perl_bin" "$runner" "$lockfile" "${3:-$RUN_TIMEOUT}" "$2" "$tmp/q.$1.status" -- sh -c "echo $1 >>$order" >"$tmp/q.$1.out" 2>&1 &
  waiter_pid=$!
  started_pids="$started_pids $waiter_pid"
  wait_count 1 "$WAITING_LINE" "$tmp/q.$1.out"
}
# hold_ticket FILE AGE RENEW: a process that holds the flock on the ticket FILE, last renewed AGE seconds ago; with
# RENEW 1 it keeps that age, so a fresh one stays fresh on a busy computer. Sets ticket_pid.
hold_ticket() {
  : >"$tmp/ticket.ready"
  "$perl_bin" -e 'use Fcntl qw(:flock); my ($file, $age, $renew, $ready, $tick) = @ARGV;
    open(my $h, ">", $file) or die; flock($h, LOCK_EX) or die;
    sub stamp { my $at = time() - $age; utime($at, $at, $file) }
    stamp(); open(my $r, ">", $ready) or die; print $r "ready\n"; close $r;
    while (1) { stamp() if $renew; select(undef, undef, undef, $tick) }' "$1" "$2" "$3" "$tmp/ticket.ready" "$TICK" &
  ticket_pid=$!
  started_pids="$started_pids $ticket_pid"
  wait_count 1 ready "$tmp/ticket.ready"
}
drop_ticket() { kill -KILL "$ticket_pid" 2>/dev/null; wait "$ticket_pid" 2>/dev/null; rm -f "${queue:?}/${OLDEST_TICKET:?}"; }
ticket_is_held() { "$perl_bin" -e 'use Fcntl qw(:flock); open(my $h, "<", $ARGV[0]) or exit 1; exit(flock($h, LOCK_EX | LOCK_NB) ? 1 : 0)' "$1"; }
ticket_age_below() { "$perl_bin" -e 'use File::stat; my $s = stat($ARGV[0]) or exit 1; exit(time() - $s->mtime < $ARGV[1] ? 0 : 1)' "$1" "$2"; }

# --- after a run and after a timeout no ticket is left; a runner that holds the lock has none ---------------------------------
: >"$order"
run_queued plain "$SHORT_RUN_TIMEOUT" "$TICK"; check "a run on a free lock" 0 "$?"
queue_empty "after a run"
hold_lock "$LONG_HOLD_SECONDS"
queue_empty "while a runner holds the lock"
run_queued late "$LOCK_TIMEOUT_SECONDS" "$TICK"; check "a run that times out" "$EXIT_RUNNER_TIMEOUT" "$?"
queue_empty "after a timeout"
free_holder

# --- a waiter's ticket: named by arrival and PID, held, renewed at every poll ---------------------------------------------------
: >"$order"
hold_lock "$LONG_HOLD_SECONDS"
start_waiter seen "$TICK"
check "a waiter has one ticket" 1 "$(tickets_of "$waiter_pid")"
ticket="$queue/$(queue_list | /usr/bin/grep -E "^[0-9]+-$waiter_pid\$" | head -n 1)"
if [ -f "$ticket" ]; then
  ticket_is_held "$ticket" || { echo "  the waiter does not hold the flock on its ticket"; fails=$((fails+1)); }
  "$perl_bin" -e 'my $at = time() - $ARGV[1]; utime($at, $at, $ARGV[0])' "$ticket" "$STALE_TICKET_AGE"
  wait_until "the waiter renews its ticket" ticket_age_below "$ticket" "$FRESH_TICKET_AGE"
fi
free_holder
wait "$waiter_pid"; check "the watched waiter runs" 0 "$?"

# --- a waiter runs before a run that starts after it, however often the lock is free in between ---------------------------------------
: >"$order"
hold_lock "$LONG_HOLD_SECONDS"
start_waiter first "$SLOW_WAITER_POLL"
starved_pid="$waiter_pid"
free_holder
n=1; while [ "$n" -le "$NEWCOMERS" ]; do
  run_queued "new$n" "$RUN_TIMEOUT" "$STRESS_POLL_SECONDS"; check "newcomer $n passes" 0 "$?"
  n=$((n+1))
done
wait "$starved_pid"; check "the starved waiter passes" 0 "$?"
check "the waiter runs before every newer run" "first new1 new2 new3" "$(order_now)"
contains "a newer run says it waits, also on a free lock" "$WAITING_LINE" "$(cat "$tmp/q.new1.out")"
contains "a newer run says it waited" "check lock: waited" "$(cat "$tmp/q.new1.out")"
lacks "a newer run's status says at least one second" "ran 0" "$(cat "$tmp/q.new1.status")"

# --- three waiters run in the order they came -----------------------------------------------------------------------------------------
: >"$order"
hold_lock "$LONG_HOLD_SECONDS"
start_waiter early "$SLOW_WAITER_POLL"; w1="$waiter_pid"
start_waiter middle "$MIDDLE_WAITER_POLL"; w2="$waiter_pid"
start_waiter late "$FAST_WAITER_POLL"; w3="$waiter_pid"
free_holder
wait "$w1" "$w2" "$w3"
check "three waiters run in arrival order" "early middle late" "$(order_now)"

# --- a waiter killed at the front does not hold up the ones behind it, and its ticket goes ----------------------------------------------
# The timeout of the one behind is shorter than the age at which a held ticket is skipped.
: >"$order"
hold_lock "$LONG_HOLD_SECONDS"
start_waiter front "$TICK"; front="$waiter_pid"
start_waiter behind "$TICK" "$SHORT_RUN_TIMEOUT"; behind="$waiter_pid"
check "the front waiter has a ticket" 1 "$(tickets_of "$front")"
kill -KILL "$front"; wait "$front" 2>/dev/null
free_holder
wait "$behind"; check "the waiter behind a killed one passes" 0 "$?"
check "only the waiter behind ran" "behind" "$(order_now)"
run_queued after "$SHORT_RUN_TIMEOUT" "$TICK"; check "the run after a killed waiter" 0 "$?"
check "the killed waiter's ticket is gone" 0 "$(tickets_of "$front")"

# --- tickets of others: an unheld one is deleted, a held stale one is skipped and kept, a held fresh one blocks -----------------------------
mkdir -p "$queue"
: >"$order"
: >"$queue/$OLDEST_TICKET"
run_queued unheld "$SHORT_RUN_TIMEOUT" "$TICK"; check "an unheld ticket does not block" 0 "$?"
[ ! -e "$queue/$OLDEST_TICKET" ] || { echo "  an unheld ticket was not deleted"; fails=$((fails+1)); rm -f "${queue:?}/${OLDEST_TICKET:?}"; }
hold_ticket "$queue/$OLDEST_TICKET" "$STALE_TICKET_AGE" 0
run_queued stale "$SHORT_RUN_TIMEOUT" "$TICK"; check "a held stale ticket does not block" 0 "$?"
[ -e "$queue/$OLDEST_TICKET" ] || { echo "  a held stale ticket was deleted"; fails=$((fails+1)); }
drop_ticket
: >"$order"
hold_ticket "$queue/$OLDEST_TICKET" 0 1
run_queued blocked "$LOCK_TIMEOUT_SECONDS" "$TICK"; check "a held fresh ticket blocks until the timeout" "$EXIT_RUNNER_TIMEOUT" "$?"
[ ! -s "$order" ] || { echo "  the command ran past a held fresh ticket"; fails=$((fails+1)); }
contains "waiting for an older ticket is waiting" "$WAITING_LINE" "$(cat "$tmp/q.blocked.out")"
contains "waiting for an older ticket ends in the timeout status" "timeout" "$(cat "$tmp/q.blocked.status")"
drop_ticket

# --- COMMAND gets no ticket, and what it leaves behind keeps none ----------------------------------------------------------------------------
# A ticket is deleted before COMMAND starts, so an inherited one shows as an open file with no name left.
nameless="$tmp/nameless"
"$perl_bin" "$runner" "$lockfile" "$SHORT_RUN_TIMEOUT" "$TICK" "$tmp/q.fd.status" -- "$perl_bin" -e 'use File::stat; my ($out, $first, $last) = @ARGV; my $n = 0;
  for my $fd ($first .. $last) { open(my $h, "<&", $fd) or next; my $s = stat($h); $n++ if $s && -f $h && $s->nlink == 0 }
  open(my $o, ">", $out) or die; print $o "$n\n"' "$nameless" "$FIRST_INHERITED_FD" "$LAST_INHERITED_FD" >/dev/null 2>&1
check "the descriptor probe runs" 0 "$?"
check "COMMAND inherits no ticket" 0 "$(cat "$nameless")"
"$perl_bin" "$runner" "$lockfile" "$SHORT_RUN_TIMEOUT" "$TICK" "$tmp/q.bg.status" -- sh -c "sleep $LEFTOVER_SECONDS >/dev/null 2>&1 & echo \$! >$tmp/queue-leftover.pid" >/dev/null 2>&1
check "a command that leaves a background process passes" 0 "$?"
leftover="$(cat "$tmp/queue-leftover.pid")"; started_pids="$started_pids $leftover"
queue_empty "with a leftover background process"
run_queued next "$LEFTOVER_LIMIT_SECONDS" "$TICK"; check "the next run does not wait for the leftover" 0 "$?"
lacks "the next run did not wait" "$WAITING_LINE" "$(cat "$tmp/q.next.out")"
kill "$leftover" 2>/dev/null

# --- a queue folder that cannot be used: one line, no turns, the lock as before -------------------------------------------------------------------
rm -rf "${queue:?}"
echo plain >"$queue"
: >"$order"
run_queued noqueue "$SHORT_RUN_TIMEOUT" "$TICK"; check "no queue: the check runs" 0 "$?"
check "no queue: the command ran" "noqueue" "$(order_now)"
contains "no queue: status" "ran " "$(cat "$tmp/q.noqueue.status")"
check "no queue: one line says so" 1 "$(/usr/bin/grep -c '^check lock: no queue' "$tmp/q.noqueue.out")"
hold_lock "$LONG_HOLD_SECONDS"
: >"$order"
run_queued noqueue-held "$LOCK_TIMEOUT_SECONDS" "$TICK"; check "no queue: the lock still excludes" "$EXIT_RUNNER_TIMEOUT" "$?"
[ ! -s "$order" ] || { echo "  no queue: the command ran while the lock was held"; fails=$((fails+1)); }
free_holder
rm -f "${queue:?}"

exit "$fails"
