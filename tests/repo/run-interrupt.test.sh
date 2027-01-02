#!/usr/bin/env bash
# An interrupted tests/run.sh stops its own suites before it gives up the machine-wide check lock. Fixture repo and suites
# are made up: each suite writes its PID, starts a child process that sleeps, and waits on a gate file that never comes.
# Covered, for INT and HUP sent to the run's process group and for TERM sent to the run's own PID: the run exits 130, 129 or 143; every
# suite and every child a suite started is gone, and they are already gone at the moment the lock is first seen free; the
# run's temp folder is removed. With --record, a suite that had finished before the signal is recorded before the run exits,
# also while its record call is still running, and a suite the stop ended gets no row. No fixed sleep decides a result: bounded
# polls on state.
source "$(dirname "$0")/../lib/lib.sh"
readonly EXIT_HUP=129
readonly EXIT_INT=130
readonly EXIT_TERM=143
readonly TICK=0.1
readonly STATE_TIMEOUT=60
readonly GATE_TICKS=1200
readonly CHILD_SECONDS=300
readonly SLOW_END_SECONDS=1   # a suite takes this long to end, so a lock that is freed too early is always seen
readonly SUITE_NAMES=(a b)
readonly WAITING_NAMES=(b c)
readonly PROCS_PER_SUITE=2   # a suite and the child it starts
readonly ALL_AT_ONCE=3   # every suite of the slow-ledger case runs together
readonly OWN_GROUP='$SIG{INT} = "DEFAULT"; setpgrp(0, 0); exec @ARGV'   # perl: a group of its own, INT not ignored
readonly LOCK_FREE='use Fcntl ":flock"; open(my $f, ">>", $ARGV[0]) or exit 2; exit(flock($f, LOCK_EX | LOCK_NB) ? 0 : 1)'
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"
started_pids=""
cleanup() {
  local p
  for p in $started_pids; do kill -KILL -- "-$p" 2>/dev/null; kill -KILL "$p" 2>/dev/null; done
  "$src/kit/bin/stages/scratch-clean" "$tmp" >/dev/null 2>&1
}
trap cleanup EXIT
export HOME="$tmp/home"; mkdir -p "$HOME"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
unset AGENT_KIT_PROJECT AGENT_KIT_CHECK_LOCK AGENT_KIT_CHECK_LOCK_PERL AGENT_KIT_LEDGER_NOW AGENT_KIT_SUITE_JOBS
export AGENT_KIT_CHECK_LOCK_DIR="$tmp/lock"
lockfile="$AGENT_KIT_CHECK_LOCK_DIR/lock"
same() { [ "$2" = "$3" ] || { echo "  $1: want [$2], got [$3]"; fails=$((fails+1)); }; }
alive() { kill -0 "$1" 2>/dev/null; }
# wait_file FILE: until FILE exists; a failure after STATE_TIMEOUT seconds
wait_file() {
  local began=$SECONDS
  while [ ! -s "$1" ]; do
    [ $((SECONDS - began)) -lt "$STATE_TIMEOUT" ] || { echo "  timed out waiting for $1"; fails=$((fails+1)); return 1; }
    sleep "$TICK"
  done
}
lock_free() { perl -e "$LOCK_FREE" "$lockfile"; }
# how_many_alive PID...: how many of the PIDs are still running
how_many_alive() { local n=0 p; for p in "$@"; do alive "$p" && n=$((n+1)); done; echo "$n"; }

