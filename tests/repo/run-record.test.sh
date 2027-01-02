#!/usr/bin/env bash
# tests/run.sh --record: each suite's result goes to the check ledger soon after the suite ends, while others run, at the
# HEAD the run started on. Only a worktree that is clean, at that HEAD, is recorded; from the first refused call on the run
# records nothing and says why. The exit code is the test result either way. Fixture repo and suites are made up.
source "$(dirname "$0")/../lib/lib.sh"
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
unset AGENT_KIT_PROJECT AGENT_KIT_LEDGER_NOW
readonly NAMED_SUITES=2   # a and c, run by name below
repo="$tmp/repo"; git init -q -b main "$repo"
g() { git -C "$repo" "$@"; }
g config user.email t@example.com; g config user.name t; g config commit.gpgsign false
mkdir -p "$repo/tests" "$repo/kit/bin"
cp "$src/tests/run.sh" "$repo/tests/"; mkdir -p "$repo/kit/bin/checks"; cp "$src/kit/bin/lib.sh" "$repo/kit/bin/"; cp "$src/kit/bin/checks/check-ledger" "$src/kit/bin/checks/check-lock.pl" "$repo/kit/bin/checks/"
printf '#!/usr/bin/env bash\nexit 0\n' >"$repo/tests/a.test.sh"
printf '#!/usr/bin/env bash\nexit 1\n' >"$repo/tests/b.test.sh"
g add -A; g commit -qm c1
a=tests/a.test.sh; b=tests/b.test.sh
run() { ( cd "$repo" && tests/run.sh "$@" 2>&1 ); }
miss() { ( cd "$repo" && kit/bin/checks/check-ledger missing "$@" 2>/dev/null ) | tr '\n' ' ' | sed 's/ $//'; }
rows() { ( cd "$repo" && kit/bin/checks/check-ledger list ) | grep -c .; }

# without --record nothing is written
out="$(run)"; rc=$?; check "a red run" 1 "$rc"
same() { [ "$2" = "$3" ] || { echo "  $1: want [$2], got [$3]"; fails=$((fails+1)); }; }
same "no --record: no pass recorded" "$a $b" "$(miss $a $b)"

# --record: the passed suite is recorded, the red one is not, the exit code is the result
out="$(run --record)"; rc=$?; check "--record: a red run still exits 1" 1 "$rc"
contains "--record: the run prints its results" "pass $a" "$out"; contains "--record: the red suite" "FAIL $b" "$out"
contains "--record: says what it recorded" "run.sh: recorded 1 passed suite" "$out"
same "--record: only the passed suite has a pass" "$b" "$(miss $a $b)"

# every suite green: --record leaves nothing missing, one row per suite in one call
printf '#!/usr/bin/env bash\nexit 0\n' >"$repo/tests/b.test.sh"; g commit -qam "b green"
out="$(run --record)"; rc=$?; check "--record: a green run" 0 "$rc"
same "--record on a green clean tree: missing prints nothing" "" "$(miss $a $b)"

# named suites with --record, the flag after the names: only those run and only those are recorded
printf '#!/usr/bin/env bash\nexit 0\n' >"$repo/tests/c.test.sh"; g add -A; g commit -qm "c"
before="$(rows)"
out="$(run $a tests/c.test.sh --record)"; rc=$?; check "--record after names" 0 "$rc"
lacks "--record is not taken for a suite" "FAIL --record" "$out"; lacks "named: b does not run" "$b" "$out"
same "named: a and c have a pass" "" "$(miss $a tests/c.test.sh)"
same "named: one row each for a and c" "$((before + NAMED_SUITES))" "$(rows)"

# a dirty worktree at the start: the run goes on, nothing is recorded, the reason is printed
before="$(rows)"
echo note >>"$repo/tests/c.test.sh"
out="$(run --record)"; rc=$?; check "dirty: the exit code is the result" 0 "$rc"
contains "dirty: says nothing was recorded" "run.sh: nothing recorded" "$out"
contains "dirty: says why" "not clean" "$out"
same "dirty: no row written" "$before" "$(rows)"
g checkout -q -- tests/c.test.sh
echo scratch >"$repo/untracked.txt"
out="$(run --record)"; rc=$?; check "untracked: the exit code is the result" 0 "$rc"
contains "untracked: says nothing was recorded" "run.sh: nothing recorded" "$out"
same "untracked: no row written" "$before" "$(rows)"
rm "$repo/untracked.txt"

