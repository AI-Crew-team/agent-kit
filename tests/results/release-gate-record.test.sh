#!/usr/bin/env bash
# bin/release-gate and a runner that records as it goes (its tests/run.sh holds RECORD_PROTOCOL): the gate runs it with
# --record and records nothing itself, so a push that is stopped midway keeps the passes. A tag with an older runner gets no
# --record and the gate records its results, as before. Fixture repos and suites are made up; bounded polls on state.
source "$(dirname "$0")/../lib/lib.sh"
readonly NO_COMMIT=0000000000000000000000000000000000000000
readonly TICK=0.1
readonly STATE_TIMEOUT=60
readonly GATE_TICKS=1200
readonly ALL_AT_ONCE=2
readonly PROTOCOL=2   # RESULT_PROTOCOL of tests/run.sh
readonly SECONDS_SHOWN=3s   # the time on a stub result line
readonly ONE=tests/one.test.sh TWO=tests/two.test.sh
readonly OWN_GROUP='$SIG{INT} = "DEFAULT"; setpgrp(0, 0); exec @ARGV'   # perl: a group of its own, INT not ignored
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; pg=""
cleanup() {
  [ -z "$pg" ] || kill -KILL -- "-$pg" 2>/dev/null
  : >"$tmp/gate-open"   # ends a suite that outlived its run
  "$src/kit/bin/stages/scratch-clean" "$tmp" >/dev/null 2>&1
}
trap cleanup EXIT
export HOME="$tmp/home"; mkdir -p "$HOME" "$tmp/t"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
unset AGENT_KIT_PROJECT AGENT_KIT_CHECK_LOCK AGENT_KIT_CHECK_LOCK_PERL AGENT_KIT_LEDGER_NOW AGENT_KIT_SUITE_JOBS AGENT_KIT_SUITE_RUN_LIMIT AGENT_KIT_CHECK_LOCK_RUN_LIMIT AGENT_KIT_RELEASE_ALL_HERE
export AGENT_KIT_CHECK_LOCK_DIR="$tmp/lock"
same() { [ "$2" = "$3" ] || { echo "  $1: want [$2], got [$3]"; fails=$((fails+1)); }; }

new_repo() {   # new_repo DIR: bin/release-gate and the ledger
  repo="$tmp/$1"; git init -q -b main "$repo"
  git -C "$repo" config user.email t@example.com; git -C "$repo" config user.name t; git -C "$repo" config commit.gpgsign false
  mkdir -p "$repo/bin" "$repo/tests" "$repo/kit/bin/checks"
  cp "$src/bin/release-gate" "$repo/bin/"; cp "$src/kit/bin/checks/check-ledger" "$repo/kit/bin/checks/"
}
commit_tag() { git -C "$repo" add -A; git -C "$repo" commit -qm "$1"; git -C "$repo" tag "$1"; }
line_of() { printf 'refs/tags/%s %s refs/tags/%s %s\n' "$1" "$(git -C "$repo" rev-parse HEAD)" "$1" "$NO_COMMIT"; }
rows() { ( cd "$repo" && kit/bin/checks/check-ledger list ) | awk -F'\t' '{ print $1 " " $3 }' | sort | tr '\n' ' ' | sed 's/ $//'; }

# --- the real runner: a push stopped while its second suite runs keeps the first pass ---------------------------------------
new_repo real
cp "$src/tests/run.sh" "$repo/tests/"; cp "$src/kit/bin/lib.sh" "$repo/kit/bin/"; cp "$src/kit/bin/checks/check-lock.pl" "$repo/kit/bin/checks/"
printf '#!/usr/bin/env bash\nexit 0\n' >"$repo/$ONE"
printf '#!/usr/bin/env bash\nn=0; while [ ! -e %s/gate-open ] && [ $n -lt %s ]; do sleep %s; n=$((n+1)); done\n' "$tmp" "$GATE_TICKS" "$TICK" >"$repo/$TWO"
commit_tag v1
line_of v1 >"$tmp/stdin"
cd "$repo" || exit 1
AGENT_KIT_SUITE_JOBS="$ALL_AT_ONCE" TMPDIR="$tmp/t" perl -e "$OWN_GROUP" bash bin/release-gate <"$tmp/stdin" >"$tmp/gate.out" 2>&1 & pg=$!
cd "$tmp" || exit 1
began=$SECONDS
until [ -n "$(rows)" ]; do
  [ $((SECONDS - began)) -lt "$STATE_TIMEOUT" ] || { echo "  no row while the second suite runs"; fails=$((fails+1)); break; }
  sleep "$TICK"
done
kill -TERM -- "-$pg"   # the whole push, as a stopped terminal does
wait "$pg"
began=$SECONDS
while kill -0 -- "-$pg" 2>/dev/null; do
  [ $((SECONDS - began)) -lt "$STATE_TIMEOUT" ] || { echo "  the stopped push left processes behind"; fails=$((fails+1)); break; }
  sleep "$TICK"
