#!/usr/bin/env bash
# tests/lib/cases.sh: how many cases a suite runs at a time (AGENT_KIT_SUITE_JOBS, never above the most), every case gets
# its turn, a failed case is still seen, and two suites side by side stay within twice the limit.
source "$(dirname "$0")/../lib/lib.sh"
readonly CASES_LIB="$src/tests/lib/cases.sh"
readonly MOST_PER_SUITE=6
readonly SIDE_BY_SIDE_JOBS=2
readonly SUITES_SIDE_BY_SIDE=2
readonly CASES=15
readonly FAILING_CASE=4
readonly CASE_SECONDS=0.5
readonly UP_TO_THE_MOST="1 2 5 $MOST_PER_SUITE"
readonly ABOVE_THE_MOST="7 64 99999999999999999999"
readonly INVALID_VALUES=('' 0 02 -1 1.5 two 2x ' 2')
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT

# limit_of [VAR=value]: the limit the library picks in a fresh shell that has only that setting of the variable
limit_of() {
  env -u AGENT_KIT_SUITE_JOBS "$@" bash -c 'set -u; source "$1"; echo "$CASES_AT_ONCE"' _ "$CASES_LIB" 2>&1
}
is() { [ "$2" = "$3" ] || { echo "  $1: expected '$2', got '$3'"; fails=$((fails+1)); }; }

is "no variable" "$MOST_PER_SUITE" "$(limit_of)"
for jobs in $UP_TO_THE_MOST; do
  is "the variable set to $jobs" "$jobs" "$(limit_of "AGENT_KIT_SUITE_JOBS=$jobs")"
done
for jobs in $ABOVE_THE_MOST; do
  is "a value above the most, $jobs" "$MOST_PER_SUITE" "$(limit_of "AGENT_KIT_SUITE_JOBS=$jobs")"
done
for jobs in "${INVALID_VALUES[@]}"; do
  is "invalid value [$jobs]" "$MOST_PER_SUITE" "$(limit_of "AGENT_KIT_SUITE_JOBS=$jobs")"
done

# A suite of its own process, as the real ones are. Arguments: library, the folder of running cases (shared between
# suites), its result folder, cases, the failing case, seconds per case.
cat >"$tmp/suite.sh" <<'SUITE'
set -u
source "$1"
running="$2"; res="$3"; suite="${res##*/}"
one_case() {   # number, failing number, seconds
  : >"$running/$suite-$1"
  find "$running" -type f | wc -l | tr -d ' ' >"$res/$1.seen"
  sleep "$3"
  rm "$running/$suite-$1"
  [ "$1" != "$2" ]
}
pids=""
for n in $(seq "$4"); do
  case_slot
  one_case "$n" "$5" "$6" &
  pids="$pids $!"; case_pids="$case_pids $!"
done
n=0
for p in $pids; do n=$((n + 1)); wait "$p" || echo "failed case $n"; done
SUITE

# run_suite NAME RUNNING_DIR: the fixture suite, its cases' records in $tmp/NAME, its output in $tmp/NAME.out
run_suite() {
  mkdir -p "$2" "$tmp/$1"
  AGENT_KIT_SUITE_JOBS="$SIDE_BY_SIDE_JOBS" bash "$tmp/suite.sh" "$CASES_LIB" "$2" "$tmp/$1" "$CASES" "$FAILING_CASE" "$CASE_SECONDS" >"$tmp/$1.out" 2>&1
}
ran() { find "$tmp/$1" -name '*.seen' | wc -l | tr -d ' '; }
most_seen() { cat "$tmp"/$1/*.seen | sort -n | tail -1; }

run_suite alone "$tmp/running-alone"
is "one suite: every case ran" "$CASES" "$(ran alone)"
is "one suite: the most cases at once" "$SIDE_BY_SIDE_JOBS" "$(most_seen alone)"
is "one suite: the failed case is reported, and only it" "failed case $FAILING_CASE" "$(cat "$tmp/alone.out")"

suites=""
for s in $(seq "$SUITES_SIDE_BY_SIDE"); do
  run_suite "side-$s" "$tmp/running-both" &
  suites="$suites $!"
done
for p in $suites; do wait "$p"; done
for s in $(seq "$SUITES_SIDE_BY_SIDE"); do
  is "side by side, suite $s: every case ran" "$CASES" "$(ran "side-$s")"
  is "side by side, suite $s: the failed case is reported" "failed case $FAILING_CASE" "$(cat "$tmp/side-$s.out")"
done
most="$(most_seen 'side-*')"
[ "$most" -le $((SUITES_SIDE_BY_SIDE * SIDE_BY_SIDE_JOBS)) ] || { echo "  side by side: $most cases at once"; fails=$((fails+1)); }

# case_names, case_start and cases_finish, in a suite of their own whose cases are the functions given on stdin.
# Arguments: library, result folder, prefix of the cases.
cat >"$tmp/dispatch.sh" <<'SUITE'
set -uo pipefail
source "$1"
fails=0
eval "$(cat)"
cases="$(case_names "$3")" || exit 1
for f in $cases; do case_start "$2" "$f" "$f"; done
cases_finish "$2"
echo "failures: $fails"
[ "$fails" -eq 0 ]
SUITE
# dispatch LABEL EXIT TEXT CODE [VAR=value]
dispatch() {
  local label="$1" want="$2" text="$3" code="$4" out; shift; shift; shift; shift
  rm -rf "$tmp/res"; mkdir "$tmp/res"
  out="$(env "$@" bash "$tmp/dispatch.sh" "$CASES_LIB" "$tmp/res" c_ 2>&1 <<<"$code")"; check "$label" "$want" $?
  contains "$label" "$text" "$out"
}
readonly GOOD='c_one() { echo fine; }; '
dispatch "cases that pass" 0 "failures: 0" "$GOOD c_two() { false; }"
dispatch "no case is found" 1 "no function starts with c_" 'other() { :; }'
dispatch "a failure line" 1 "failures: 2" "$GOOD c_bad() { echo '  one'; echo '  two'; }"
dispatch "a case that is killed" 1 "c_dead: stopped before its end" "$GOOD c_dead() { echo begun; sh -c 'kill -KILL \$PPID'; }"
dispatch "a case that leaves early with exit 0" 1 "c_gone: stopped before its end" "$GOOD c_gone() { exit 0; }"
out="$(bash -c 'set -u; fails=0; source "$1"; cases_finish "$2"; echo "failures: $fails"' _ "$CASES_LIB" "$tmp" 2>&1)"
contains "nothing was started" "no case was started" "$out"; contains "nothing was started" "failures: 1" "$out"
readonly OWN_LIMIT=3
one="c_@() { : >\"$tmp/own/@\"; ls \"$tmp/own\" | wc -l >\"$tmp/own-seen/@\"; sleep $CASE_SECONDS; rm \"$tmp/own/@\"; }"
code=""; for n in $(seq "$CASES"); do code="$code${one//@/$n}"$'\n'; done
mkdir -p "$tmp/own" "$tmp/own-seen"
dispatch "a limit of the suite's own" 0 "failures: 0" "CASES_LIMIT=$OWN_LIMIT; $code" AGENT_KIT_SUITE_JOBS=1
is "a limit of the suite's own: the most at once" "$OWN_LIMIT" "$(cat "$tmp"/own-seen/* | sort -n | tail -1 | tr -d ' ')"
dispatch "a limit from the environment does not count" 0 "failures: 0" "$GOOD" CASES_LIMIT=0

[ "$fails" -eq 0 ] || exit 1
exit 0
