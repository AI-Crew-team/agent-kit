#!/usr/bin/env bash
# Sourced by a suite that runs its cases side by side. case_slot waits until fewer than CASES_AT_ONCE of the PIDs in $case_pids
# run; the suite calls it before it starts a case in the background, then adds the case's PID to $case_pids.
# Two suites started about 60 cases at once: with a slow tool in each case that used up the memory of the machine.
readonly CASES_AT_ONCE=6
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
