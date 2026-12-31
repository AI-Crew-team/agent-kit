#!/usr/bin/env bash
# bin/release-gate (lefthook pre-push): a push that carries a tag runs every suite on the tag's commit in a temporary
# worktree, and refuses the push when they fail; a push without a tag, or one that deletes a tag, runs nothing.
# Uncommitted files in the main tree do not reach the run. The worktree is removed afterwards.
source "$(dirname "$0")/../lib/lib.sh"
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
repo="$tmp/repo"; git init -q -b main "$repo"
git -C "$repo" config user.email t@example.com; git -C "$repo" config user.name t
mkdir -p "$repo/bin" "$repo/tests"; cp "$src/bin/release-gate" "$repo/bin/"
# An older tag: its runner has no RESULT_PROTOCOL line, so its lines are read as they were (tests/results/release-gate-results.test.sh has
# the newer runner). The fake suite runner reports where it ran and exits with the code in tests/rc (committed per commit).
printf '#!/usr/bin/env bash\necho "suites ran in $(basename "$(dirname "$(cd "$(dirname "$0")/.." && pwd)")")/$(basename "$(cd "$(dirname "$0")/.." && pwd)") rc=$(cat "$(dirname "$0")/rc")"\nexit "$(cat "$(dirname "$0")/rc")"\n' >"$repo/tests/run.sh"
chmod +x "$repo/tests/run.sh"; echo 0 >"$repo/tests/rc"
printf "# a suite\n" >"$repo/tests/one.test.sh"
git -C "$repo" add -A; git -C "$repo" commit -qm green; git -C "$repo" tag v1
green="$(git -C "$repo" rev-parse HEAD)"
echo 1 >"$repo/tests/rc"; git -C "$repo" commit -qam red; git -C "$repo" tag v2
red="$(git -C "$repo" rev-parse HEAD)"
z=0000000000000000000000000000000000000000
push() { ( cd "$repo" && printf '%s\n' "$@" | bin/release-gate 2>&1 ); }

out="$(push "refs/heads/main $red refs/heads/main $z")"; rc=$?
check "branch only" 0 "$rc"; lacks "branch push runs nothing" "suites ran" "$out"

git -C "$repo" checkout -q "$green"; echo 1 >"$repo/tests/rc"   # uncommitted red in the main tree: must not reach the run
out="$(push "refs/tags/v1 $green refs/tags/v1 $z")"; rc=$?
check "green tag" 0 "$rc"; contains "runs on the tag's commit in a worktree" "/wt rc=0" "$out"

out="$(push "refs/heads/main $red refs/heads/main $z" "refs/tags/v2 $red refs/tags/v2 $z")"; rc=$?
check "red tag refuses the push" 1 "$rc"; contains "says so" "push refused" "$out"; contains "ran it" "/wt rc=1" "$out"

tagobj="$(git -C "$repo" tag -a -m annotated v3 "$green" && git -C "$repo" rev-parse v3)"
out="$(push "refs/tags/v3 $tagobj refs/tags/v3 $z")"; rc=$?
check "annotated tag" 0 "$rc"; contains "peels to its commit" "/wt rc=0" "$out"

out="$(push "(delete) $z refs/tags/v1 $green")"; rc=$?
check "deleting a tag" 0 "$rc"; lacks "runs nothing" "suites ran" "$out"
out="$(push "refs/tags/v1 $z refs/tags/v1 $green")"; rc=$?
check "zero sha" 0 "$rc"; lacks "runs nothing" "suites ran" "$out"

# A tag push lints every shell file on the tag's commit (commits lint only their staged files): a stub bin/lint-shell
# prints its arguments and exits with the code in bin/lint-rc. A red lint refuses the push even when the suites pass.
git -C "$repo" checkout -q -- tests/rc; git -C "$repo" checkout -q main; echo 0 >"$repo/tests/rc"
printf '#!/usr/bin/env bash\necho "lint ran with [$*]"\nexit "$(cat "$(dirname "$0")/lint-rc")"\n' >"$repo/bin/lint-shell"
chmod +x "$repo/bin/lint-shell"; echo 0 >"$repo/bin/lint-rc"
git -C "$repo" add -A; git -C "$repo" commit -qm "lint green"; git -C "$repo" tag v4
out="$(push "refs/tags/v4 $(git -C "$repo" rev-parse HEAD) refs/tags/v4 $z")"; rc=$?
check "tag with a green lint" 0 "$rc"; contains "the tag push lints every file (no arguments)" "lint ran with []" "$out"
echo 1 >"$repo/bin/lint-rc"; git -C "$repo" commit -qam "lint red"; git -C "$repo" tag v5
out="$(push "refs/tags/v5 $(git -C "$repo" rev-parse HEAD) refs/tags/v5 $z")"; rc=$?
check "a red lint refuses the push" 1 "$rc"; contains "a red lint says so" "lint-shell fails on v5" "$out"
out="$(push "refs/heads/main $(git -C "$repo" rev-parse HEAD) refs/heads/main $z")"; rc=$?
check "a branch push does not lint" 0 "$rc"; lacks "a branch push runs no lint" "lint ran" "$out"

# no check-ledger on the tag's commit: every suite runs, tests/live/ included (run.sh alone leaves live/ out)
echo 0 >"$repo/bin/lint-rc"; mkdir -p "$repo/tests/live" "$repo/tests/area"
printf '#!/usr/bin/env bash\necho "runner got: $*"\n' >"$repo/tests/run.sh"
echo x >"$repo/tests/live/net.test.sh"; echo y >"$repo/tests/area/one.test.sh"
git -C "$repo" add -A; git -C "$repo" commit -qm "live suite"; git -C "$repo" tag v6
out="$(push "refs/tags/v6 $(git -C "$repo" rev-parse HEAD) refs/tags/v6 $z")"; rc=$?
check "fallback tag push" 0 "$rc"; contains "the fallback names the live suite" "tests/live/net.test.sh" "$out"
contains "the fallback names the area suite" "tests/area/one.test.sh" "$out"

[ "$(git -C "$repo" worktree list | wc -l | tr -d ' ')" = 1 ] || { echo "  a worktree was left behind"; fails=$((fails+1)); }
[ "$fails" = 0 ] && echo "release-gate: all tests pass"
exit "$fails"