# rows_of REPO: `suite result` per ledger row, sorted, on one line
rows_of() { ( cd "$1" && kit/bin/checks/check-ledger list ) | awk -F'\t' '{ print $1 " " $3 }' | sort | tr '\n' ' ' | sed 's/ $//'; }
# new_repo LABEL: a fixture repo with the runner, the lock and the ledger
new_repo() {
  local repo="$tmp/repo-$1"
  git init -q -b main "$repo"
  git -C "$repo" config user.email t@example.com; git -C "$repo" config user.name t; git -C "$repo" config commit.gpgsign false
  mkdir -p "$repo/tests" "$repo/kit/bin/checks"
  cp "$src/tests/run.sh" "$repo/tests/"
  cp "$src/kit/bin/lib.sh" "$repo/kit/bin/"; cp "$src/kit/bin/checks/check-lock.pl" "$src/kit/bin/checks/check-ledger" "$repo/kit/bin/checks/"
}
# waiting_suite REPO NAME LABEL: a suite that writes its wrapper's PID and waits on a gate that never comes
waiting_suite() {
  printf '#!/usr/bin/env bash\nps -o pgid= -p $$ | tr -d " " >%s/%s-pid-%s\nn=0; while [ ! -e %s/never ] && [ $n -lt %s ]; do sleep %s; n=$((n+1)); done\n' \
    "$tmp" "$3" "$2" "$tmp" "$GATE_TICKS" "$TICK" >"$1/tests/$2.test.sh"
}
# ending_suite REPO NAME LABEL RC: a suite that writes its wrapper's PID and ends with RC
ending_suite() { printf '#!/usr/bin/env bash\nps -o pgid= -p $$ | tr -d " " >%s/%s-pid-%s\nexit %s\n' "$tmp" "$3" "$2" "$4" >"$1/tests/$2.test.sh"; }
# wait_gone PID LABEL: a suite's wrapper is gone only once its result is written
wait_gone() {
  local began=$SECONDS
  while alive "$1"; do
    [ $((SECONDS - began)) -lt "$STATE_TIMEOUT" ] || { echo "  $2: process $1 did not end"; fails=$((fails+1)); return 1; }
    sleep "$TICK"
  done
}
# start_record LABEL: `run.sh --record` in the fixture, in a process group of its own; sets pg
start_record() {
  mkdir -p "$tmp/runtmp-$1"
  cd "$tmp/repo-$1" || return 1
  AGENT_KIT_SUITE_JOBS="$ALL_AT_ONCE" TMPDIR="$tmp/runtmp-$1" perl -e "$OWN_GROUP" bash tests/run.sh --record >"$tmp/$1.out" 2>"$tmp/$1.err" & pg=$!
  cd "$tmp" || return 1
  started_pids="$started_pids $pg"
}

# recorded_case: one suite passes and is recorded while the other still runs; TERM then ends the run, and the ledger keeps
# the pass and has nothing of the suite the stop ended
recorded_case() {
  local label=recorded repo pg began
  new_repo "$label"; repo="$tmp/repo-$label"
  ending_suite "$repo" one "$label" 0; waiting_suite "$repo" two "$label"
  git -C "$repo" add -A; git -C "$repo" commit -qm c
  start_record "$label"
  wait_file "$tmp/$label-pid-two"; started_pids="$started_pids $(cat "$tmp/$label-pid-two")"
  began=$SECONDS
  until [ -n "$(rows_of "$repo")" ]; do
    [ $((SECONDS - began)) -lt "$STATE_TIMEOUT" ] || { echo "  $label: no row while the other suite runs"; fails=$((fails+1)); break; }
    sleep "$TICK"
  done
  kill -TERM "$pg"
  wait "$pg"; same "$label: exit code" "$EXIT_TERM" "$?"
  same "$label: the ledger" "tests/one.test.sh pass" "$(rows_of "$repo")"
  contains "$label: says what was recorded" "recorded 1 passed suite" "$(cat "$tmp/$label.out")"
}

# slow_case: the first record call is still running when TERM reaches the run's groups, and another suite finished meanwhile.
# The call goes on to its end, the other result is recorded after it, and both are there when the run exits.
slow_case() {
  local label=slow repo pg n
  new_repo "$label"; repo="$tmp/repo-$label"
  ending_suite "$repo" a "$label" 0; ending_suite "$repo" f "$label" 1; waiting_suite "$repo" s "$label"
  mv "$repo/kit/bin/checks/check-ledger" "$repo/kit/bin/checks/check-ledger.real"
  printf '#!/usr/bin/env bash\nif [ "$1" = record ]; then\n  echo called >%s/slow-called\n  n=0; while [ ! -e %s/slow-release ] && [ $n -lt %s ]; do sleep %s; n=$((n+1)); done\nfi\nexec "$(dirname "$0")/check-ledger.real" "$@"\n' \
    "$tmp" "$tmp" "$GATE_TICKS" "$TICK" >"$repo/kit/bin/checks/check-ledger"
  chmod +x "$repo/kit/bin/checks/check-ledger"
  git -C "$repo" add -A; git -C "$repo" commit -qm c
  start_record "$label"
  for n in a f s; do wait_file "$tmp/$label-pid-$n"; started_pids="$started_pids $(cat "$tmp/$label-pid-$n")"; done
  wait_gone "$(cat "$tmp/$label-pid-a")" "$label"; wait_gone "$(cat "$tmp/$label-pid-f")" "$label"
  wait_file "$tmp/slow-called"
  kill -TERM "$pg"
  wait_gone "$(cat "$tmp/$label-pid-s")" "$label"
  : >"$tmp/slow-release"
  wait "$pg"; same "$label: exit code" "$EXIT_TERM" "$?"
  same "$label: the ledger" "tests/a.test.sh pass tests/f.test.sh fail" "$(rows_of "$repo")"
  contains "$label: says what was recorded" "recorded 1 passed suite" "$(cat "$tmp/$label.out")"
}

