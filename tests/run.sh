#!/usr/bin/env bash
# Run every tracked suite, tests/<area>/*.test.sh, in parallel; print each suite's result in order; exit 1 if any fails.
# Arguments name suites or area folders (tests/tracker runs that area). tests/live/ calls real services: it runs only
# when named, and bin/release-gate names it at a tag push.
# --record (anywhere in the arguments): each suite's result goes to the check ledger (kit/bin/checks/check-ledger) soon
# after the suite ends, while others run: a pass as pass, FAIL and SKIP as fail, PENDING not at all. One ledger call runs at a
# time, in the background, for the suites of one result that ended since the previous call (fails first), so a run that is cut
# off keeps what ended before. Rows are written at the HEAD the run started on, and only from a worktree that is clean, at that
# HEAD, when the call is made: once a call is refused (a dirty tree, a moved HEAD, any other failure) the run records no more
# passes, since suites that ran meanwhile may have read other files. Fails still count, or an older pass would stay valid: when
# the suites are over, one last call records the FAIL and SKIP suites that have no row yet. A suite that left no exit code by
# then (its wrapper died) is a fail too; in an interrupted run it gets no row. The closing message says how many passes were
# recorded, why recording stopped, and which fails were recorded after that or not at all. The exit code is the test result
# either way.
# One run at a time on the machine: run.sh takes the check lock of kit/bin/lib.sh (check_lock_run, check-lock.pl: the same
# lock file and AGENT_KIT_CHECK_LOCK, _DIR, _TIMEOUT, _POLL, _PERL, _RUN_LIMIT as a project's check, so a kit run and a check never
# overlap) and runs itself again under it, after the arguments are checked. A run that waited prints the runner's
# `check lock: waiting for PID <n>` and `check lock: waited <N>s` on stderr. A lock failure (timeout, no Perl, lock file
# not openable) exits 2 and runs no suite; so does a run stopped at AGENT_KIT_CHECK_LOCK_RUN_LIMIT. Unless the caller set
# that, a run of more than FEW_SUITES suites gets SUITE_LIMIT_SECONDS for each: every suite of a release takes hours. AGENT_KIT_CHECK_LOCK=off runs without the lock. While it holds the lock the run
# gives each suite a private lock folder of its own (AGENT_KIT_CHECK_LOCK_DIR), so a check-commit, test-first or nested
# run.sh that a suite starts never waits on this run or on another suite; a suite that sets its own folder keeps it. The --record clean check runs after the
# lock is taken, so a run that waited records at the HEAD it ran on.
# Each result line ends with the suite's wall time in whole seconds, from its own start to its end (the suite is the second
# field; a reader takes that field, never the rest of the line). Four words, protocol RESULT_PROTOCOL, which bin/release-gate reads:
#   pass <suite> <N>s     exit 0
#   FAIL <suite> <N>s     any other exit; its log follows, indented
#   SKIP <suite> <N>s     something the suite needs is not on this computer, and nothing it did run failed: it printed
#                         `suite-incomplete: REASON` lines and exits 77 (tests/results/incomplete.sh). The reasons follow, indented. No
#                         pass: the run exits 1. A 77 without a reason is a FAIL, and a reason with exit 0 is still a SKIP.
#   PENDING <suite> <N>s  a tests/linux-*.test.sh suite that did not fail on another system. Those count on Linux only: this is
#                         neither a pass nor red, and it is not recorded.
# At most AGENT_KIT_SUITE_JOBS suites run at a time (default: the CPU cores online, `getconf _NPROCESSORS_ONLN`, else
# FALLBACK_JOBS): starting every suite at once overloaded the machine and made load-sensitive suites fail. A value that is
# not a positive whole number (an empty one included) exits 2 before any suite runs. Output order, the pass/FAIL lines,
# the exit code and --record do not depend on the cap.
# One suite may run AGENT_KIT_SUITE_RUN_LIMIT seconds (default SUITE_RUN_LIMIT_SECONDS, 0 for none; a value that is no whole
# number exits 2). Each suite runs under check-lock.pl on a lock file of its own, only for the limit of that runner: a suite
# that hangs is stopped alone, with all it started, its log says so, it is a FAIL, and the others go on. Without perl there is
# no such limit.
# An interrupted run stops its own suites before it gives up the lock. Each suite runs in a process group of its own (perl
# setpgrp, no job control), so a suite's child processes are reached with it. On INT, HUP or TERM the run that holds the lock
# starts no more suites, sends TERM to every suite group it started that has not finished (no .rc file yet), waits up to STOP_WAIT_SECONDS for them to end, then
# sends KILL and says so on stderr. With --record it then records the suites that had finished before the signal (never one
# that the stop ended), the last call for fails included, waiting at most RECORD_STOP_WAIT_SECONDS in all. It removes its temp folder and exits 130 (INT), 129 (HUP) or
# 143 (TERM). A ledger call ignores INT, HUP and TERM: check-ledger rewrites its file in place when it drops old rows, and a
# call that a signal cut off there would lose other rows. The
# first run.sh forwards INT, HUP and TERM to the group that holds the lock job and exits with the same code once that group is
# empty, so the lock is free only after the suites are gone. A run without perl has no groups: it signals each suite's own
# PID only. KILL cannot be caught, so stop a run with INT, TERM or HUP to the run, never KILL to one of its processes. KILL to the
# whole lock job group or to the outer run.sh alone leaves the suites running with the lock held until the last one ends. KILL to
# the inner run.sh alone makes check-lock.pl see its child end and release the lock while the suites still run, so another run
# can overlap them.
set -uo pipefail
readonly RECORD_FLAG=--record
readonly LEDGER=kit/bin/checks/check-ledger
readonly SUITES_GLOB='tests/*.test.sh'   # a git pathspec: its * also matches /, so it finds tests/<area>/*.test.sh
readonly LIVE_DIR=tests/live/
readonly LIB=kit/bin/lib.sh
readonly LOCKED_VAR=AGENT_KIT_SUITES_LOCKED   # set for the second run of this script, the one that holds the lock
readonly PRIVATE_LOCK_SUBDIR=lock
readonly SUITE_RUN_LIMIT_VAR=AGENT_KIT_SUITE_RUN_LIMIT
readonly SUITE_RUN_LIMIT_SECONDS=1800   # the slowest suite takes about 12 minutes on a slow computer
readonly FEW_SUITES=45 SUITE_LIMIT_SECONDS=60   # up to FEW_SUITES the limit of the check lock holds, 45 minutes
readonly EXIT_NO_LIB=2
readonly EXIT_USAGE=2
# shellcheck disable=SC2034  # bin/release-gate reads this line in the tag's own copy
readonly RESULT_PROTOCOL=2
# shellcheck disable=SC2034  # bin/release-gate reads this line in the tag's own copy: --record records as suites end
readonly RECORD_PROTOCOL=1
readonly EXIT_INCOMPLETE=77   # the same number and mark as in tests/results/incomplete.sh
readonly INCOMPLETE_LINE='^suite-incomplete: .*[^[:space:]]'
readonly LINUX_SYSTEM=Linux
readonly LINUX_SUITES_GLOB='tests/linux-*.test.sh'
readonly WORD_PASS=pass WORD_FAIL=FAIL WORD_SKIP=SKIP WORD_PENDING=PENDING
readonly RESULT_PASS=pass RESULT_FAIL=fail   # what check-ledger calls them
readonly CALL_LOG=record.log CALL_RC=record.rc   # in the run's temp folder; a suite's files there have __ in their names
readonly MAX_LOST_CALLS=2   # a ledger call that ends without an exit code is made again, until this many did
readonly RECORD_STOP_WAIT_SECONDS=60   # an interrupted run waits this long for the running ledger call and the ones still due
readonly JOBS_VAR=AGENT_KIT_SUITE_JOBS
readonly FALLBACK_JOBS=4   # when the core count cannot be read
readonly POOL_POLL_SECONDS=0.2
readonly STOP_WAIT_SECONDS=10   # an interrupted run waits this long for its suites to end on TERM, then sends KILL
readonly KILL_WAIT_SECONDS=10   # and this long after KILL before it gives up waiting
readonly EXIT_HUNGUP=129
readonly EXIT_INTERRUPTED=130
readonly EXIT_TERMINATED=143
readonly SECONDS_SUFFIX=s   # a result line ends with the suite's wall time: pass tests/area/x.test.sh 12s
# perl: INT must not stay ignored (a job started with & ignores it), then a process group of its own, then the command
readonly OWN_GROUP_CODE='$SIG{INT} = "DEFAULT"; setpgrp(0, 0); exec @ARGV'
readonly LOCK_JOB_SCRIPT='source "$1" && check_lock_run "$2"'
# a suite: its own lock folder, its log, its seconds (.sec) and then its .rc file once it has finished (the .rc file marks it
# finished, so it comes last); arguments: suite, out folder, name, lock folder, then for the limit: seconds, perl, check-lock.pl.
# The suite sees the caller's AGENT_KIT_CHECK_LOCK_RUN_LIMIT, not its own limit. The PID in the names is for a suite named twice.
readonly SUITE_SCRIPT='began=$SECONDS; export AGENT_KIT_CHECK_LOCK_DIR="$4"
if [ -n "${7:-}" ]; then
  callers=(env -u AGENT_KIT_CHECK_LOCK_RUN_LIMIT)
  [ -z "${AGENT_KIT_CHECK_LOCK_RUN_LIMIT+x}" ] || callers=(env "AGENT_KIT_CHECK_LOCK_RUN_LIMIT=$AGENT_KIT_CHECK_LOCK_RUN_LIMIT")
  AGENT_KIT_CHECK_LOCK_RUN_LIMIT="$5" "$6" "$7" "$2/$3.limit.$$" 0 1 "$2/$3.limit-status.$$" -- "${callers[@]}" bash "$1" >"$2/$3.log" 2>&1; rc=$?
  ! grep -q "^stopped " "$2/$3.limit-status.$$" 2>/dev/null || echo "run.sh: stopped at the limit of one suite, ${5}s (AGENT_KIT_SUITE_RUN_LIMIT)" >>"$2/$3.log"
