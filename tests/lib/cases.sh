#!/usr/bin/env bash
# Sourced by a suite that runs its cases side by side. case_slot waits until fewer than CASES_AT_ONCE of the PIDs in $case_pids
# run; the suite calls it before it starts a case in the background, then adds the case's PID to $case_pids.
# Two suites started about 60 cases at once: with a slow tool in each case that used up the memory of the machine.
# CASES_AT_ONCE is AGENT_KIT_SUITE_JOBS when that is a positive whole number, never above CASES_AT_ONCE_MAX, and the most
# without it or with any other value. tests/run.sh runs that many suites at a time, so it also bounds how many cases they add up to.
readonly CASES_AT_ONCE_MAX=6
readonly WHOLE_NUMBER_RE='^[1-9][0-9]*$'
cases_wanted="${AGENT_KIT_SUITE_JOBS:-}"
# a number too large for the shell makes the comparison fail, which leaves the most
if ! { [[ "$cases_wanted" =~ $WHOLE_NUMBER_RE ]] && [ "$cases_wanted" -lt "$CASES_AT_ONCE_MAX" ] 2>/dev/null; }; then
  cases_wanted=$CASES_AT_ONCE_MAX
fi
readonly CASES_AT_ONCE="$cases_wanted"
readonly CASE_POLL_SECONDS=0.2
case_pids=""
case_slot() {   # bash 3.2 has no `wait -n`, so poll
  local pid alive count
  while :; do
    alive=""; count=0
    for pid in $case_pids; do
      if kill -0 "$pid" 2>/dev/null; then alive="$alive $pid"; count=$((count + 1)); fi
    done
    case_pids="$alive"
    [ "$count" -lt "$CASES_AT_ONCE" ] && return 0
    sleep "$CASE_POLL_SECONDS"
  done
}