# refused_case: a call was refused while the tree was dirty, the tree is clean again and TERM ends the run: a suite that had
# ended red is still recorded, over its older pass
refused_case() {
  local label=refused repo pg began
  new_repo "$label"; repo="$tmp/repo-$label"
  printf '#!/usr/bin/env bash\nps -o pgid= -p $$ | tr -d " " >%s/%s-pid-r\nn=0; while [ ! -e %s/red-end ] && [ $n -lt %s ]; do sleep %s; n=$((n+1)); done\nexit 1\n' \
    "$tmp" "$label" "$tmp" "$GATE_TICKS" "$TICK" >"$repo/tests/r.test.sh"
  waiting_suite "$repo" s "$label"
  mv "$repo/kit/bin/checks/check-ledger" "$repo/kit/bin/checks/check-ledger.real"
  printf '#!/usr/bin/env bash\n"$(dirname "$0")/check-ledger.real" "$@"; rc=$?\n[ "$1" != record ] || echo "$rc" >>%s/refused-calls\nexit "$rc"\n' \
    "$tmp" >"$repo/kit/bin/checks/check-ledger"
  chmod +x "$repo/kit/bin/checks/check-ledger"
  git -C "$repo" add -A; git -C "$repo" commit -qm c
  ( cd "$repo" && kit/bin/checks/check-ledger record tests/r.test.sh ) >/dev/null 2>&1; rm -f "$tmp/refused-calls"
  start_record "$label"
  wait_file "$tmp/$label-pid-r"; wait_file "$tmp/$label-pid-s"
  started_pids="$started_pids $(cat "$tmp/$label-pid-r") $(cat "$tmp/$label-pid-s")"
  echo note >"$repo/dirt.txt"; : >"$tmp/red-end"
  wait_file "$tmp/refused-calls"
  rm "$repo/dirt.txt"
  kill -TERM "$pg"
  wait "$pg"; same "$label: exit code" "$EXIT_TERM" "$?"
  same "$label: the ledger" "tests/r.test.sh fail tests/r.test.sh pass" "$(rows_of "$repo")"
  contains "$label: says that the fail was recorded" "recorded 1 failed suite" "$(cat "$tmp/$label.out")"
}

# one_case LABEL SIGNAL WANT_RC: start a run in a process group of its own, interrupt it once both suites are running
one_case() {
  local label="$1" sig="$2" want_rc="$3" repo pg n pids="" began free_alive=unset
  repo="$tmp/repo-$label"; git init -q -b main "$repo"
  git -C "$repo" config user.email t@example.com; git -C "$repo" config user.name t; git -C "$repo" config commit.gpgsign false
  mkdir -p "$repo/tests" "$repo/kit/bin/checks"
  cp "$src/tests/run.sh" "$repo/tests/"
  cp "$src/kit/bin/lib.sh" "$repo/kit/bin/"; cp "$src/kit/bin/checks/check-lock.pl" "$src/kit/bin/checks/check-ledger" "$repo/kit/bin/checks/"
  for n in "${SUITE_NAMES[@]}"; do
    printf '#!/usr/bin/env bash\ntrap "trap \\\"\\\" TERM; sleep %s; exit" TERM\nsleep %s &\necho $! >%s/%s-child-%s\necho $$ >%s/%s-pid-%s\nn=0; while [ ! -e %s/never ] && [ $n -lt %s ]; do sleep %s; n=$((n+1)); done\n' \
      "$SLOW_END_SECONDS" "$CHILD_SECONDS" "$tmp" "$label" "$n" "$tmp" "$label" "$n" "$tmp" "$GATE_TICKS" "$TICK" >"$repo/tests/$n.test.sh"
  done
  git -C "$repo" add -A; git -C "$repo" commit -qm c
  mkdir -p "$tmp/runtmp-$label"
  cd "$repo" || return 1
  TMPDIR="$tmp/runtmp-$label" perl -e "$OWN_GROUP" bash tests/run.sh --record >"$tmp/$label.out" 2>"$tmp/$label.err" & pg=$!
  cd "$tmp" || return 1
  started_pids="$started_pids $pg"
  for n in "${SUITE_NAMES[@]}"; do wait_file "$tmp/$label-pid-$n"; wait_file "$tmp/$label-child-$n"; pids="$pids $(cat "$tmp/$label-pid-$n") $(cat "$tmp/$label-child-$n")"; done
  started_pids="$started_pids $pids"
  # shellcheck disable=SC2086  # a list of PIDs
  same "$label: every suite and child runs before the signal" $((${#SUITE_NAMES[@]} * $PROCS_PER_SUITE)) "$(how_many_alive $pids)"
  lock_free && { echo "  $label: the lock is free while the run holds it"; fails=$((fails+1)); }
  case "$sig" in INT) kill -INT -- "-$pg" ;; HUP) kill -HUP -- "-$pg" ;; *) kill -TERM "$pg" ;; esac
  # the first moment the lock is seen free, every suite and child must already be gone
  began=$SECONDS
  until lock_free; do
    [ $((SECONDS - began)) -lt "$STATE_TIMEOUT" ] || { echo "  $label: the lock was never freed"; fails=$((fails+1)); break; }
    sleep "$TICK"
  done
  # shellcheck disable=SC2086
  free_alive="$(how_many_alive $pids)"
  same "$label: processes still running when the lock was first free" 0 "$free_alive"
  wait "$pg"; same "$label: exit code" "$want_rc" "$?"
  # shellcheck disable=SC2086
  same "$label: processes running after the run exited" 0 "$(how_many_alive $pids)"
  same "$label: the run's temp folders are gone" 0 "$(find "$tmp/runtmp-$label" -mindepth 1 -type d | wc -l | tr -d ' ')"
  same "$label: the stopped suites have no row" "" "$(rows_of "$repo")"
  contains "$label: says that no pass was recorded" "recorded 0 passed suite" "$(cat "$tmp/$label.out")"
}