else
  bash "$1" >"$2/$3.log" 2>&1; rc=$?
fi
echo $((SECONDS - began)) >"$2/$3.sec"; echo $rc >"$2/$3.rc"'
# A git hook sets GIT_DIR, GIT_INDEX_FILE and friends; fixture repos must never see them (see tests/lib/lib.sh).
for v in $(env | sed -n 's/=.*//;/^GIT_/p'); do unset "$v"; done
self="$(cd "$(dirname "$0")" && pwd)/$(basename "$0")" || exit 1
cd "$(dirname "$0")/.." || exit 1
record=0; names=()
for a in "$@"; do
  if [ "$a" = "$RECORD_FLAG" ]; then record=1; else names+=("$a"); fi
done
# Only suites git knows (committed or staged): an untracked test on disk, red while a slice is in progress,
# must not block someone else's commit. Run it by name, or with bash, to try it. Needs the GIT_* loop above.
list=()
if [ "${#names[@]}" -gt 0 ]; then
  for a in "${names[@]}"; do
    if [ -d "$a" ]; then
      while IFS= read -r t; do list+=("$t"); done < <(git ls-files -- "${a%/}/*.test.sh")
    else
      list+=("$a")
    fi
  done
  [ "${#list[@]}" -gt 0 ] || { echo "run.sh: no tracked suite in ${names[*]}" >&2; exit 1; }