# a red run with a dirty tree still exits 1
echo note >>"$repo/tests/c.test.sh"
printf '#!/usr/bin/env bash\nexit 1\n' >"$repo/tests/a.test.sh"
out="$(run --record)"; rc=$?; check "dirty and red: exits 1" 1 "$rc"
g checkout -q -- tests/c.test.sh tests/a.test.sh

# HEAD moves during the run (a suite commits): the passes belong to the old HEAD, so nothing is recorded
printf '#!/usr/bin/env bash\ngit -C "$(dirname "$0")/.." commit -q --allow-empty -m moved\n' >"$repo/tests/d.test.sh"
g add -A; g commit -qm "d moves HEAD"
before="$(rows)"
out="$(run --record tests/d.test.sh)"; rc=$?; check "moved HEAD: the exit code is the result" 0 "$rc"
contains "moved HEAD: says nothing was recorded" "run.sh: nothing recorded" "$out"
same "moved HEAD: no row written" "$before" "$(rows)"

# area folders: a folder argument runs that area; two areas may hold suites of the same name; tests/live/ runs only by name
mkdir -p "$repo/tests/x" "$repo/tests/y" "$repo/tests/live"
printf '#!/usr/bin/env bash\nexit 0\n' >"$repo/tests/x/same.test.sh"
printf '#!/usr/bin/env bash\necho y-said-no; exit 1\n' >"$repo/tests/y/same.test.sh"
printf '#!/usr/bin/env bash\nexit 0\n' >"$repo/tests/live/net.test.sh"
g add -A; g commit -qm areas
out="$(run tests/x)"; rc=$?; check "a folder argument" 0 "$rc"
contains "a folder runs its suite" "pass tests/x/same.test.sh" "$out"; lacks "a folder runs only that area" "tests/y/" "$out"
out="$(run tests/x/)"; rc=$?; check "a folder argument with a slash" 0 "$rc"
out="$(run)"; rc=$?; check "the full run is red through y" 1 "$rc"
contains "same name in x passes" "pass tests/x/same.test.sh" "$out"; contains "same name in y fails" "FAIL tests/y/same.test.sh" "$out"
contains "y's own log is shown" "y-said-no" "$out"
lacks "the full run leaves tests/live/ out" "tests/live/" "$out"
out="$(run tests/live)"; rc=$?; check "tests/live/ runs when named" 0 "$rc"; contains "live by name" "pass tests/live/net.test.sh" "$out"
out="$(run tests/nowhere)"; rc=$?; check "a folder with no suite" 1 "$rc"


# --- a suite that lacks a tool says so and exits 77: it is SKIP, never a pass, and the run is not green -----------------------
readonly INCOMPLETE_LINE='suite-incomplete: no such tool here'
readonly RC_INCOMPLETE=77
only() { git -C "$repo" rm -rqf tests/a.test.sh tests/b.test.sh tests/c.test.sh tests/d.test.sh tests/x tests/y tests/live; }
suite() { mkdir -p "$(dirname "$repo/$1")"; printf '#!/usr/bin/env bash\n%s\n' "$2" >"$repo/$1"; }   # suite PATH BODY
only
suite tests/good.test.sh 'exit 0'
suite tests/lacks.test.sh "echo '$INCOMPLETE_LINE'; exit $RC_INCOMPLETE"
g add -A; g commit -qm "a suite that lacks a tool"
good=tests/good.test.sh; lacking=tests/lacks.test.sh
out="$(run --record)"; rc=$?; check "incomplete: the run is not green" 1 "$rc"
contains "incomplete: its own word" "SKIP $lacking " "$out"; lacks "incomplete: no pass line" "pass $lacking" "$out"
contains "incomplete: the reason is shown" "  $INCOMPLETE_LINE" "$out"
contains "incomplete: the sibling passes" "pass $good " "$out"
same "incomplete: only the sibling has a pass" "$lacking" "$(miss $good $lacking)"