# finished_case: three suites; the first ends at once but leaves a child in its group (so its group number is still in use), the other two wait on a gate. After the first suite is gone, INT must
# signal the two that run and never the finished one, whose group number may have been reused. BASH_ENV turns on xtrace in every
# run.sh, which then prints each command to the error file, so the `kill -TERM -- -PID` lines say which groups were signalled.
# SHELLOPTS=xtrace would do that too, but a Mac's sh is bash 3.2 in POSIX mode: it adds `posix` to an exported SHELLOPTS, and
# the run.sh it starts then refuses its own `< <(...)`.
finished_case() {
  local label=finished repo pg n pids="" began first trace
  repo="$tmp/repo-$label"; git init -q -b main "$repo"
  git -C "$repo" config user.email t@example.com; git -C "$repo" config user.name t; git -C "$repo" config commit.gpgsign false
  mkdir -p "$repo/tests" "$repo/kit/bin/checks"
  cp "$src/tests/run.sh" "$repo/tests/"
  cp "$src/kit/bin/lib.sh" "$repo/kit/bin/"; cp "$src/kit/bin/checks/check-lock.pl" "$src/kit/bin/checks/check-ledger" "$repo/kit/bin/checks/"
  printf '#!/usr/bin/env bash\nsleep %s &\nps -o pgid= -p $$ | tr -d " " >%s/%s-pid-first\n' "$CHILD_SECONDS" "$tmp" "$label" >"$repo/tests/first.test.sh"
  for n in "${WAITING_NAMES[@]}"; do
    printf '#!/usr/bin/env bash\nps -o pgid= -p $$ | tr -d " " >%s/%s-pid-%s\nn=0; while [ ! -e %s/never ] && [ $n -lt %s ]; do sleep %s; n=$((n+1)); done\n' \
      "$tmp" "$label" "$n" "$tmp" "$GATE_TICKS" "$TICK" >"$repo/tests/$n.test.sh"
  done
  git -C "$repo" add -A; git -C "$repo" commit -qm c
  mkdir -p "$tmp/runtmp-$label"
  cd "$repo" || return 1
  echo 'set -x' >"$tmp/$label.trace.sh"
  BASH_ENV="$tmp/$label.trace.sh" TMPDIR="$tmp/runtmp-$label" perl -e "$OWN_GROUP" bash tests/run.sh >"$tmp/$label.out" 2>"$tmp/$label.err" & pg=$!
  cd "$tmp" || return 1
  started_pids="$started_pids $pg"
  wait_file "$tmp/$label-pid-first"; first="$(cat "$tmp/$label-pid-first")"
  for n in "${WAITING_NAMES[@]}"; do wait_file "$tmp/$label-pid-$n"; pids="$pids $(cat "$tmp/$label-pid-$n")"; done
  started_pids="$started_pids $first $pids"
  began=$SECONDS
  while alive "$first"; do   # its group is gone once its .rc file is written: the wrapper that writes it is the leader
    [ $((SECONDS - began)) -lt "$STATE_TIMEOUT" ] || { echo "  $label: the first suite did not end"; fails=$((fails+1)); break; }
    sleep "$TICK"
  done
  kill -INT -- "-$pg"
  wait "$pg"; same "$label: exit code" "$EXIT_INT" "$?"
  trace="$(/usr/bin/grep -E 'kill -(TERM|KILL) -- -[0-9]+' "$tmp/$label.err")"
  lacks "$label: the finished suite's group is not signalled" "-- -$first" "$trace"
  for n in $pids; do contains "$label: a running suite's group is signalled" "-- -$n" "$trace"; done
}

one_case int INT "$EXIT_INT"
one_case hup HUP "$EXIT_HUP"
one_case term TERM "$EXIT_TERM"
finished_case
recorded_case
slow_case
refused_case
exit "$fails"
