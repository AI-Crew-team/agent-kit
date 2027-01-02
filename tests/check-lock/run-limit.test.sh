#!/usr/bin/env bash
# The limit on running time of the machine-wide check lock (AGENT_KIT_CHECK_LOCK_RUN_LIMIT, check-lock.pl): a command that
# holds the lock longer is stopped with every process it started, the lock is freed, and no caller takes it for a pass or
# for a red run. Limits here are seconds long, the lock folder is the suite's own, and only processes it started are stopped.
source "$(dirname "$0")/../lib/lib.sh"
readonly RUN_LIMIT=2 STOP_GRACE=1 LONG_GRACE=20
readonly NO_LIMIT=0 BAD_LIMIT=soon
readonly PAST_LIMIT_SECONDS=3   # longer than RUN_LIMIT
readonly HANG_SECONDS=120
readonly CLEAN_UP_SECONDS=1   # several polls of the runner
readonly EXIT_STOPPED=76 EXIT_RUNNER_ERROR=70 EXIT_REFUSED=2 SEVEN=7
readonly WAIT_SECONDS=20 TICK=0.1 TICKS_PER_SECOND=10
readonly CHAIN_PIDS=6
readonly STOPPED_STATUS='^stopped [0-9]+$'
readonly WAITING_LINE='check lock: waiting for PID'
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"
started_pids=""
cleanup() {
  local p
  for p in $started_pids $(cat "$tmp"/*.pids 2>/dev/null); do kill -KILL "$p" 2>/dev/null; done
  "$src/kit/bin/stages/scratch-clean" "$tmp" >/dev/null 2>&1
}
trap cleanup EXIT
export HOME="$tmp/home"; mkdir -p "$HOME"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
unset AGENT_KIT_PROJECT AGENT_KIT_CHECK_LOCK AGENT_KIT_CHECK_LOCK_TIMEOUT AGENT_KIT_CHECK_LOCK_PERL
export AGENT_KIT_CHECK_LOCK_DIR="$tmp/lock" AGENT_KIT_CHECK_LOCK_POLL="$TICK" AGENT_KIT_CHECK_LOG="$tmp/state/checks.jsonl"
export AGENT_KIT_CHECK_LOCK_RUN_LIMIT="$RUN_LIMIT" AGENT_KIT_CHECK_LOCK_STOP_GRACE="$STOP_GRACE"
runner="$src/kit/bin/checks/check-lock.pl"
lockfile="$AGENT_KIT_CHECK_LOCK_DIR/lock"
if [ -x /usr/bin/perl ]; then perl_bin=/usr/bin/perl; else perl_bin="$(command -v perl)"; fi
bad() { echo "  $1"; fails=$((fails+1)); }
run_locked() {   # run_locked NAME COMMAND: in the foreground; the runner's output is in $tmp/NAME.out, its status in $tmp/NAME.status
  "$perl_bin" "$runner" "$lockfile" "$WAIT_SECONDS" "$TICK" "$tmp/$1.status" -- sh -c "$2" >"$tmp/$1.out" 2>&1
}
wait_lines() {   # wait_lines N FILE: until FILE has N lines
  local i=0
  until [ -e "$2" ] && [ "$(wc -l 2>/dev/null <"$2" | tr -d ' ')" -ge "$1" ] 2>/dev/null; do
    [ "$i" -lt $((WAIT_SECONDS * TICKS_PER_SECOND)) ] || { bad "timed out waiting for $1 lines in $2"; return 1; }
    sleep "$TICK"; i=$((i+1))
  done
}
all_gone() {   # all_gone LABEL FILE: no process named in FILE is alive
  local p
  for p in $(cat "$2"); do ! kill -0 "$p" 2>/dev/null || bad "$1: process $p of the run is still alive"; done
}

# --- a hung run is stopped with its grandchildren, and the next in the queue goes on --------------------------------------
# sh > job.sh > tests.sh > a helper that ignores TERM, one in a process group of its own, one in a session of its own
pids="$tmp/chain.pids"
cat >"$tmp/stubborn.pl" <<'PERL'
use POSIX ();
my ($mode, $pids, $seconds) = @ARGV;
$SIG{TERM} = 'IGNORE';
setpgrp(0, 0) if $mode eq 'group';
POSIX::setsid() if $mode eq 'session';
open(my $f, '>>', $pids) or die; print $f "$$\n"; close $f;
sleep $seconds;
PERL
cat >"$tmp/tests.sh" <<SH
echo \$\$ >>"$pids"
"$perl_bin" "$tmp/stubborn.pl" group "$pids" "$HANG_SECONDS" &
"$perl_bin" -e 'fork and do { wait; exit }; exec @ARGV' "$perl_bin" "$tmp/stubborn.pl" session "$pids" "$HANG_SECONDS" &
"$perl_bin" "$tmp/stubborn.pl" plain "$pids" "$HANG_SECONDS"
true
SH
cat >"$tmp/job.sh" <<SH
echo \$\$ >>"$pids"
sh "$tmp/tests.sh"
true
SH
# not of the run, though in the runner's own process group
sleep "$HANG_SECONDS" & bystander=$!; started_pids="$started_pids $bystander"
run_locked chain "echo \$\$ >>'$pids'; sh '$tmp/job.sh'; true" & chain=$!; started_pids="$started_pids $chain"
wait_lines "$CHAIN_PIDS" "$pids"
: >"$tmp/next.out"
run_locked next "echo ran >'$tmp/next.ran'" & next=$!; started_pids="$started_pids $next"
wait_lines 1 "$tmp/next.out"
contains "the next run waits" "$WAITING_LINE" "$(cat "$tmp/next.out")"
wait "$chain"; check "a run past its limit: the runner's exit code" "$EXIT_STOPPED" "$?"
all_gone "past the limit" "$pids"
kill -0 "$bystander" 2>/dev/null || bad "a process that is not of the run was stopped"
wait "$next"; check "the next run in the queue" 0 "$?"
[ -s "$tmp/next.ran" ] || bad "the next run did not start its command"
check "the status file says it ran and was stopped" 1 "$(/usr/bin/grep -cE "$STOPPED_STATUS" "$tmp/chain.status")"
contains "the output names the running time" "stopped after ${RUN_LIMIT}s of running" "$(cat "$tmp/chain.out")"
contains "the output names the setting" "AGENT_KIT_CHECK_LOCK_RUN_LIMIT" "$(cat "$tmp/chain.out")"

# --- TERM comes first: a command that cleans up within the grace is not killed, nor are the programs its trap starts ------
began=$SECONDS
AGENT_KIT_CHECK_LOCK_STOP_GRACE="$LONG_GRACE" run_locked polite "trap 'sleep $CLEAN_UP_SECONDS && echo cleaned >>\"$tmp/polite.clean\"; exit 0' TERM; while :; do sleep $TICK; done"
check "a run that ends on TERM" "$EXIT_STOPPED" "$?"
check "it got TERM once, and time to clean up" cleaned "$(cat "$tmp/polite.clean" 2>/dev/null)"
[ $((SECONDS - began)) -lt "$LONG_GRACE" ] || bad "the runner waited out the grace though nothing of the run was left"

# --- nobody reads the output any more: the run is stopped all the same ------------------------------------------------------
{ "$perl_bin" "$runner" "$lockfile" "$WAIT_SECONDS" "$TICK" "$tmp/piped.status" -- \
    sh -c "echo \$\$ >'$tmp/piped.pids'; exec sleep $HANG_SECONDS" 2>&1; echo $? >"$tmp/piped.rc"; } | true
wait_lines 1 "$tmp/piped.rc"
check "a run whose reader is gone" "$EXIT_STOPPED" "$(cat "$tmp/piped.rc")"
all_gone "no reader" "$tmp/piped.pids"

# --- a reader that is there and reads nothing: the pipe is full, and the lock is free all the same ----------------------------
{ "$perl_bin" "$runner" "$lockfile" "$WAIT_SECONDS" "$TICK" "$tmp/full.status" -- \
    sh -c "echo \$\$ >'$tmp/full.pids'; exec yes" 2>&1; echo $? >"$tmp/full.rc"; } | sh -c "exec sleep $HANG_SECONDS" & reader=$!
started_pids="$started_pids $reader"
wait_lines 1 "$tmp/full.rc"
check "a run with a full pipe" "$EXIT_STOPPED" "$(cat "$tmp/full.rc" 2>/dev/null)"
kill -0 "$reader" 2>/dev/null || bad "the reader ended first; the full pipe case proves nothing"
all_gone "full pipe" "$tmp/full.pids"
kill "$reader" 2>/dev/null

# --- time in the queue does not count ------------------------------------------------------------------------------------
: >"$tmp/holder.out"
AGENT_KIT_CHECK_LOCK_RUN_LIMIT="$NO_LIMIT" run_locked holder "echo up >'$tmp/holder.up'; sleep $PAST_LIMIT_SECONDS" & holder=$!
started_pids="$started_pids $holder"
wait_lines 1 "$tmp/holder.up"
run_locked queued true; check "a run that waited longer than the limit" 0 "$?"
contains "it did wait" "$WAITING_LINE" "$(cat "$tmp/queued.out")"
wait "$holder"; check "limit $NO_LIMIT means no limit" 0 "$?"

# --- within the limit nothing changes ----------------------------------------------------------------------------------------
run_locked quick "exit $SEVEN"; check "the command's exit code" "$SEVEN" "$?"
check "the status file of a run within its limit" "ran 0" "$(cat "$tmp/quick.status")"
check "a run within its limit prints nothing" "" "$(cat "$tmp/quick.out")"
AGENT_KIT_CHECK_LOCK_RUN_LIMIT="" run_locked empty true; check "an empty value is the default" 0 "$?"

# --- a limit or a grace that is no number: nothing runs ------------------------------------------------------------------------
AGENT_KIT_CHECK_LOCK_RUN_LIMIT="$BAD_LIMIT" run_locked bad "echo ran >'$tmp/bad.ran'"; check "a bad limit" "$EXIT_RUNNER_ERROR" "$?"
AGENT_KIT_CHECK_LOCK_STOP_GRACE="$BAD_LIMIT" run_locked bad "echo ran >'$tmp/bad.ran'"; check "a bad grace" "$EXIT_RUNNER_ERROR" "$?"
[ ! -e "$tmp/bad.ran" ] || bad "the command ran with a bad limit"

# --- check_lock_run: no verdict, and a reason of its own ----------------------------------------------------------------------
locked() { ( source "$src/kit/bin/lib.sh"; check_lock_run "$1" >/dev/null 2>&1; echo "$? $LIB_LOCK_FAILED ${LIB_LOCK_REASON:-none}" ); }
check "check_lock_run past the limit" "$EXIT_REFUSED 1 run-limit" "$(locked "sleep $HANG_SECONDS")"
check "a command that exits $EXIT_STOPPED itself" "$EXIT_STOPPED 0 none" "$(locked "exit $EXIT_STOPPED")"

# --- check-commit: a failed check with its reason, never a pass -----------------------------------------------------------------
adapter="$tmp/adapter.json"; export AGENT_KIT_PROJECT="$adapter"
jq -nc --arg c "sleep $HANG_SECONDS" '{check: $c, test_paths: ["tests/**"]}' >"$adapter"
repo="$tmp/repo"; git init -q -b main "$repo"
git -C "$repo" config user.email t@example.com; git -C "$repo" config user.name t; git -C "$repo" config commit.gpgsign false
echo one >"$repo/f"; git -C "$repo" add f; git -C "$repo" commit -q -m first
out="$(cd "$repo" && "$src/kit/bin/checks/check-commit" HEAD 2>&1)"; rc=$?
check "check-commit on a hung check" 1 "$rc"
contains "check-commit says why" "stopped after ${RUN_LIMIT}s of running" "$out"
contains "check-commit calls it failed" "the check failed on" "$out"
lacks "check-commit does not say it passed" "passed" "$out"
tail -n 1 "$AGENT_KIT_CHECK_LOG" | jq -e --argjson limit "$RUN_LIMIT" '.result == "fail" and .reason == "run-limit" and .waited_s == 0 and .ran_s >= $limit' >/dev/null ||
  bad "the row of a stopped check: $(tail -n 1 "$AGENT_KIT_CHECK_LOG")"
( cd "$repo" && source "$src/kit/bin/lib.sh" && check_pass_valid HEAD ) && bad "a stopped check left a valid pass"

# --- test-first --red: a hung check is no red run ----------------------------------------------------------------------------------
git -C "$repo" checkout -q -b slice; mkdir "$repo/tests"; echo t >"$repo/tests/x.test.sh"; git -C "$repo" add -A
printf 'tests\n\nStage: test\n' | git -C "$repo" commit -q -F -
( cd "$repo" && "$src/kit/bin/gates/test-first" --red --base main ) >/dev/null 2>&1; check "test-first --red on a hung check" "$EXIT_REFUSED" "$?"
[ -z "$(/bin/ls "$repo/.git/agent-kit/red" 2>/dev/null)" ] || bad "a stopped check was recorded as red"
tail -n 1 "$tmp/state/test-first.jsonl" | jq -e '.result == "refused" and .reason == "run-limit"' >/dev/null ||
  bad "the test-first row of a stopped check: $(tail -n 1 "$tmp/state/test-first.jsonl")"

exit "$fails"
