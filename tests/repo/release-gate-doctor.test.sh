#!/usr/bin/env bash
# bin/release-gate at a tag push: (1) reads a suite from the second field of a `pass <suite> <N>s` line, so a time never ends up in
# a ledger record; (2) runs the full kit/bin/doctor (no options) in the detached worktree once, after the suites, and refuses the
# push when it fails; a tag commit without kit/bin/doctor is not refused for it. A doctor that passed is recorded in the check
# ledger for the tree (identity release-doctor) and not run again on the same tree; a failing one is never recorded. A GIT_DIR
# from a push in a linked worktree does not reach the gate. Fixture repo, a stub runner that prints times,
# and a fake doctor are made up. The fake doctor appends its arguments to $FAKE_DOCTOR_LOG and exits with the code in $FAKE_DOCTOR_RC.
source "$(dirname "$0")/../lib/lib.sh"
readonly DOCTOR_FAIL_RC=1
readonly DOCTOR_IDENTITY=release-doctor
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
unset AGENT_KIT_PROJECT AGENT_KIT_LEDGER_NOW
export FAKE_DOCTOR_LOG="$tmp/doctor.log"; : >"$FAKE_DOCTOR_LOG"
export FAKE_DOCTOR_RC=0
repo="$tmp/repo"; git init -q -b main "$repo"
g() { git -C "$repo" "$@"; }
g config user.email t@example.com; g config user.name t; g config commit.gpgsign false
mkdir -p "$repo/bin" "$repo/tests" "$repo/kit/bin"
cp "$src/bin/release-gate" "$repo/bin/"; mkdir -p "$repo/kit/bin/checks"; cp "$src/kit/bin/lib.sh" "$repo/kit/bin/"; cp "$src/kit/bin/checks/check-ledger" "$repo/kit/bin/checks/"
cat >"$repo/tests/run.sh" <<'STUB'
#!/usr/bin/env bash
readonly RESULT_PROTOCOL=2
cd "$(dirname "$0")/.." || exit 1
if [ $# -gt 0 ]; then list=("$@"); else list=(); while IFS= read -r t; do list+=("$t"); done < <(git ls-files 'tests/*.test.sh'); fi
rc=0
for t in "${list[@]}"; do
  if grep -q '^# SILENT$' "$t"; then continue; fi
  if grep -q '^# RED$' "$t"; then echo "FAIL $t 3s"; rc=1; else echo "pass $t 3s"; fi
done
exit "$rc"
STUB
chmod +x "$repo/tests/run.sh"
cat >"$repo/kit/bin/doctor" <<'STUB'
#!/usr/bin/env bash
echo "doctor $* in $(basename "$(pwd)")" >>"$FAKE_DOCTOR_LOG"
[ -z "${FAKE_DOCTOR_PWD:-}" ] || pwd >"$FAKE_DOCTOR_PWD"
echo "  FAIL fake doctor finding"
for h in ${FAKE_DOCTOR_HOOKS:-}; do echo "  ok   hook $h: tests pass"; done
exit "${FAKE_DOCTOR_RC:-0}"
STUB
chmod +x "$repo/kit/bin/doctor"
printf '# a\n' >"$repo/tests/a.test.sh"; printf '# b\n' >"$repo/tests/b.test.sh"
g add -A; g commit -qm c1; g tag v1
z=0000000000000000000000000000000000000000
tagpush() { ( cd "$repo" && printf 'refs/tags/%s %s refs/tags/%s %s\n' "$1" "$(g rev-parse "$1^{commit}")" "$1" "$z" | bin/release-gate 2>&1 ); }
doctor_runs() { /usr/bin/grep -c '^doctor' "$FAKE_DOCTOR_LOG"; : >"$FAKE_DOCTOR_LOG"; }
is() { [ "$2" = "$3" ] || { echo "  $1: expected '$2', got '$3'"; fails=$((fails+1)); }; }

# times on the lines: the ledger gets suite names only
out="$(tagpush v1)"; rc=$?; check "green suites and a passing doctor" 0 "$rc"
c1="$(g rev-parse v1)"
( cd "$repo" && kit/bin/checks/check-ledger has tests/a.test.sh --rev "$c1" ); check "a pass is recorded for a, by name" 0 "$?"
( cd "$repo" && kit/bin/checks/check-ledger has tests/b.test.sh --rev "$c1" ); check "a pass is recorded for b, by name" 0 "$?"
is "doctor ran once, with no options" "doctor  in wt" "$(/bin/cat "$FAKE_DOCTOR_LOG" | head -n 1)"
is "doctor ran once" 1 "$(doctor_runs)"
is "no suite is missing after the push" "" "$( cd "$repo" && kit/bin/checks/check-ledger missing tests/a.test.sh tests/b.test.sh )"

# the pass of doctor is recorded for the tree, under its own name; the same tree does not run it again
( cd "$repo" && kit/bin/checks/check-ledger has --tree --identity "$DOCTOR_IDENTITY" --rev "$c1" ); check "a doctor pass is recorded for the tree" 0 "$?"
g commit -q --allow-empty -m c2; g tag v2
out="$(tagpush v2)"; rc=$?; check "nothing to run, the same tree" 0 "$rc"
is "the same tree: doctor does not run again" 0 "$(doctor_runs)"

# a changed tree runs doctor again, also when the ledger says no suite is to run
change() { echo "$1" >>"$repo/NOTES"; g add -A; g commit -qm "$1"; g tag "$1"; }   # change TAG: a new tree that no suite names
change changed
out="$(tagpush changed)"; rc=$?; check "nothing to run, a changed tree" 0 "$rc"
is "a changed tree: doctor ran once" 1 "$(doctor_runs)"

# a pass of the tree that was not doctor's does not skip it
change other-pass
( cd "$repo" && kit/bin/checks/check-ledger record --tree --rev HEAD ) >/dev/null
( cd "$repo" && kit/bin/checks/check-ledger record --tree --identity another-check --rev HEAD ) >/dev/null
out="$(tagpush other-pass)"; rc=$?; check "a tree pass of another check" 0 "$rc"
is "a tree pass of another check: doctor ran" 1 "$(doctor_runs)"

# a temporary folder behind a link, as on a Mac: doctor gets the real path
readonly LINK_FOLDERS="$tmp/real" LINK="$tmp/link" SHIMS="$tmp/shims"
mkdir "$LINK_FOLDERS" "$SHIMS"; ln -s "$LINK_FOLDERS" "$LINK"
printf '#!/bin/sh\nmkdir "%s/hold" && echo "%s/hold"\n' "$LINK" "$LINK" >"$SHIMS/mktemp"; chmod +x "$SHIMS/mktemp"
change linked
out="$(FAKE_DOCTOR_PWD="$tmp/doctor.pwd" PATH="$SHIMS:$PATH" tagpush linked)"; rc=$?; check "a linked temporary folder" 0 "$rc"
is "a linked temporary folder: doctor runs at the real path" "$LINK_FOLDERS/hold/wt" "$(/bin/cat "$tmp/doctor.pwd")"
is "a linked temporary folder: doctor ran once" 1 "$(doctor_runs)"
is "a linked temporary folder: nothing is left in it" "" "$(/bin/ls "$LINK_FOLDERS")"

# a failing doctor refuses the push
export FAKE_DOCTOR_RC=$DOCTOR_FAIL_RC
echo c3 >>"$repo/NOTES"; g add -A; g commit -qm c3; g tag v3
out="$(tagpush v3)"; rc=$?; check "a failing doctor refuses the push" 1 "$rc"
contains "it says doctor and the refusal" "doctor fails on v3; push refused" "$out"
is "a failing doctor ran once" 1 "$(doctor_runs)"
is "no worktree left behind" 1 "$(g worktree list | wc -l | tr -d ' ')"
export FAKE_DOCTOR_RC=0
out="$(tagpush v3)"; rc=$?; check "the same tag with doctor fixed" 0 "$rc"
is "after a failure doctor runs on the same tree" 1 "$(doctor_runs)"
out="$(tagpush v3)"; rc=$?; check "and once more" 0 "$rc"
is "after that pass it is skipped" 0 "$(doctor_runs)"

# doctor runs after the suites: a red suite and a failing doctor are both reported
printf '# a, red\n# RED\n' >"$repo/tests/a.test.sh"; g commit -qam c4; g tag v4
export FAKE_DOCTOR_RC=$DOCTOR_FAIL_RC
out="$(tagpush v4)"; rc=$?; check "red suite and failing doctor" 1 "$rc"
contains "red suite: refusal" "suites fail on v4; push refused" "$out"
contains "failing doctor: refusal" "doctor fails on v4; push refused" "$out"
doctor_runs >/dev/null
export FAKE_DOCTOR_RC=0

# a ledger that cannot answer: doctor runs, every time
cp "$repo/kit/bin/checks/check-ledger" "$repo/kit/bin/checks/check-ledger.real"
cat >"$repo/kit/bin/checks/check-ledger" <<'STUB'
#!/usr/bin/env bash
[ "${1:-}" = has ] && exit 3
exec "$(dirname "$0")/check-ledger.real" "$@"
STUB
printf '# a\n' >"$repo/tests/a.test.sh"; g add -A; g commit -qm c-has; g tag has-fails
for turn in first second; do
  out="$(tagpush has-fails)"; rc=$?; check "a ledger that cannot answer, $turn push" 0 "$rc"
  is "a ledger that cannot answer, $turn push: doctor ran" 1 "$(doctor_runs)"
done
g rm -q kit/bin/checks/check-ledger.real; cp "$src/kit/bin/checks/check-ledger" "$repo/kit/bin/checks/"; g commit -qam c-ledger
# no ledger at all
g rm -q kit/bin/checks/check-ledger; g commit -qm c-none; g tag no-ledger
for turn in first second; do
  out="$(tagpush no-ledger)"; rc=$?; check "no ledger, $turn push" 0 "$rc"
  is "no ledger, $turn push: doctor ran" 1 "$(doctor_runs)"
done
mkdir -p "$repo/kit/bin/checks"; cp "$src/kit/bin/checks/check-ledger" "$repo/kit/bin/checks/"; g add -A; g commit -qm c-back

# a push from a linked worktree sets GIT_DIR: the ledger is still read for the tag's commit, not the worktree's
g commit -q --allow-empty -m passed; g tag passed
out="$(tagpush passed)"; rc=$?; check "the commit of the linked worktree has passes" 0 "$rc"
doctor_runs >/dev/null
g worktree add -q --detach "$tmp/linked-wt" passed
printf '# a, red in the tag\n# RED\n' >"$repo/tests/a.test.sh"; g commit -qam tagged-red; g tag tagged-red
red="$(g rev-parse 'tagged-red^{commit}')"
out="$(cd "$tmp/linked-wt" && export GIT_DIR="$repo/.git/worktrees/linked-wt" &&
  printf 'refs/tags/tagged-red %s refs/tags/tagged-red %s\n' "$red" "$z" | bin/release-gate 2>&1)"; rc=$?
