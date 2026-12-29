#!/usr/bin/env bash
# tests/run.sh runs at most AGENT_KIT_SUITE_JOBS suites at a time (default: the CPU cores online). Fixture repo and
# suites are made up; each suite stamps start, waits for a gate file of its own, then stamps end, all into one file.
# No timing decides a result: the test waits for stamps (bounded polls), never for a fixed sleep.
# Covered: a cap of 2 over six gated suites holds exactly two while the gates are shut, never has more than two running
# and all six pass; a cap of 1 the same with one; a value that is not a positive whole number exits 2 and runs nothing;
# with no value every suite runs.
source "$(dirname "$0")/../lib/lib.sh"
readonly EXIT_USAGE=2
readonly SUITE_COUNT=6
readonly CAP=2
readonly STAMPS_PER_SUITE=2
readonly BAD_VALUES=(0 -1 abc 1.5 "" " 2" 08x)
readonly MAX_OVERLAP_ALLOWED=2
readonly TICK=0.1
readonly STATE_TIMEOUT=60
readonly GATE_TICKS=600
readonly OBSERVE_SECONDS=1   # a secondary look at a runner that is at its cap; a correct runner cannot fail it
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"
bg_pids=""
cleanup() {
  open_gates
  local p
  for p in $bg_pids; do wait "$p" 2>/dev/null; done
  "$src/kit/bin/stages/scratch-clean" "$tmp" >/dev/null 2>&1
}
open_gates() { local i=1; while [ "$i" -le "$SUITE_COUNT" ]; do touch "$tmp/gate-$i"; i=$((i+1)); done; }
trap cleanup EXIT
export HOME="$tmp/home"; mkdir -p "$HOME"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
unset AGENT_KIT_PROJECT AGENT_KIT_CHECK_LOCK AGENT_KIT_CHECK_LOCK_PERL AGENT_KIT_SUITE_JOBS
export AGENT_KIT_CHECK_LOCK_DIR="$tmp/lock"
stamps="$tmp/stamps"
repo="$tmp/repo"; git init -q -b main "$repo"
git -C "$repo" config user.email t@example.com; git -C "$repo" config user.name t; git -C "$repo" config commit.gpgsign false
mkdir -p "$repo/tests" "$repo/kit/bin"
cp "$src/tests/run.sh" "$repo/tests/"
cp "$src/kit/bin/lib.sh" "$src/kit/bin/checks/check-lock.pl" "$src/kit/bin/checks/check-ledger" "$repo/kit/bin/"
i=1
while [ "$i" -le "$SUITE_COUNT" ]; do
  printf '#!/usr/bin/env bash\necho "start %s" >>%s\nn=0; while [ ! -e %s/gate-%s ] && [ $n -lt %s ]; do sleep %s; n=$((n+1)); done\necho "end %s" >>%s\n' \
    "$i" "$stamps" "$tmp" "$i" "$GATE_TICKS" "$TICK" "$i" "$stamps" >"$repo/tests/s$i.test.sh"
  i=$((i+1))
done
git -C "$repo" add -A; git -C "$repo" commit -qm c
# max_running FILE: the most suites that were between start and end at one moment
max_running() { awk '$1 == "start" {n++; if (n > m) m = n} $1 == "end" {n--} END {print m + 0}' "$1"; }
passes() { printf '%s\n' "$1" | /usr/bin/grep -c '^pass '; }
count_of() { local n; n="$(/usr/bin/grep -c "^$1 " "$stamps" 2>/dev/null)"; echo "${n:-0}"; }   # count_of start|end
# wait_count WORD N: until at least N lines of WORD are stamped; a failure after STATE_TIMEOUT seconds
wait_count() {
  local began=$SECONDS
  while [ "$(count_of "$1")" -lt "$2" ]; do
    [ $((SECONDS - began)) -lt "$STATE_TIMEOUT" ] || { echo "  timed out waiting for $2 $1 stamp(s), have $(count_of "$1")"; fails=$((fails+1)); return 1; }
    sleep "$TICK"
  done
}

# gated_run CAP LABEL: a run under cap CAP whose suites each wait for their gate; the test opens the gates one at a time
gated_run() {
  local cap="$1" label="$2" k bg
  rm -f "$stamps" "$tmp"/gate-* "$tmp/run.out" "$tmp/run.rc"
  ( cd "$repo" && AGENT_KIT_SUITE_JOBS=$cap tests/run.sh >"$tmp/run.out" 2>&1; echo $? >"$tmp/run.rc" ) & bg=$!; bg_pids="$bg_pids $bg"
  wait_count start "$cap"
  # the runner is at its cap: $cap suites started and every one is held at its gate; no further suite may start
  sleep "$OBSERVE_SECONDS"
  same "$label: started while the gates are shut" "$cap" "$(count_of start)"
  same "$label: finished while the gates are shut" 0 "$(count_of end)"
  k=1
  while [ "$k" -le "$SUITE_COUNT" ]; do
    wait_count start "$k"
    touch "$tmp/gate-$k"
    wait_count end "$k"
    k=$((k+1))
  done
  wait "$bg"
  check "$label: exit" 0 "$(cat "$tmp/run.rc" 2>/dev/null)"
  check "$label: all pass" "$SUITE_COUNT" "$(passes "$(cat "$tmp/run.out")")"
  check "$label: stamps" $((SUITE_COUNT * STAMPS_PER_SUITE)) "$(wc -l <"$stamps" | tr -d ' ')"
}
same() { [ "$2" = "$3" ] || { echo "  $1: want [$2], got [$3]"; fails=$((fails+1)); }; }

gated_run "$CAP" "cap $CAP"
[ "$(max_running "$stamps")" -le "$MAX_OVERLAP_ALLOWED" ] || { echo "  cap $CAP: $(max_running "$stamps") suites ran at once"; fails=$((fails+1)); }
check "cap $CAP: two ran at once" "$CAP" "$(max_running "$stamps")"

gated_run 1 "cap 1"
check "cap 1: one at a time" 1 "$(max_running "$stamps")"

for bad in "${BAD_VALUES[@]}"; do
  rm -f "$stamps"
  out="$(cd "$repo" && AGENT_KIT_SUITE_JOBS=$bad tests/run.sh 2>&1)"; rc=$?
  check "bad value [$bad]: exit" "$EXIT_USAGE" "$rc"
  contains "bad value [$bad]: names the variable" AGENT_KIT_SUITE_JOBS "$out"
  [ ! -e "$stamps" ] || { echo "  bad value [$bad]: a suite ran"; fails=$((fails+1)); }
done

rm -f "$stamps"; open_gates
out="$(cd "$repo" && tests/run.sh 2>&1)"; rc=$?
check "default: exit" 0 "$rc"
check "default: every suite runs" "$SUITE_COUNT" "$(passes "$out")"
exit "$fails"
