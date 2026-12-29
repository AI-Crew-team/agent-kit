#!/usr/bin/env bash
# tests/run.sh --record: after the run, one check-ledger record call for every suite that passed, at the HEAD the run
# started on. Only a worktree that was clean at the start and is clean at the end, at the same HEAD, is recorded; else
# run.sh says why and records nothing. The exit code is the test result either way. Fixture repo and suites are made up.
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
out="$(run --record)"; rc=$?; check "moved HEAD: the exit code is the result" 0 "$rc"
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

exit "$fails"
