#!/usr/bin/env bash
# A git hook runs the suites with GIT_DIR, GIT_INDEX_FILE and GIT_WORK_TREE set. The git-using suites must
# ignore them: a fixture repo that obeyed them once flipped core.bare, made tags and commits in the real repo.
# Here a sentinel repo stands in for the real one; its config, refs, HEAD and index must not change.
source "$(dirname "$0")/../lib/lib.sh"
readonly FAIL_OUTPUT_LINES=20
readonly DIFF_LINES=10
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
sent="$tmp/sentinel"; git init -q -b main "$sent"
git -C "$sent" config user.email s@example.com; git -C "$sent" config user.name sentinel
echo one >"$sent/f"; git -C "$sent" add f; git -C "$sent" commit -q -m first; git -C "$sent" tag keep
echo staged >"$sent/g"; git -C "$sent" add g
state() { ( cd "$sent" && { cat .git/config; git for-each-ref; git rev-parse HEAD; git ls-files -s; git status --porcelain; } 2>&1 ); }
before="$(state)"

# Through tests/run.sh (its own guard), and straight through bash (lib.sh's guard), both with the hook's variables.
suites="tests/doctor/doctor.test.sh tests/repo/check-staged.test.sh tests/install/update.test.sh tests/doctor/release.test.sh"
cd "$src" || exit 1
# shellcheck disable=SC2086  # the suite list splits on purpose
out="$(GIT_DIR="$sent/.git" GIT_INDEX_FILE="$sent/.git/index" GIT_WORK_TREE="$sent" tests/run.sh $suites 2>&1)"; rc=$?
check "suites pass with hook variables set (run.sh)" 0 "$rc"
[ "$rc" = 0 ] || echo "$out" | head -n "$FAIL_OUTPUT_LINES"
[ "$before" = "$(state)" ] || { echo "  run.sh: the sentinel repo changed:"; diff <(echo "$before") <(state) | head -n "$DIFF_LINES"; fails=$((fails+1)); }
for t in tests/repo/check-staged.test.sh tests/doctor/doctor.test.sh; do
  GIT_DIR="$sent/.git" GIT_INDEX_FILE="$sent/.git/index" GIT_WORK_TREE="$sent" bash "$t" >/dev/null 2>&1 &
done
wait
[ "$before" = "$(state)" ] || { echo "  bash tests/x.test.sh: the sentinel repo changed:"; diff <(echo "$before") <(state) | head -n "$DIFF_LINES"; fails=$((fails+1)); }
exit "$fails"
