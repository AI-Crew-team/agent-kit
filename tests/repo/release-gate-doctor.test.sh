#!/usr/bin/env bash
# bin/release-gate at a tag push: (1) reads a suite from the second field of a `pass <suite> <N>s` line, so a time never ends up in
# a ledger record; (2) runs the full kit/bin/doctor (no options) in the detached worktree once, after the suites, and refuses the
# push when it fails; a tag commit without kit/bin/doctor is not refused for it. Fixture repo, a stub runner that prints times,
# and a fake doctor are made up. The fake doctor appends its arguments to $FAKE_DOCTOR_LOG and exits with the code in $FAKE_DOCTOR_RC.
source "$(dirname "$0")/../lib/lib.sh"
readonly DOCTOR_FAIL_RC=1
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
cd "$(dirname "$0")/.." || exit 1
if [ $# -gt 0 ]; then list=("$@"); else list=(); while IFS= read -r t; do list+=("$t"); done < <(git ls-files 'tests/*.test.sh'); fi
rc=0
for t in "${list[@]}"; do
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

# doctor runs when the ledger says nothing is to run, still once
g commit -q --allow-empty -m c2; g tag v2
out="$(tagpush v2)"; rc=$?; check "nothing to run, doctor passes" 0 "$rc"
is "nothing to run: doctor still ran once" 1 "$(doctor_runs)"

# a temporary folder behind a link, as on a Mac: doctor gets the real path
readonly LINK_FOLDERS="$tmp/real" LINK="$tmp/link" SHIMS="$tmp/shims"
mkdir "$LINK_FOLDERS" "$SHIMS"; ln -s "$LINK_FOLDERS" "$LINK"
printf '#!/bin/sh\nmkdir "%s/hold" && echo "%s/hold"\n' "$LINK" "$LINK" >"$SHIMS/mktemp"; chmod +x "$SHIMS/mktemp"
out="$(FAKE_DOCTOR_PWD="$tmp/doctor.pwd" PATH="$SHIMS:$PATH" tagpush v2)"; rc=$?; check "a linked temporary folder" 0 "$rc"
is "a linked temporary folder: doctor runs at the real path" "$LINK_FOLDERS/hold/wt" "$(/bin/cat "$tmp/doctor.pwd")"
is "a linked temporary folder: doctor ran once" 1 "$(doctor_runs)"
is "a linked temporary folder: nothing is left in it" "" "$(/bin/ls "$LINK_FOLDERS")"

# a failing doctor refuses the push
export FAKE_DOCTOR_RC=$DOCTOR_FAIL_RC
g commit -q --allow-empty -m c3; g tag v3
out="$(tagpush v3)"; rc=$?; check "a failing doctor refuses the push" 1 "$rc"
contains "it says doctor and the refusal" "doctor fails on v3; push refused" "$out"
is "a failing doctor ran once" 1 "$(doctor_runs)"
is "no worktree left behind" 1 "$(g worktree list | wc -l | tr -d ' ')"
export FAKE_DOCTOR_RC=0
out="$(tagpush v3)"; rc=$?; check "the same tag with doctor fixed" 0 "$rc"
is "fixed doctor ran once" 1 "$(doctor_runs)"

# doctor runs after the suites: a red suite and a failing doctor are both reported
printf '# a, red\n# RED\n' >"$repo/tests/a.test.sh"; g commit -qam c4; g tag v4
export FAKE_DOCTOR_RC=$DOCTOR_FAIL_RC
out="$(tagpush v4)"; rc=$?; check "red suite and failing doctor" 1 "$rc"
contains "red suite: refusal" "suites fail on v4; push refused" "$out"
contains "failing doctor: refusal" "doctor fails on v4; push refused" "$out"
doctor_runs >/dev/null
export FAKE_DOCTOR_RC=0

# a tag commit without kit/bin/doctor is not refused for it
g rm -q kit/bin/doctor; printf '# a\n' >"$repo/tests/a.test.sh"; g commit -qam c5; g tag v5
export FAKE_DOCTOR_RC=$DOCTOR_FAIL_RC
out="$(tagpush v5)"; rc=$?; check "no kit/bin/doctor on the tag commit" 0 "$rc"
lacks "no doctor: no doctor message" "doctor fails" "$out"
is "no doctor: nothing ran" 0 "$(doctor_runs)"

exit "$fails"