done
same "stopped push: the ledger" "$ONE pass" "$(rows)"
: >"$tmp/gate-open"
out="$(cd "$repo" && TMPDIR="$tmp/t" bin/release-gate <"$tmp/stdin" 2>&1)"; rc=$?
check "the next push" 0 "$rc"
contains "the next push runs the second suite" "pass $TWO " "$out"; lacks "and not the first again" "pass $ONE " "$out"
same "the next push: one row per suite" "$ONE pass $TWO pass" "$(rows)"

# --- the limits of the real runner at a release ------------------------------------------------------------------------------
# one suite more than the limit of a single check covers, but GitHub passed one of them: only those that run here count
new_repo limits
cp "$src/tests/run.sh" "$repo/tests/"; cp "$src/kit/bin/lib.sh" "$repo/kit/bin/"; cp "$src/kit/bin/checks/check-lock.pl" "$repo/kit/bin/checks/"
few="$(sed -n 's/^readonly FEW_SUITES=\([0-9]*\) .*/\1/p' "$src/tests/run.sh")"
[ -n "$few" ] || { echo "  limits: no FEW_SUITES in tests/run.sh"; fails=$((fails+1)); few=1; }
printf '#!/usr/bin/env bash\necho "${AGENT_KIT_CHECK_LOCK_RUN_LIMIT:-default}" >%s/limit\n' "$tmp" >"$repo/$ONE"
n=0; while [ "$n" -lt "$few" ]; do printf '#!/usr/bin/env bash\n' >"$repo/tests/more$n.test.sh"; n=$((n+1)); done
printf 'tests/more0.test.sh\ttext\n' >"$repo/bin/linux-suites.tsv"
printf '#!/usr/bin/env bash\nprintf "tests/more0.test.sh\\tlink\\n"\n' >"$repo/bin/github-passes"; chmod +x "$repo/bin/github-passes"
commit_tag v1
out="$(cd "$repo" && line_of v1 | TMPDIR="$tmp/t" bin/release-gate 2>&1)"; rc=$?
check "limits: the push" 0 "$rc"
same "limits: the whole run's limit counts only the suites that run here" default "$(cat "$tmp/limit" 2>/dev/null)"
# a suite stopped at its limit refuses the push: a fail in the ledger, and no record of the release
new_repo hung
cp "$src/tests/run.sh" "$repo/tests/"; cp "$src/kit/bin/lib.sh" "$repo/kit/bin/"; cp "$src/kit/bin/checks/check-lock.pl" "$repo/kit/bin/checks/"
printf '#!/usr/bin/env bash\nexit 0\n' >"$repo/$ONE"
# it ends with 0 when it is told to stop, which is no pass either
printf '#!/usr/bin/env bash\ntrap "exit 0" TERM\nn=0; while [ $n -lt %s ]; do sleep %s; n=$((n+1)); done\n' "$GATE_TICKS" "$TICK" >"$repo/$TWO"
commit_tag v1
out="$(cd "$repo" && line_of v1 | AGENT_KIT_SUITE_RUN_LIMIT=1 TMPDIR="$tmp/t" bin/release-gate 2>&1)"; rc=$?
check "a stopped suite: the push is refused" 1 "$rc"
contains "a stopped suite: it is a FAIL" "FAIL $TWO " "$out"; contains "a stopped suite: the reason" "stopped at the limit of one suite" "$out"
same "a stopped suite: the ledger" "$ONE pass $TWO fail" "$(rows)"
[ -z "$(/bin/ls "$repo/.git/agent-kit/releases" 2>/dev/null)" ] || { echo "  a stopped suite: the release has a record"; fails=$((fails+1)); }

# --- which runner gets --record: stubs that print passes and record nothing ------------------------------------------------
# stub_case DIR LINE WANT_ARGS WANT_ROWS
stub_case() {
  new_repo "$1"
  printf '#!/usr/bin/env bash\nreadonly RESULT_PROTOCOL=%s\n%s\necho "$*" >%s/%s.args\nfor t in "$@"; do case "$t" in --*) ;; *) echo "pass $t %s" ;; esac; done\n' \
    "$PROTOCOL" "$2" "$tmp" "$1" "$SECONDS_SHOWN" >"$repo/tests/run.sh"
  chmod +x "$repo/tests/run.sh"; echo '# one' >"$repo/$ONE"; commit_tag v1
  out="$(cd "$repo" && line_of v1 | TMPDIR="$tmp/t" bin/release-gate 2>&1)"; rc=$?
  check "$1: the push" 0 "$rc"
  same "$1: the runner's arguments" "$3" "$(cat "$tmp/$1.args")"
  same "$1: what the gate recorded" "$4" "$(rows)"
}
stub_case records 'readonly RECORD_PROTOCOL=1' "--record $ONE" ""
stub_case older ':' "$ONE" "$ONE pass"

exit "$fails"
