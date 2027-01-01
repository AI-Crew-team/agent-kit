#!/usr/bin/env bash
# Sourced by a suite that runs its cases side by side. case_slot waits until fewer than CASES_AT_ONCE of the PIDs in $case_pids
# run; the suite calls it before it starts a case in the background, then adds the case's PID to $case_pids.
# Two suites started about 60 cases at once: with a slow tool in each case that used up the memory of the machine.
# CASES_AT_ONCE is AGENT_KIT_SUITE_JOBS when that is a positive whole number, never above CASES_AT_ONCE_MAX, and the most
# without it or with any other value. tests/run.sh runs that many suites at a time, so it also bounds how many cases they add up to.
# A suite whose cases are functions uses the other three: case_names finds them, case_start starts one, cases_finish waits for all
# and counts what failed. A list that comes out empty and a case that was killed or left early are failures, never a pass.
readonly CASES_AT_ONCE_MAX=6
readonly WHOLE_NUMBER_RE='^[1-9][0-9]*$'
cases_wanted="${AGENT_KIT_SUITE_JOBS:-}"
# a number too large for the shell makes the comparison fail, which leaves the most
if ! { [[ "$cases_wanted" =~ $WHOLE_NUMBER_RE ]] && [ "$cases_wanted" -lt "$CASES_AT_ONCE_MAX" ] 2>/dev/null; }; then
  cases_wanted=$CASES_AT_ONCE_MAX
fi
readonly CASES_AT_ONCE="$cases_wanted"
readonly CASE_POLL_SECONDS=0.2
readonly CASE_TAIL_LINES=5   # of the output of a case that stopped before its end
case_pids=""
CASES_LIMIT=""   # a suite may set its own limit after it sourced this file; one from the environment does not count
case_slot() {   # case_slot [LIMIT]; bash 3.2 has no `wait -n`, so poll
  local pid alive count limit="${1:-$CASES_AT_ONCE}"
  while :; do
    alive=""; count=0
    for pid in $case_pids; do
      if kill -0 "$pid" 2>/dev/null; then alive="$alive $pid"; count=$((count + 1)); fi
    done
    case_pids="$alive"
    [ "$count" -lt "$limit" ] && return 0
    sleep "$CASE_POLL_SECONDS"
  done
}
# case_names PREFIX: the functions whose name starts with PREFIX, one per line. Exit 1, with the reason, when there is none.
case_names() {
  local found
  found="$(compgen -A function "$1")" && [ -n "$found" ] || { echo "  no case: no function starts with $1" >&2; return 1; }
  printf '%s\n' "$found"
}
cases_started=()   # PID:NAME of each case
# case_start DIR NAME COMMAND...: COMMAND beside the others, its output in DIR/NAME. DIR/NAME.done says that it came to its end.
case_start() {
  local case_dir="$1" case_name="$2"; shift; shift
  case_slot "$CASES_LIMIT"
  ( "$@"; : >"$case_dir/$case_name.done" ) >"$case_dir/$case_name" 2>&1 &
  case_pids="$case_pids $!"; cases_started+=("$!:$case_name")
}
# cases_finish DIR: waits for every case, prints the output of each that failed and adds the failures to $fails. A failure is
# a line that starts with two spaces.
cases_finish() {
  local started name count
  [ "${#cases_started[@]}" -gt 0 ] || { echo "  no case was started"; fails=$((fails + 1)); return; }
  for started in "${cases_started[@]}"; do wait "${started%%:*}"; done
  for started in "${cases_started[@]}"; do
    name="${started#*:}"
    count="$(grep -c '^  ' "$1/$name")"
    if [ "${count:-0}" -gt 0 ]; then echo "  -- $name:"; cat "$1/$name"; fails=$((fails + count)); fi
    [ -f "$1/$name.done" ] || { echo "  -- $name: stopped before its end:"; tail -n "$CASE_TAIL_LINES" "$1/$name"; fails=$((fails + 1)); }
  done
  cases_started=()
}
