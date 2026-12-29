#!/usr/bin/env bash
# tests/run.sh ends each result line with the suite's wall time: `pass <suite> <N>s` and `FAIL <suite> <N>s`, N in whole seconds,
# measured from the suite's start to its end. The suite stays the second field. Fixture repo and suites are made up; one suite
# sleeps SLEEP_SECONDS, so its time is at least that. --record still records the passed suites by name, times left out.
source "$(dirname "$0")/../lib/lib.sh"
readonly SLEEP_SECONDS=2
readonly TIME_LINE_RE='^[0-9]+s$'
readonly TIME_FIELD=3
readonly SUITE_FIELD=2
readonly LINE_FIELDS=3
readonly UNSET_SECS=99
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
unset AGENT_KIT_PROJECT AGENT_KIT_LEDGER_NOW AGENT_KIT_SUITE_JOBS
export AGENT_KIT_CHECK_LOCK_DIR="$tmp/lock"
repo="$tmp/repo"; git init -q -b main "$repo"
g() { git -C "$repo" "$@"; }
g config user.email t@example.com; g config user.name t; g config commit.gpgsign false
mkdir -p "$repo/tests" "$repo/kit/bin"
cp "$src/tests/run.sh" "$repo/tests/"; mkdir -p "$repo/kit/bin/checks"; cp "$src/kit/bin/lib.sh" "$repo/kit/bin/"; cp "$src/kit/bin/checks/check-ledger" "$src/kit/bin/checks/check-lock.pl" "$repo/kit/bin/checks/"
printf '#!/usr/bin/env bash\nsleep %s\nexit 0\n' "$SLEEP_SECONDS" >"$repo/tests/slow.test.sh"
printf '#!/usr/bin/env bash\nsleep %s\necho red-log\nexit 1\n' "$SLEEP_SECONDS" >"$repo/tests/red.test.sh"
printf '#!/usr/bin/env bash\nexit 0\n' >"$repo/tests/fast.test.sh"
g add -A; g commit -qm c1
run() { ( cd "$repo" && tests/run.sh "$@" 2>&1 ); }
# field LINE N: the Nth space-separated field
field() { awk -v n="$2" '{print $n}' <<<"$1"; }

out="$(run)"; rc=$?; check "a red run exits 1" 1 "$rc"
slow="$(/usr/bin/grep '^pass tests/slow.test.sh' <<<"$out")"
red="$(/usr/bin/grep '^FAIL tests/red.test.sh' <<<"$out")"
fast="$(/usr/bin/grep '^pass tests/fast.test.sh' <<<"$out")"
[ -n "$slow" ] || { echo "  no pass line for the slow suite: $out"; fails=$((fails+1)); }
is_time() { /usr/bin/grep -Eq "$TIME_LINE_RE" <<<"$1"; }
is_time "$(field "$slow" $TIME_FIELD)"; check "pass line: the third field is <N>s" 0 "$?"
check "pass line: the suite is the second field" "tests/slow.test.sh" "$(field "$slow" $SUITE_FIELD)"
check "pass line: nothing after the time" "$LINE_FIELDS" "$(awk '{print NF}' <<<"$slow")"
is_time "$(field "$red" $TIME_FIELD)"; check "FAIL line: the third field is <N>s" 0 "$?"
check "FAIL line: the suite is the second field" "tests/red.test.sh" "$(field "$red" $SUITE_FIELD)"
is_time "$(field "$fast" $TIME_FIELD)"; check "a fast suite has a time too" 0 "$?"
secs="$(field "$slow" $TIME_FIELD)"; secs="${secs%s}"
[ "${secs:-0}" -ge "$SLEEP_SECONDS" ] || { echo "  slow suite: want at least ${SLEEP_SECONDS}s, got '$slow'"; fails=$((fails+1)); }
secs="$(field "$red" $TIME_FIELD)"; secs="${secs%s}"
[ "${secs:-0}" -ge "$SLEEP_SECONDS" ] || { echo "  red suite: want at least ${SLEEP_SECONDS}s, got '$red'"; fails=$((fails+1)); }
contains "the red suite's log still follows, indented" "  red-log" "$out"

# a suite's time starts at its own start: with one job at a time the second suite does not count the first one's seconds
out="$(AGENT_KIT_SUITE_JOBS=1 run tests/slow.test.sh tests/fast.test.sh)"
fast="$(/usr/bin/grep '^pass tests/fast.test.sh' <<<"$out")"
secs="$(field "$fast" $TIME_FIELD)"; secs="${secs%s}"
[ "${secs:-$UNSET_SECS}" -lt "$SLEEP_SECONDS" ] || { echo "  fast suite counted the slow one's time: $fast"; fails=$((fails+1)); }

# --record still records the passed suites by name
out="$(run --record)"; rc=$?; check "--record: a red run still exits 1" 1 "$rc"
contains "--record: says what it recorded" "run.sh: recorded 2 passed suite" "$out"
missing="$( cd "$repo" && kit/bin/checks/check-ledger missing tests/slow.test.sh tests/fast.test.sh tests/red.test.sh | tr '\n' ' ' | sed 's/ $//')"
[ "$missing" = "tests/red.test.sh" ] || { echo "  --record: want only the red suite missing, got [$missing]"; fails=$((fails+1)); }

exit "$fails"
