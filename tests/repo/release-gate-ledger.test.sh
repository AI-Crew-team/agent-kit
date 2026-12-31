#!/usr/bin/env bash
# bin/release-gate asks kit/bin/checks/check-ledger which suites have no valid pass for their key and runs only those on the tag's
# commit, recording each suite that passed. A suite with a pass for its inputs is not run again; a change to one of its inputs, to
# the runner or to a gate runs it again; a red suite refuses the push and records no pass. Fixture repo, suites and a stub runner
# are made up (tests/repo/release-gate.test.sh covers the tag handling itself, and a tag whose commit has no check-ledger).
#
# What the stub runner does (tests/run.sh in the fixture): `run.sh [SUITE...]` runs the named suites, or every tracked
# tests/*.test.sh without arguments; for each it appends `ran SUITE` to the file named by $FAKE_RUN_LOG and prints `pass SUITE 3s`,
# or `FAIL SUITE 3s` for a suite that holds the line `# RED`; it exits 1 when any suite failed. release-gate may call it once for
# the missing suites or once per suite, and may record from its `pass` lines or from its exit code.
source "$(dirname "$0")/../lib/lib.sh"
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
unset AGENT_KIT_PROJECT AGENT_KIT_LEDGER_NOW
export FAKE_RUN_LOG="$tmp/runs.log"; : >"$FAKE_RUN_LOG"
repo="$tmp/repo"; git init -q -b main "$repo"
git -C "$repo" config user.email t@example.com; git -C "$repo" config user.name t; git -C "$repo" config commit.gpgsign false
g() { git -C "$repo" "$@"; }
mkdir -p "$repo/bin" "$repo/tests" "$repo/kit/bin" "$repo/kit/data"
cp "$src/bin/release-gate" "$repo/bin/"
cp -R "$src"/kit/bin/. "$repo/kit/bin/" 2>/dev/null
rm -f "$repo/kit/bin/doctor"   # the tag push runs doctor (tests/repo/release-gate-doctor.test.sh covers it); this fixture has none
cat >"$repo/tests/run.sh" <<'EOF'
#!/usr/bin/env bash
# stub runner
readonly RESULT_PROTOCOL=2
cd "$(dirname "$0")/.." || exit 1
if [ $# -gt 0 ]; then list=("$@"); else list=(); while IFS= read -r t; do list+=("$t"); done < <(git ls-files 'tests/*.test.sh'); fi
rc=0
for t in "${list[@]}"; do
  echo "ran $t" >>"$FAKE_RUN_LOG"
  if grep -q '^# RED$' "$t"; then echo "FAIL $t 3s"; rc=1; else echo "pass $t 3s"; fi
done
exit "$rc"
EOF
chmod +x "$repo/tests/run.sh"
printf '# suite a\n' >"$repo/tests/a.test.sh"
printf '# suite b, it reads kit/data/b.txt\n' >"$repo/tests/b.test.sh"
echo one >"$repo/kit/data/b.txt"; echo readme >"$repo/README"
g add -A; g commit -qm c1; g tag v1

z=0000000000000000000000000000000000000000
push() { ( cd "$repo" && printf '%s\n' "$@" | bin/release-gate 2>&1 ); }
tagpush() { local t="$1"; push "refs/tags/$t $(g rev-parse "$t^{commit}") refs/tags/$t $z"; }   # tagpush TAG: the lines git feeds a pre-push hook
ran() { sort -u "$FAKE_RUN_LOG" | tr '\n' ' ' | sed 's/ $//'; : >"$FAKE_RUN_LOG"; }          # the suites run since the last call, sorted
has_pass() { ( cd "$repo" && kit/bin/checks/check-ledger has "$1" --rev "$2" ); }                     # has_pass SUITE REV
[ -x "$repo/kit/bin/checks/check-ledger" ] || { echo "  fixture: kit/bin/checks/check-ledger is missing in the repo"; fails=$((fails+1)); }

# --- the first tag: nothing has a pass, so both suites run and are recorded --------------------------------------------------------------
out="$(tagpush v1)"; rc=$?; check "first tag, all green" 0 "$rc"
is() { [ "$2" = "$3" ] || { echo "  $1: expected '$2', got '$3'"; fails=$((fails+1)); }; }
is "first tag: both suites run" "ran tests/a.test.sh ran tests/b.test.sh" "$(ran)"
c1="$(g rev-parse v1)"
has_pass tests/a.test.sh "$c1"; check "first tag: a pass is recorded for a" 0 "$?"
has_pass tests/b.test.sh "$c1"; check "first tag: a pass is recorded for b" 0 "$?"

# --- the same files again: a later tag on an empty commit runs nothing -------------------------------------------------------------------
g commit -q --allow-empty -m c2; g tag v2
out="$(tagpush v2)"; rc=$?; check "a tag on a commit with the same files" 0 "$rc"
is "same files: no suite runs" "" "$(ran)"
is "same files: the temporary worktree is gone" 1 "$(g worktree list | wc -l | tr -d ' ')"

# --- one suite's own file changes: only it runs --------------------------------------------------------------------------------------------
printf '# suite a, changed\n' >"$repo/tests/a.test.sh"; g commit -qam c3; g tag v3
out="$(tagpush v3)"; rc=$?; check "a suite file changed" 0 "$rc"
is "a changed: only a runs" "ran tests/a.test.sh" "$(ran)"

# --- a file a suite names changes: that suite runs, the other does not --------------------------------------------------------------------
echo two >"$repo/kit/data/b.txt"; g commit -qam c4; g tag v4
out="$(tagpush v4)"; rc=$?; check "a file b names changed" 0 "$rc"
is "b's input changed: only b runs" "ran tests/b.test.sh" "$(ran)"

# --- an unrelated file changes: nothing runs -------------------------------------------------------------------------------------------------
echo more >>"$repo/README"; g commit -qam c5; g tag v5
out="$(tagpush v5)"; rc=$?; check "an unrelated file changed" 0 "$rc"
is "unrelated: no suite runs" "" "$(ran)"

# --- the runner or a gate changes: every suite runs again ---------------------------------------------------------------------------------
echo '# touched' >>"$repo/tests/run.sh"; g commit -qam c6; g tag v6
out="$(tagpush v6)"; rc=$?; check "the test runner changed" 0 "$rc"
is "runner changed: both suites run" "ran tests/a.test.sh ran tests/b.test.sh" "$(ran)"
# a change to bin/release-gate changes the key of a suite that names it and leaves the key of a suite that does not (the guard set
# is the runner and what it sources, not every file under bin/). Suite c names the gate; it is removed again before the tag.
printf '# suite c, it runs bin/release-gate\n' >"$repo/tests/c.test.sh"; g add tests/c.test.sh; g commit -qm c6b
key_of() { ( cd "$repo" && kit/bin/checks/check-ledger key "$1" ); }                                   # key_of SUITE: at HEAD
ka="$(key_of tests/a.test.sh)"; kb="$(key_of tests/b.test.sh)"; kc="$(key_of tests/c.test.sh)"
echo '# touched' >>"$repo/bin/release-gate"; g commit -qam c6c
kc2="$(key_of tests/c.test.sh)"; is "gate changed: the key of a suite that names it changes" changed "$([ "$kc" != "$kc2" ] && echo changed)"
is "gate changed: the key of a suite that does not name it stays (a)" "$ka" "$(key_of tests/a.test.sh)"
is "gate changed: the key of a suite that does not name it stays (b)" "$kb" "$(key_of tests/b.test.sh)"
g rm -q tests/c.test.sh; g commit -qm c7; g tag v7
out="$(tagpush v7)"; rc=$?; check "a gate changed" 0 "$rc"
is "gate changed: no suite that does not name it runs" "" "$(ran)"

# --- a red suite refuses the push, records no pass, and does not make the green one run again -------------------------------------------
printf '# suite a, red\n# RED\n' >"$repo/tests/a.test.sh"; g commit -qam c8; g tag v8
out="$(tagpush v8)"; rc=$?; check "a red suite refuses the push" 1 "$rc"
contains "red: says the push is refused" "push refused" "$out"
is "red: only the changed suite ran" "ran tests/a.test.sh" "$(ran)"
c8="$(g rev-parse v8)"
has_pass tests/a.test.sh "$c8"; check "red: no pass for the red suite" 1 "$?"
has_pass tests/b.test.sh "$c8"; check "red: the green suite keeps its pass" 0 "$?"
out="$(tagpush v8)"; rc=$?; check "the red tag pushed again" 1 "$rc"
is "red again: the red suite runs again, a fail never counts as a pass" "ran tests/a.test.sh" "$(ran)"
is "red: no worktree left behind" 1 "$(g worktree list | wc -l | tr -d ' ')"

# --- the suite is fixed: it runs, the green one still does not --------------------------------------------------------------------------------
printf '# suite a, fixed\n' >"$repo/tests/a.test.sh"; g commit -qam c9; g tag v9
out="$(tagpush v9)"; rc=$?; check "the fixed suite" 0 "$rc"
is "fixed: only a runs" "ran tests/a.test.sh" "$(ran)"

# --- a branch push and a tag delete still run nothing --------------------------------------------------------------------------------------
out="$(push "refs/heads/main $(g rev-parse HEAD) refs/heads/main $z")"; rc=$?; check "branch push" 0 "$rc"
is "branch push: nothing runs" "" "$(ran)"
out="$(push "(delete) $z refs/tags/v1 $c1")"; rc=$?; check "deleting a tag" 0 "$rc"
is "tag delete: nothing runs" "" "$(ran)"

# --- uncommitted files in the main tree never count as a pass or reach the run ----------------------------------------------------------
printf '# suite a, uncommitted\n# RED\n' >"$repo/tests/a.test.sh"
out="$(tagpush v9)"; rc=$?; check "uncommitted red suite in the main tree" 0 "$rc"
is "uncommitted: nothing runs, the tag's own files have a pass" "" "$(ran)"
git -C "$repo" checkout -q -- tests/a.test.sh

# --- a ledger that cannot answer: every suite runs, the push is not waved through -------------------------------------
# Same files as tag v9, which every suite has a pass for: a working ledger would say "nothing to run". A ledger whose `missing` call
# fails (exit 3, nothing on stdout) gives no list to trust, so every tracked suite runs and a red one still refuses the push.
cp "$repo/kit/bin/checks/check-ledger" "$tmp/check-ledger.real"
cp "$tmp/check-ledger.real" "$repo/kit/bin/checks/check-ledger.real"
cat >"$repo/kit/bin/checks/check-ledger" <<'STUB'
#!/usr/bin/env bash
[ "${1:-}" = missing ] && exit 3
exec "$(dirname "$0")/check-ledger.real" "$@"
STUB
chmod +x "$repo/kit/bin/checks/check-ledger"; g add -A; g commit -qm c10; g tag v10
out="$(tagpush v10)"; rc=$?; check "a ledger whose missing call fails: green suites" 0 "$rc"
is "failed ledger: every suite runs" "ran tests/a.test.sh ran tests/b.test.sh" "$(ran)"
lacks "failed ledger: it does not say nothing is to run" "nothing to run" "$out"
printf '# suite b, red\n# RED\n' >"$repo/tests/b.test.sh"; g commit -qam c11; g tag v11
out="$(tagpush v11)"; rc=$?; check "a ledger whose missing call fails: a red suite refuses the push" 1 "$rc"
contains "failed ledger, red: says the push is refused" "push refused" "$out"
is "failed ledger, red: every suite runs" "ran tests/a.test.sh ran tests/b.test.sh" "$(ran)"
lacks "failed ledger, red: it does not say nothing is to run" "nothing to run" "$out"
is "failed ledger: no worktree left behind" 1 "$(g worktree list | wc -l | tr -d ' ')"

# a ledger file that is not executable: the same, every suite runs (git keeps the mode; the contents are the working ledger)
printf '# suite b, it reads kit/data/b.txt\n' >"$repo/tests/b.test.sh"
cp "$tmp/check-ledger.real" "$repo/kit/bin/checks/check-ledger"; chmod -x "$repo/kit/bin/checks/check-ledger"; g add -A; g commit -qm c12; g tag v12
out="$(tagpush v12)"; rc=$?; check "a ledger that is not executable: green suites" 0 "$rc"
is "non-executable ledger: every suite runs" "ran tests/a.test.sh ran tests/b.test.sh" "$(ran)"
lacks "non-executable ledger: it does not say nothing is to run" "nothing to run" "$out"
printf '# suite a, red again\n# RED\n' >"$repo/tests/a.test.sh"; g commit -qam c13; g tag v13
out="$(tagpush v13)"; rc=$?; check "a ledger that is not executable: a red suite refuses the push" 1 "$rc"
contains "non-executable ledger, red: says the push is refused" "push refused" "$out"
is "non-executable ledger, red: every suite runs" "ran tests/a.test.sh ran tests/b.test.sh" "$(ran)"

exit "$fails"
