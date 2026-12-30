#!/usr/bin/env bash
# tests/lib/cases.sh: case_slot lets at most CASES_AT_ONCE cases run at a time, and all of them get their turn.
source "$(dirname "$0")/../lib/lib.sh"
source "$(dirname "$0")/../lib/cases.sh"
readonly CASES=15
readonly CASE_SECONDS=0.5
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
mkdir "$tmp/running" "$tmp/done"
one_case() {
  : >"$tmp/running/$1"
  find "$tmp/running" -type f | wc -l >"$tmp/done/$1"
  sleep "$CASE_SECONDS"
  rm "$tmp/running/$1"
}
pids=""
for n in $(seq "$CASES"); do
  case_slot
  one_case "$n" &
  pids="$pids $!"; case_pids="$case_pids $!"
done
for p in $pids; do wait "$p"; done
check "every case ran" "$CASES" "$(find "$tmp/done" -type f | wc -l | tr -d ' ')"
most="$(cat "$tmp"/done/* | sort -n | tail -1 | tr -d ' ')"
check "the most cases at once" "$CASES_AT_ONCE" "$most"
[ "$fails" -eq 0 ] || exit 1
exit 0
