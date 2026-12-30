#!/usr/bin/env bash
# A git hook runs the suites with GIT_DIR, GIT_INDEX_FILE and GIT_WORK_TREE set. The git-using suites must
# ignore them: a fixture repo that obeyed them once flipped core.bare, made tags and commits in the real repo.
# Two tiny made-up suites commit, tag and configure a fixture repo of their own: one started through tests/run.sh
# (its guard), one through bash, sourcing tests/lib/lib.sh (lib.sh's guard). Both get the hook's variables.
# Here a sentinel repo stands in for the real one; its config, refs, HEAD and index must not change.
source "$(dirname "$0")/../lib/lib.sh"
readonly FAIL_OUTPUT_LINES=20
readonly DIFF_LINES=10
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
sent="$tmp/sentinel"; git init -q -b main "$sent"
git -C "$sent" config user.email s@example.com; git -C "$sent" config user.name sentinel
echo one >"$sent/f"; git -C "$sent" add f; git -C "$sent" commit -q -m first; git -C "$sent" tag keep
echo staged >"$sent/g"; git -C "$sent" add g
state() { ( cd "$sent" && { cat .git/config; git for-each-ref; git rev-parse HEAD; git ls-files -s; git status --porcelain; } 2>&1 ); }
before="$(state)"

# fixture_suite FILE FIRST_LINE: a suite that runs FIRST_LINE, then commits, tags and configures a repo next to itself
fixture_suite() {
  cat >"$1" <<SUITE
#!/usr/bin/env bash
$2
own="\$0.repo"
git init -q -b main "\$own" || exit 1
git -C "\$own" config user.email f@example.com || exit 1
git -C "\$own" config user.name fixture || exit 1
git -C "\$own" commit -q --allow-empty -m "a fixture commit" || exit 1
git -C "\$own" tag fixture-tag || exit 1
git -C "\$own" config kit.fixture set || exit 1
SUITE
}
# Both live in the temp folder: run.sh takes a suite by any path, and the checkout stays as it is.
through_runner="$tmp/runner.test.sh"; through_lib="$tmp/lib.test.sh"
fixture_suite "$through_runner" ""   # no lib.sh here, or its guard would hide a missing one in run.sh
fixture_suite "$through_lib" "source $(printf '%q' "$src/tests/lib/lib.sh")"

# hooked LABEL COMMAND...: runs it with the hook's variables; it must pass and leave the sentinel as it was
hooked() {
  local label="$1" out rc after; shift
  out="$(GIT_DIR="$sent/.git" GIT_INDEX_FILE="$sent/.git/index" GIT_WORK_TREE="$sent" "$@" 2>&1)"; rc=$?
  check "$label: the suite passes with hook variables set" 0 "$rc"
  [ "$rc" = 0 ] || echo "$out" | head -n "$FAIL_OUTPUT_LINES"
  after="$(state)"
  [ "$before" = "$after" ] || { echo "  $label: the sentinel repo changed:"; diff <(echo "$before") <(echo "$after") | head -n "$DIFF_LINES"; fails=$((fails+1)); before="$after"; }
}
cd "$src" || exit 1
hooked "tests/run.sh" tests/run.sh "$through_runner"
hooked "bash and lib.sh" bash "$through_lib"
exit "$fails"