check "GIT_DIR of a linked worktree: the red tag is refused" 1 "$rc"
contains "GIT_DIR: the suites of the tag ran" "suites fail on tagged-red" "$out"
is "GIT_DIR: doctor ran on the tag's tree" 1 "$(doctor_runs)"
g worktree remove --force "$tmp/linked-wt"
printf '# a\n' >"$repo/tests/a.test.sh"; g commit -qam c-green
# a suite with no result refuses the push although the runner and doctor are green; doctor still runs
printf '# a, no result\n# SILENT\n' >"$repo/tests/a.test.sh"; g commit -qam "no result"; g tag v4s
out="$(tagpush v4s)"; rc=$?; check "a suite with no result" 1 "$rc"
contains "no result: named" "no result for tests/a.test.sh" "$out"
is "no result: doctor still ran once" 1 "$(doctor_runs)"
printf '# a\n' >"$repo/tests/a.test.sh"; g commit -qam "a result again"

# commits run no hook test, so each hook in the tag's table needs a line of passed tests from doctor
printf '# hook, kind, path\nguard\truntime\tkit/bin/lib.sh\nguard\ttest\tkit/x\nwatch\tnone\t-\n' >"$repo/bin/hook-inputs.tsv"
change hooks
out="$(FAKE_DOCTOR_HOOKS="guard" tagpush hooks)"; rc=$?; check "a hook without passed tests" 1 "$rc"
contains "a hook without passed tests: named" "no passed tests of the hook watch" "$out"; lacks "a hook with passed tests is not named" "the hook guard" "$out"
contains "a hook without passed tests: refused" "doctor fails on hooks; push refused" "$out"; doctor_runs >/dev/null
out="$(FAKE_DOCTOR_HOOKS="guard watch-more" tagpush hooks)"; check "another hook's line does not count" 1 $?
is "the refused doctor was not recorded, so it ran again" 1 "$(doctor_runs)"
out="$(FAKE_DOCTOR_HOOKS="guard watch" tagpush hooks)"; check "every hook passed" 0 $?; doctor_runs >/dev/null
out="$(tagpush hooks)"; check "the recorded pass is used" 0 $?; is "the recorded pass is used: no second run" 0 "$(doctor_runs)"
printf '# no hook\n' >"$repo/bin/hook-inputs.tsv"; change empty-table
out="$(tagpush empty-table)"; check "a table that names no hook" 1 $?; contains "a table that names no hook" "names no hook" "$out"; doctor_runs >/dev/null
# with the table, a doctor that cannot run or is gone is no pass
chmod -x "$repo/kit/bin/doctor"; change no-run
out="$(tagpush no-run)"; check "a doctor that cannot run" 1 $?; contains "a doctor that cannot run" "no kit/bin/doctor that runs" "$out"
mv "$repo/kit/bin/doctor" "$tmp/doctor"; change gone
out="$(tagpush gone)"; check "a doctor that is gone" 1 $?; contains "a doctor that is gone" "no kit/bin/doctor that runs" "$out"
mv "$tmp/doctor" "$repo/kit/bin/doctor"; chmod +x "$repo/kit/bin/doctor"
rm "$repo/bin/hook-inputs.tsv"; change no-table

# a tag commit without kit/bin/doctor is not refused for it
g rm -q kit/bin/doctor; g commit -qm c5; g tag v5
export FAKE_DOCTOR_RC=$DOCTOR_FAIL_RC
out="$(tagpush v5)"; rc=$?; check "no kit/bin/doctor on the tag commit" 0 "$rc"
lacks "no doctor: no doctor message" "doctor fails" "$out"
is "no doctor: nothing ran" 0 "$(doctor_runs)"

exit "$fails"