# an earlier pass of the same files does not outlive a later incomplete or red run
( cd "$repo" && kit/bin/checks/check-ledger record $lacking ) >/dev/null 2>&1
same "a pass from a machine with the tool" "" "$(miss $lacking)"
run --record $lacking >/dev/null
same "the later incomplete run takes it away" "$lacking" "$(miss $lacking)"
suite tests/red.test.sh 'exit 1'; g add -A; g commit -qm red
( cd "$repo" && kit/bin/checks/check-ledger record tests/red.test.sh ) >/dev/null 2>&1
run --record tests/red.test.sh >/dev/null
same "a later red run takes a pass away" tests/red.test.sh "$(miss tests/red.test.sh)"

# 77 alone is a count of failures; the word skip in a log is no protocol; a suite that says it is incomplete and exits 0 is not a pass
suite tests/bare.test.sh "exit $RC_INCOMPLETE"
suite tests/words.test.sh 'echo "SKIP: nothing to see"; exit 0'
suite tests/forgot.test.sh "echo '$INCOMPLETE_LINE'; exit 0"
suite tests/both.test.sh "echo '$INCOMPLETE_LINE'; exit 1"
suite tests/empty.test.sh "echo 'suite-incomplete: '; exit $RC_INCOMPLETE"
g add -A; g commit -qm protocol
out="$(run)"
contains "77 without a reason is a failure" "FAIL tests/bare.test.sh " "$out"
contains "77 with an empty reason is a failure" "FAIL tests/empty.test.sh " "$out"
contains "a log that says SKIP and exits 0 is a pass" "pass tests/words.test.sh " "$out"
contains "incomplete with exit 0 is SKIP" "SKIP tests/forgot.test.sh " "$out"
contains "a failure wins over a missing tool" "FAIL tests/both.test.sh " "$out"

# tests/linux-*.test.sh count on Linux only: elsewhere a good end is PENDING, not a pass, not red and not recorded
for system in Darwin Linux; do
  mkdir -p "$tmp/$system"; printf '#!/bin/sh\necho %s\n' "$system" >"$tmp/$system/uname"; chmod +x "$tmp/$system/uname"
done
run_on() { local system="$1"; shift; ( cd "$repo" && PATH="$tmp/$system:$PATH" tests/run.sh "$@" 2>&1 ); }   # run_on SYSTEM ARG...
suite tests/linux-part.test.sh "echo '$INCOMPLETE_LINE'; exit $RC_INCOMPLETE"; suite tests/linux-all.test.sh 'exit 0'; suite tests/linux-red.test.sh 'exit 1'
g add -A; g commit -qm "linux suites"
before="$(rows)"
out="$(run_on Darwin --record tests/linux-part.test.sh tests/linux-all.test.sh)"; rc=$?; check "Linux suites on a Mac: not red" 0 "$rc"
contains "Mac: an incomplete Linux suite is pending" "PENDING tests/linux-part.test.sh " "$out"
contains "Mac: a green Linux suite is pending too" "PENDING tests/linux-all.test.sh " "$out"
same "Mac: a Linux suite writes no row" "$before" "$(rows)"
out="$(run_on Darwin tests/linux-red.test.sh)"; rc=$?; check "Mac: a red Linux suite is red" 1 "$rc"
out="$(run_on Linux tests/linux-part.test.sh)"; rc=$?; check "on Linux an incomplete Linux suite is not green" 1 "$rc"
contains "on Linux it is SKIP" "SKIP tests/linux-part.test.sh " "$out"

