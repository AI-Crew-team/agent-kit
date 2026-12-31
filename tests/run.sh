#!/usr/bin/env bash
# Run every tracked suite, tests/<area>/*.test.sh, in parallel; print each suite's result in order; exit 1 if any fails.
# Arguments name suites or area folders (tests/tracker runs that area). tests/live/ calls real services: it runs only
# when named, and bin/release-gate names it at a tag push.
# --record (anywhere in the arguments): then record every passed suite in the check ledger with one kit/bin/checks/check-ledger
# call, and every suite that ended red or incomplete as a fail with a second one, at the HEAD the run started on. Only a worktree that is clean at the start and at the end, at that HEAD, is
# recorded; otherwise run.sh prints why nothing was recorded. The exit code is the test result either way.
# One run at a time on the machine: run.sh takes the check lock of kit/bin/lib.sh (check_lock_run, check-lock.pl: the same
# lock file and AGENT_KIT_CHECK_LOCK, _DIR, _TIMEOUT, _POLL, _PERL as a project's check, so a kit run and a check never
# overlap) and runs itself again under it, after the arguments are checked. A run that waited prints the runner's
# `check lock: waiting for PID <n>` and `check lock: waited <N>s` on stderr. A lock failure (timeout, no Perl, lock file
# not openable) exits 2 and runs no suite; AGENT_KIT_CHECK_LOCK=off runs without the lock. While it holds the lock the run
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
# An interrupted run stops its own suites before it gives up the lock. Each suite runs in a process group of its own (perl
# setpgrp, no job control), so a suite's child processes are reached with it. On INT, HUP or TERM the run that holds the lock
# starts no more suites, sends TERM to every suite group it started that has not finished (no .rc file yet), waits up to STOP_WAIT_SECONDS for them to end, then
# sends KILL and says so on stderr; it removes its temp folder, records nothing, and exits 130 (INT), 129 (HUP) or 143 (TERM). The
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
readonly EXIT_NO_LIB=2
readonly EXIT_USAGE=2
# shellcheck disable=SC2034  # bin/release-gate reads this line in the tag's own copy
readonly RESULT_PROTOCOL=2
readonly EXIT_INCOMPLETE=77   # the same number and mark as in tests/results/incomplete.sh
readonly INCOMPLETE_LINE='^suite-incomplete: .*[^[:space:]]'
readonly LINUX_SYSTEM=Linux
readonly LINUX_SUITES_GLOB='tests/linux-*.test.sh'
readonly WORD_PASS=pass WORD_FAIL=FAIL WORD_SKIP=SKIP WORD_PENDING=PENDING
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
# finished, so it comes last); arguments: suite, out folder, name, lock folder
readonly SUITE_SCRIPT='began=$SECONDS; AGENT_KIT_CHECK_LOCK_DIR="$4" bash "$1" >"$2/$3.log" 2>&1; rc=$?; echo $((SECONDS - began)) >"$2/$3.sec"; echo $rc >"$2/$3.rc"'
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
if [ -z "${!LOCKED_VAR:-}" ]; then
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
    while kill -0 -- "-$lock_job" 2>/dev/null && [ $((SECONDS - began)) -lt $((STOP_WAIT_SECONDS + KILL_WAIT_SECONDS + 1)) ]; do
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
out="$(mktemp -d)"; trap 'rm -rf "$out"' EXIT
# source lib.sh for lock_perl, which finds the perl that makes a suite's process group
# shellcheck source=../kit/bin/lib.sh
source "$LIB" || { echo "run.sh: cannot read $LIB" >&2; exit "$EXIT_NO_LIB"; }
group_perl="$(lock_perl)"; { [ -n "$group_perl" ] && [ -x "$group_perl" ]; } || group_perl=""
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
trap 'stop_suites; exit "$EXIT_INTERRUPTED"' INT
trap 'stop_suites; exit "$EXIT_TERMINATED"' TERM
trap 'stop_suites; exit "$EXIT_HUNGUP"' HUP
# the pool: a suite's .rc file exists once it has finished; start the next when fewer than jobs_cap are unfinished
started=()
for t in "${list[@]}"; do
  n="${t//\//__}"   # the whole path: two areas may hold suites of the same name
  while :; do
    running=0
    for s in ${started[@]+"${started[@]}"}; do [ -e "$out/$s.rc" ] || running=$((running+1)); done
    [ "$running" -lt "$jobs_cap" ] && break
    sleep "$POOL_POLL_SECONDS"
  done
  started+=("$n")
  if [ -n "$group_perl" ]; then
    "$group_perl" -e "$OWN_GROUP_CODE" bash -c "$SUITE_SCRIPT" _ "$t" "$out" "$n" "$out/$PRIVATE_LOCK_SUBDIR/$n" &
  else
    bash -c "$SUITE_SCRIPT" _ "$t" "$out" "$n" "$out/$PRIVATE_LOCK_SUBDIR/$n" &
  fi
  pids+=("$!"); pid_names+=("$n")
done
wait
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
status=0; passed=(); unproven=()
for t in "${list[@]}"; do
  n="${t//\//__}"
  secs="$(cat "$out/$n.sec" 2>/dev/null)"; secs="${secs:-0}"
  word="$(result_word "$t" "$n")"
  echo "$word $t ${secs}$SECONDS_SUFFIX"
  case "$word" in
    "$WORD_PASS") passed+=("$t") ;;
    "$WORD_FAIL") sed 's/^/  /' "$out/$n.log"; unproven+=("$t"); status=1 ;;
    "$WORD_SKIP") grep "$INCOMPLETE_LINE" "$out/$n.log" | sed 's/^/  /'; unproven+=("$t"); status=1 ;;
    "$WORD_PENDING") grep "$INCOMPLETE_LINE" "$out/$n.log" | sed 's/^/  /' ;;
  esac
done
if [ "$record" -eq 1 ]; then
  # check-ledger refuses a worktree that is dirty now or a HEAD that moved during the run; its line says which
  if [ -z "$why_not" ] && [ "${#passed[@]}" -gt 0 ]; then
    if err="$("$LEDGER" record --rev "$start_head" "${passed[@]}" 2>&1)"; then
      echo "run.sh: recorded ${#passed[@]} passed suite(s) in the ledger"
    else
      why_not="$err"
    fi
  fi
  if [ -z "$why_not" ] && [ "${#unproven[@]}" -gt 0 ]; then
    # an older pass of the same files must not outlive this result
    err="$("$LEDGER" record --rev "$start_head" --result fail "${unproven[@]}" 2>&1)" || why_not="$err"
  fi
  [ -z "$why_not" ] || echo "run.sh: nothing recorded: $why_not"
fi
exit "$status"
