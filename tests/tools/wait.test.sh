#!/usr/bin/env bash
# kit/bin/stages/wait: return when a process is gone (--pid) or a line of a file matches (--line), whichever comes first.
source "$(dirname "$0")/../lib/lib.sh"
readonly EXIT_TIMEOUT=1
readonly EXIT_USAGE=2
readonly SHORT_TIMEOUT=1
readonly LONG_SLEEP=30
readonly LATER_SECONDS=1
readonly RUN_LIMIT=20
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
w="$src/kit/bin/stages/wait"
run() { out="$(timeout "$RUN_LIMIT" "$w" "$@" 2>&1)"; rc=$?; }
pids=""
bg_sleep() { sleep "$1" & bgpid=$!; pids="$pids $bgpid"; }

# --- --pid ------------------------------------------------------------------------------------------------------------
sh -c 'exit 0' & gone=$!; wait "$gone"
run --pid "$gone" --timeout "$SHORT_TIMEOUT"; check "pid already gone" 0 "$rc"; contains "pid gone: line" "met: pid after" "$out"
bg_sleep "$LONG_SLEEP"; live="$bgpid"
run --pid "$live" --timeout "$SHORT_TIMEOUT"; check "pid still running" "$EXIT_TIMEOUT" "$rc"; contains "pid timeout line" "timeout after" "$out"
kill -0 "$live" 2>/dev/null || { echo "  wait killed the process"; fails=$((fails+1)); }
bg_sleep "$LATER_SECONDS"; soon="$bgpid"
run --pid "$soon" --timeout "$RUN_LIMIT"; check "pid ends while waiting" 0 "$rc"; contains "pid ends: line" "met: pid after" "$out"

# --- --file / --line --------------------------------------------------------------------------------------------------------
printf 'one\nready now\n' >"$tmp/log"
run --file "$tmp/log" --line '^ready'; check "line already there" 0 "$rc"; contains "file met" "met: file after" "$out"
run --file "$tmp/log" --line 'ready|done'; check "extended regex" 0 "$rc"
run --file "$tmp/log" --line '^never$' --timeout "$SHORT_TIMEOUT"; check "no matching line" "$EXIT_TIMEOUT" "$rc"; contains "file timeout line" "timeout after" "$out"
run --file "$tmp/missing" --line 'x' --timeout "$SHORT_TIMEOUT"; check "file never appears" "$EXIT_TIMEOUT" "$rc"
( sleep "$LATER_SECONDS"; printf 'a\nDONE\n' >"$tmp/later" ) & later=$!
run --file "$tmp/later" --line '^DONE$' --timeout "$RUN_LIMIT"; check "file appears later" 0 "$rc"; contains "later: line" "met: file after" "$out"
wait "$later"

# --- both together ------------------------------------------------------------------------------------------------------------
run --pid "$live" --file "$tmp/log" --line '^ready' --timeout "$SHORT_TIMEOUT"; check "both: file met first" 0 "$rc"; contains "both: says file" "met: file" "$out"
run --pid "$gone" --file "$tmp/log" --line '^never$' --timeout "$SHORT_TIMEOUT"; check "both: pid met" 0 "$rc"; contains "both: says pid" "met: pid" "$out"
run --pid "$live" --file "$tmp/log" --line '^never$' --timeout "$SHORT_TIMEOUT"; check "both: neither" "$EXIT_TIMEOUT" "$rc"; contains "both: timeout" "timeout after" "$out"
[ "$(printf '%s\n' "$out" | wc -l | tr -d ' ')" = 1 ] || { echo "  expected one output line, got: $out"; fails=$((fails+1)); }

# --- usage ----------------------------------------------------------------------------------------------------------------------
run; check "no arguments" "$EXIT_USAGE" "$rc"
run --file "$tmp/log"; check "--file without --line" "$EXIT_USAGE" "$rc"
run --line x; check "--line without --file" "$EXIT_USAGE" "$rc"
run --pid abc; check "pid not a number" "$EXIT_USAGE" "$rc"
run --pid "$gone" --timeout soon; check "timeout not a number" "$EXIT_USAGE" "$rc"
run --bogus; check "unknown option" "$EXIT_USAGE" "$rc"
run --pid; check "option without value" "$EXIT_USAGE" "$rc"
run --file "$tmp/log" --line "("; check "invalid regex" "$EXIT_USAGE" "$rc"; contains "invalid regex message" "regex" "$out"
run --help; check "help" 0 "$rc"; contains "help text" "Usage" "$out"

kill "$live" 2>/dev/null; wait "$live" 2>/dev/null
exit "$fails"