else
  while IFS= read -r t; do
    case "$t" in "$LIVE_DIR"*) ;; *) list+=("$t") ;; esac
  done < <(git ls-files -- "$SUITES_GLOB")
  [ "${#list[@]}" -gt 0 ] || { echo "run.sh: git lists no $SUITES_GLOB" >&2; exit 1; }
fi
if [ -n "${AGENT_KIT_SUITE_JOBS+set}" ]; then
  jobs_cap="$AGENT_KIT_SUITE_JOBS"
  case "$jobs_cap" in
    ''|*[!0-9]*|0*) echo "run.sh: $JOBS_VAR must be a positive whole number, got '$jobs_cap'" >&2; exit "$EXIT_USAGE" ;;
  esac
else
  jobs_cap="$(getconf _NPROCESSORS_ONLN 2>/dev/null)"
  case "$jobs_cap" in ''|*[!0-9]*|0*) jobs_cap="$FALLBACK_JOBS" ;; esac
fi
suite_limit="${!SUITE_RUN_LIMIT_VAR:-$SUITE_RUN_LIMIT_SECONDS}"
case "$suite_limit" in *[!0-9]*) echo "run.sh: $SUITE_RUN_LIMIT_VAR must be a whole number of seconds, got '$suite_limit'" >&2; exit "$EXIT_USAGE" ;; esac
if [ -z "${!LOCKED_VAR:-}" ]; then
  [ "${#list[@]}" -le "$FEW_SUITES" ] || export AGENT_KIT_CHECK_LOCK_RUN_LIMIT="${AGENT_KIT_CHECK_LOCK_RUN_LIMIT:-$(( ${#list[@]} * SUITE_LIMIT_SECONDS ))}"
  # shellcheck source=../kit/bin/lib.sh
  source "$LIB" || { echo "run.sh: cannot read $LIB, which holds the check lock" >&2; exit "$EXIT_NO_LIB"; }
  # exec: a sh that stayed between them (dash) would end on the signal, and the lock would be free before the suites are gone
  locked_cmd="exec $(printf '%q ' env "$LOCKED_VAR=1" bash "$self" "$@")"
  perl="$(lock_perl)"
  if [ -z "$perl" ] || [ ! -x "$perl" ]; then
    check_lock_run "$locked_cmd"   # says why the lock cannot be taken, or runs unlocked when AGENT_KIT_CHECK_LOCK=off
    exit $?
  fi
  # the lock job in a group of its own, so a signal to this run reaches the whole job and nothing else
  "$perl" -e "$OWN_GROUP_CODE" bash -c "$LOCK_JOB_SCRIPT" _ "$LIB" "$locked_cmd" & lock_job=$!
  interrupted=""
  trap 'interrupted=$EXIT_INTERRUPTED; kill -INT -- "-$lock_job" 2>/dev/null' INT
  trap 'interrupted=$EXIT_TERMINATED; kill -TERM -- "-$lock_job" 2>/dev/null' TERM
  trap 'interrupted=$EXIT_HUNGUP; kill -HUP -- "-$lock_job" 2>/dev/null' HUP
  while :; do
    wait "$lock_job"; rc=$?
    kill -0 "$lock_job" 2>/dev/null || break   # a trapped signal ends wait early; the job may still run
  done
  if [ -n "$interrupted" ]; then   # the suites may outlive the job's first process: leave only when the group is empty
    began=$SECONDS
    while kill -0 -- "-$lock_job" 2>/dev/null && [ $((SECONDS - began)) -lt $((STOP_WAIT_SECONDS + KILL_WAIT_SECONDS + RECORD_STOP_WAIT_SECONDS + 1)) ]; do
      sleep "$POOL_POLL_SECONDS"
    done
    exit "$interrupted"
  fi
  exit "$rc"