# --- a result is recorded while other suites still run, and a refused call ends the recording for the run -------------------
readonly TICK=0.1
readonly STATE_TIMEOUT=60
readonly GATE_TICKS=1200
readonly ALL_AT_ONCE=3
readonly calls="$tmp/calls"   # the exit code of every record call, one per line
rm -rf "$repo/tests/good.test.sh" "$repo"/tests/*.test.sh
mv "$repo/kit/bin/checks/check-ledger" "$repo/kit/bin/checks/check-ledger.real"
printf '#!/usr/bin/env bash\n"$(dirname "$0")/check-ledger.real" "$@"; rc=$?\n[ "$1" != record ] || echo "$rc" >>%s\nexit "$rc"\n' "$calls" \
  >"$repo/kit/bin/checks/check-ledger"
chmod +x "$repo/kit/bin/checks/check-ledger"
# gated NAME GATE RC: a suite that ends with RC once the file $tmp/GATE exists
gated() { suite "tests/$1.test.sh" "n=0; while [ ! -e $tmp/$2 ] && [ \$n -lt $GATE_TICKS ]; do sleep $TICK; n=\$((n+1)); done; exit $3"; }
# rows_of SUITE: the results of the suite's ledger rows, on one line
rows_of() { ( cd "$repo" && kit/bin/checks/check-ledger list ) | awk -F'\t' -v s="$1" '$1 == s { print $3 }' | tr '\n' ' ' | sed 's/ $//'; }
# wait_until LABEL COMMAND...: poll until the command succeeds
wait_until() {
  local label="$1" began=$SECONDS; shift
  until "$@"; do
    [ $((SECONDS - began)) -lt "$STATE_TIMEOUT" ] || { echo "  timed out: $label"; fails=$((fails+1)); return 1; }
    sleep "$TICK"
  done
}
has_rows() { [ -n "$(rows_of "$1")" ]; }
was_refused() { /usr/bin/grep -qv '^0$' "$calls" 2>/dev/null; }
# start_run SUITE...: `run.sh --record` in the background; its output lands in $tmp/run.out
start_run() { ( cd "$repo" && AGENT_KIT_SUITE_JOBS="$ALL_AT_ONCE" tests/run.sh --record "$@" >"$tmp/run.out" 2>&1 ) & run_pid=$!; }

gated red-now open 1; gated later later 0
g add -A; g commit -qm "a fail while others run"
touch "$tmp/open"
start_run tests/red-now.test.sh tests/later.test.sh
wait_until "a fail is recorded while another suite runs" has_rows tests/red-now.test.sh
same "the red suite is recorded as fail" "fail" "$(rows_of tests/red-now.test.sh)"
same "the running suite has no row" "" "$(rows_of tests/later.test.sh)"
touch "$tmp/later"; wait "$run_pid"; check "the run is red" 1 "$?"
same "the later suite is recorded at the end" "pass" "$(rows_of tests/later.test.sh)"

# midway LABEL WHY CHANGE UNDO: one passes and is recorded, then CHANGE is made while two runs; UNDO follows the refusal,
# before three ends. Nothing after the first pass is recorded.
midway() {
  local label="$1" why="$2" change="$3" undo="$4" out
  rm -f "$calls" "$tmp/$label-two" "$tmp/$label-three"
  gated "$label-one" open 0; gated "$label-two" "$label-two" 0; gated "$label-three" "$label-three" 0
  g add -A; g commit -qm "$label"
  start_run "tests/$label-one.test.sh" "tests/$label-two.test.sh" "tests/$label-three.test.sh"
  wait_until "$label: the first pass is recorded" has_rows "tests/$label-one.test.sh"
  eval "$change"
  touch "$tmp/$label-two"
  wait_until "$label: the next call is refused" was_refused
  eval "$undo"
  touch "$tmp/$label-three"
  wait "$run_pid"; check "$label: the exit code is the result" 0 "$?"
  out="$(cat "$tmp/run.out")"
  same "$label: the pass before it stays" "pass" "$(rows_of "tests/$label-one.test.sh")"
  same "$label: nothing after it" "" "$(rows_of "tests/$label-two.test.sh")$(rows_of "tests/$label-three.test.sh")"
  contains "$label: counts what was recorded" "recorded 1 passed suite" "$out"
  contains "$label: says that it stopped" "recording stopped early" "$out"
  contains "$label: says why" "$why" "$out"
}
midway dirty "not clean" 'echo note >"$repo/dirt.txt"' 'rm "$repo/dirt.txt"'
midway moved "not this worktree's HEAD" 'g commit -q --allow-empty -m moved' 'g reset -q --soft HEAD~1'

# a named suite that is not there fails the run and does not end the recording for the others
out="$(run --record tests/nowhere.test.sh tests/later.test.sh)"; rc=$?; check "a suite that is not there" 1 "$rc"
contains "a suite that is not there: the other is recorded" "recorded 1 passed suite" "$out"
lacks "a suite that is not there: recording goes on" "nothing recorded" "$out"

# --- a refused call ends the recording of passes, never that of fails -------------------------------------------------------
# a suite dirties the tree for a while; a pass ends meanwhile (its call is refused), then a suite with an older pass ends red
g reset -q --hard; rm -f "$calls" "$tmp/clean" "$tmp/red-end"
suite tests/dirtier.test.sh "echo note >$repo/dirt.txt; n=0; while [ ! -e $tmp/clean ] && [ \$n -lt $GATE_TICKS ]; do sleep $TICK; n=\$((n+1)); done; rm $repo/dirt.txt"
suite tests/meanwhile.test.sh "n=0; while [ ! -e $repo/dirt.txt ] && [ \$n -lt $GATE_TICKS ]; do sleep $TICK; n=\$((n+1)); done"
gated goes-red red-end 1
g add -A; g commit -qm "a fail after a refused call"
( cd "$repo" && kit/bin/checks/check-ledger record tests/goes-red.test.sh ) >/dev/null 2>&1; : >"$calls"
same "the red suite has an older pass" "pass" "$(rows_of tests/goes-red.test.sh)"
start_run tests/dirtier.test.sh tests/meanwhile.test.sh tests/goes-red.test.sh
wait_until "the call for the pass is refused" was_refused
touch "$tmp/red-end"; touch "$tmp/clean"; wait "$run_pid"; check "dirty for a while: the run is red" 1 "$?"
out="$(cat "$tmp/run.out")"
same "dirty for a while: the older pass is cancelled" "pass fail" "$(rows_of tests/goes-red.test.sh)"
same "dirty for a while: no pass is recorded" "" "$(rows_of tests/meanwhile.test.sh)$(rows_of tests/dirtier.test.sh)"
contains "dirty for a while: says that it stopped" "not clean" "$out"
contains "dirty for a while: says that the fail was recorded" "recorded 1 failed suite" "$out"
lacks "dirty for a while: no fail is left over" "not recorded" "$out"

# the last call for the fails is refused too: the run says so
suite tests/mover.test.sh "git -C $repo commit -q --allow-empty -m moved; exit 1"
g add -A; g commit -qm "a red suite that moves HEAD"
out="$(run --record tests/mover.test.sh)"; rc=$?; check "refused twice: the run is red" 1 "$rc"
contains "refused twice: nothing recorded" "run.sh: nothing recorded" "$out"
contains "refused twice: says that the fail is not recorded" "1 failed suite(s) not recorded" "$out"

# --- a suite whose wrapper dies writes no .rc file: it is a FAIL and is recorded as one ------------------------------------
suite tests/dies.test.sh "[ ! -e $tmp/die ] || kill -KILL \$(ps -o pgid= -p \$\$)"   # the wrapper leads the group; the parent is the limit's runner
g add -A; g commit -qm "a suite that can kill its wrapper"
run --record tests/dies.test.sh >/dev/null
same "the wrapper lives: a pass" "pass" "$(rows_of tests/dies.test.sh)"
touch "$tmp/die"
out="$(run --record tests/dies.test.sh)"; rc=$?; check "the wrapper dies: the run is red" 1 "$rc"
contains "the wrapper dies: FAIL" "FAIL tests/dies.test.sh " "$out"
same "the wrapper dies: the older pass is cancelled" "pass fail" "$(rows_of tests/dies.test.sh)"

# --- the folder scratch-clean.test.sh makes in the real checkout is no dirt ------------------------------------------------
ignoring="$tmp/ignoring"; git init -q -b main "$ignoring"; cp "$src/.gitignore" "$ignoring/"
git -C "$ignoring" add -A; git -C "$ignoring" -c user.email=t@example.com -c user.name=t commit -qm c
mkdir -p "$ignoring/tests/.scratch-outside.Ab12cd"; touch "$ignoring/tests/.scratch-outside.Ab12cd/keep"
same "the scratch folder leaves the tree clean" "" "$(git -C "$ignoring" status --porcelain)"

exit "$fails"