fi
unset "$LOCKED_VAR"
why_not=""
if [ "$record" -eq 1 ]; then
  start_head="$(git rev-parse --verify --quiet HEAD)" || why_not="no HEAD commit"
  [ -n "$why_not" ] || [ -z "$(git status --porcelain)" ] || why_not="the worktree was not clean when the run started (untracked files count)"
  [ -n "$why_not" ] || [ -x "$LEDGER" ] || why_not="no $LEDGER here"
fi
record_on=0; { [ "$record" -eq 0 ] || [ -n "$why_not" ]; } || record_on=1
out="$(mktemp -d)"; trap 'rm -rf "$out"' EXIT
# source lib.sh for lock_perl, which finds the perl that makes a suite's process group
# shellcheck source=../kit/bin/lib.sh
source "$LIB" || { echo "run.sh: cannot read $LIB" >&2; exit "$EXIT_NO_LIB"; }
group_perl="$(lock_perl)"; { [ -n "$group_perl" ] && [ -x "$group_perl" ]; } || group_perl=""
limit_runner="$(kit_tool "$LIB_LOCK_RUNNER")"; [ -f "$limit_runner" ] || limit_runner=""
pids=()   # the process (and group) id of every suite started
pid_names=()   # the name of each, in the same order: its .rc file in $out marks it finished
# suite_alive PID: the suite's group still has a process (a suite's child counts), or its PID when there are no groups
suite_alive() { if [ -n "$group_perl" ]; then kill -0 -- "-$1" 2>/dev/null; else kill -0 "$1" 2>/dev/null; fi; }
suite_signal() { if [ -n "$group_perl" ]; then kill "-$1" -- "-$2" 2>/dev/null; else kill "-$1" "$2" 2>/dev/null; fi; }
# stop_suites: TERM to every suite started, then KILL after STOP_WAIT_SECONDS; returns when none is left (or after the bounds)
stop_suites() {
  local p i alive began=$SECONDS sig=TERM killed=0
  trap '' INT TERM HUP   # a second signal (the lock runner forwards one too) must not restart this
  while :; do
    alive=0; i=0
    for p in ${pids[@]+"${pids[@]}"}; do
      [ -e "$out/${pid_names[i]}.rc" ] && { i=$((i+1)); continue; }   # finished: its group may be gone and its number reused
      suite_alive "$p" && { alive=1; suite_signal "$sig" "$p"; }
      i=$((i+1))
    done
    [ "$alive" -eq 1 ] || return 0
    if [ "$killed" -eq 0 ] && [ $((SECONDS - began)) -ge "$STOP_WAIT_SECONDS" ]; then
      echo "run.sh: suites still running ${STOP_WAIT_SECONDS}s after TERM; sending KILL" >&2
      sig=KILL; killed=1; began=$SECONDS
    elif [ "$killed" -eq 1 ] && [ $((SECONDS - began)) -ge "$KILL_WAIT_SECONDS" ]; then
      echo "run.sh: suites still running ${KILL_WAIT_SECONDS}s after KILL; giving up" >&2
      return 0
    fi
    sleep "$POOL_POLL_SECONDS"
  done
}
system="$(uname -s)"
# result_word SUITE NAME: the word of the suite's result line, from its exit code and its log
result_word() {
  local rc said=0
  rc="$(cat "$out/$2.rc" 2>/dev/null)"
  ! grep -q "$INCOMPLETE_LINE" "$out/$2.log" 2>/dev/null || said=1
  case "$rc" in
    0) ;;
    "$EXIT_INCOMPLETE") [ "$said" -eq 1 ] || { echo "$WORD_FAIL"; return; } ;;
    *) echo "$WORD_FAIL"; return ;;
  esac
  # shellcheck disable=SC2254  # the glob is meant
  case "$1" in $LINUX_SUITES_GLOB) [ "$system" = "$LINUX_SYSTEM" ] || { echo "$WORD_PENDING"; return; } ;; esac
  if [ "$said" -eq 1 ]; then echo "$WORD_SKIP"; else echo "$WORD_PASS"; fi
}
# Recording. A suite is named by its index in $list, which is also its index in $pids and $pid_names.
words=()      # its result word, once read
recorded=()   # RESULT_PASS or RESULT_FAIL, set only when the call that wrote it exited 0
finished_at_stop=()   # 1 for a suite that had finished when the run was stopped
stopping=0
suites_over=0   # 1 once the run has waited for every suite: one without an exit code has ended too
call_busy=0; call_pid=""; call_result=""; call_indexes=(); lost_calls=0
record_wanted="$record_on"   # 0 when the run may record nothing at all
call_refused=0   # 1 from a refused call until the last call for fails is started
last_call=0      # 1 once that call has its turn
why_last=""      # why it wrote nothing
late_fails=0     # the fails it recorded
# suite_ended INDEX: the suite's result may be recorded (-s: the .rc file exists a moment before its number is in it)
# No bare `return` here: called from a trap, bash gives it the status from before the trap, not that of the test before it.
suite_ended() {
  if [ "$stopping" -eq 1 ]; then [ -n "${finished_at_stop[$1]:-}" ]
  else [ "$suites_over" -eq 1 ] || [ -s "$out/${pid_names[$1]}.rc" ]
  fi
}
# due_result INDEX: sets due to the result the suite still needs a row for, or to nothing
due_result() {
  due=""
  # a named suite that is not there has no inputs to record, and check-ledger would refuse the whole call
  [ -z "${recorded[$1]:-}" ] && [ -f "${list[$1]}" ] && suite_ended "$1" || return 0
  [ -n "${words[$1]:-}" ] || words[$1]="$(result_word "${list[$1]}" "${pid_names[$1]}")"
  case "${words[$1]}" in
    "$WORD_PASS") due="$RESULT_PASS" ;;
    "$WORD_FAIL" | "$WORD_SKIP") due="$RESULT_FAIL" ;;
  esac
}
# recording_failed WHY: no more calls, but for the one last call for fails after a call that was refused or lost
recording_failed() {
  record_on=0
  if [ "$last_call" -eq 1 ]; then why_last="$1"; else why_not="$1"; fi
}
# record_reap: take the outcome of the ledger call, if it has ended
record_reap() {
  local i
  [ "$call_busy" -eq 1 ] || return 0
  if [ ! -s "$out/$CALL_RC" ]; then
    kill -0 "${call_pid:-$!}" 2>/dev/null && return 0
    if [ ! -s "$out/$CALL_RC" ]; then
      lost_calls=$((lost_calls+1))
      [ "$lost_calls" -lt "$MAX_LOST_CALLS" ] || { call_refused=1; recording_failed "the ledger call ended without a result"; }
      call_busy=0; return 0
    fi
  fi
  if [ "$(cat "$out/$CALL_RC")" = 0 ]; then
    for i in "${call_indexes[@]}"; do recorded[i]="$call_result"; done
    [ "$last_call" -eq 0 ] || late_fails=${#call_indexes[@]}
  else
    call_refused=1; recording_failed "$(cat "$out/$CALL_LOG")"
  fi
  call_busy=0
}
# record_next: when no call runs, start one for the suites of one result that ended and are not recorded yet. Fails come
# first: an older pass of the same files must not outlive them.
record_next() {
  local want i paths wanted=("$RESULT_FAIL" "$RESULT_PASS")
  [ "$record_on" -eq 1 ] && [ "$call_busy" -eq 0 ] || return 0
  [ "$last_call" -eq 0 ] || wanted=("$RESULT_FAIL")
  for want in "${wanted[@]}"; do
    call_indexes=(); paths=(); i=0
    while [ "$i" -lt "${#pids[@]}" ]; do
      due_result "$i"
      [ "$due" != "$want" ] || { call_indexes+=("$i"); paths+=("${list[i]}"); }
      i=$((i+1))
    done
    [ "${#call_indexes[@]}" -gt 0 ] || continue
    : >"$out/$CALL_RC"; call_result="$want"; call_pid=""; call_busy=1
    # ignored signals stay ignored in check-ledger and what it runs: a stop must not cut off its write
    ( trap '' INT TERM HUP PIPE
      "$LEDGER" record --rev "$start_head" --result "$want" "${paths[@]}" >"$out/$CALL_LOG" 2>&1
      echo $? >"$out/$CALL_RC" ) &
    call_pid=$!
    return 0
  done
}
record_tick() { record_reap; record_next; }
# record_drain [DEADLINE]: wait until no call runs and none is due, at most until $SECONDS reaches DEADLINE if given
record_drain() {
  while :; do
    record_tick
    [ "$call_busy" -eq 1 ] || return 0
    if [ -n "${1:-}" ] && [ "$SECONDS" -ge "$1" ]; then
      recording_failed "the ledger call did not end in time; it is left running"
      return 0
    fi
    sleep "$POOL_POLL_SECONDS"
  done
}
# record_finish [DEADLINE]: record what is still due; after a refused call, one more call for the fails
record_finish() {
  record_drain "${1:-}"
  [ "$call_refused" -eq 1 ] && [ "$call_busy" -eq 0 ] || return 0
  if [ -n "${1:-}" ] && [ "$SECONDS" -ge "$1" ]; then return 0; fi
  last_call=1; record_on=1; call_refused=0
  record_drain "${1:-}"
}
# record_report: what is true about this run's rows; says nothing when there was no pass to record and nothing went wrong
record_report() {
  local r i=0 passes=0 rows=0 left=0
  while [ "$record_wanted" -eq 1 ] && [ "$i" -lt "${#pids[@]}" ]; do
    due_result "$i"
    [ "$due" != "$RESULT_FAIL" ] || left=$((left+1))
    i=$((i+1))
  done
  for r in ${recorded[@]+"${recorded[@]}"}; do
    rows=$((rows+1)); [ "$r" != "$RESULT_PASS" ] || passes=$((passes+1))
  done
  if [ -z "$why_not" ]; then
    { [ "$passes" -eq 0 ] && [ "$stopping" -eq 0 ]; } || echo "run.sh: recorded $passes passed suite(s) in the ledger"
  elif [ "$rows" -gt 0 ]; then
    echo "run.sh: recorded $passes passed suite(s) in the ledger; recording stopped early: $why_not"
  else
    echo "run.sh: nothing recorded: $why_not"
  fi
  [ "$late_fails" -eq 0 ] || echo "run.sh: recorded $late_fails failed suite(s) after that"
  [ "$left" -eq 0 ] ||
    echo "run.sh: $left failed suite(s) not recorded, so an older pass of theirs may still count: ${why_last:-$why_not}"
}
# interrupted_exit CODE: suites are stopped first, then what had finished before is recorded; the exit frees the lock
interrupted_exit() {
  local i=0
  trap '' INT TERM HUP PIPE   # PIPE: the reader of the output may be gone, and a message must not end the run before it records
  while [ "$i" -lt "${#pids[@]}" ]; do
    [ ! -s "$out/${pid_names[i]}.rc" ] || finished_at_stop[i]=1
    i=$((i+1))
  done
  stopping=1
  stop_suites
  if [ "$record" -eq 1 ]; then record_finish $((SECONDS + RECORD_STOP_WAIT_SECONDS)); record_report; fi
  exit "$1"
}
# suites_running: a suite that was started has no result yet and still has its process
suites_running() {
  local i=0
  while [ "$i" -lt "${#pids[@]}" ]; do
    [ -s "$out/${pid_names[i]}.rc" ] || ! kill -0 "${pids[i]}" 2>/dev/null || return 0
    i=$((i+1))
  done
  return 1
}
trap 'interrupted_exit "$EXIT_INTERRUPTED"' INT
trap 'interrupted_exit "$EXIT_TERMINATED"' TERM
trap 'interrupted_exit "$EXIT_HUNGUP"' HUP
# the pool: a suite's .rc file exists once it has finished; start the next when fewer than jobs_cap are unfinished
started=()
for t in "${list[@]}"; do
  n="${t//\//__}"   # the whole path: two areas may hold suites of the same name
  while :; do
    running=0
    for s in ${started[@]+"${started[@]}"}; do [ -e "$out/$s.rc" ] || running=$((running+1)); done
    [ "$running" -lt "$jobs_cap" ] && break
    record_tick
    sleep "$POOL_POLL_SECONDS"
  done
  started+=("$n")
  if [ -n "$group_perl" ]; then
    "$group_perl" -e "$OWN_GROUP_CODE" bash -c "$SUITE_SCRIPT" _ "$t" "$out" "$n" "$out/$PRIVATE_LOCK_SUBDIR/$n" "$suite_limit" "$group_perl" "$limit_runner" &
  else
    bash -c "$SUITE_SCRIPT" _ "$t" "$out" "$n" "$out/$PRIVATE_LOCK_SUBDIR/$n" &
  fi
  pids+=("$!"); pid_names+=("$n")
done
while [ "$record_on" -eq 1 ] && suites_running; do record_tick; sleep "$POOL_POLL_SECONDS"; done
wait "${pids[@]}"
suites_over=1
status=0
for t in "${list[@]}"; do
  n="${t//\//__}"
  secs="$(cat "$out/$n.sec" 2>/dev/null)"; secs="${secs:-0}"
  word="$(result_word "$t" "$n")"
  echo "$word $t ${secs}$SECONDS_SUFFIX"
  case "$word" in
    "$WORD_FAIL") sed 's/^/  /' "$out/$n.log"; status=1 ;;
    "$WORD_SKIP") grep "$INCOMPLETE_LINE" "$out/$n.log" | sed 's/^/  /'; status=1 ;;
    "$WORD_PENDING") grep "$INCOMPLETE_LINE" "$out/$n.log" | sed 's/^/  /' ;;
  esac
done
if [ "$record" -eq 1 ]; then record_finish; record_report; fi
exit "$status"
