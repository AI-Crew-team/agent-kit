#!/usr/bin/env bash
# bin/hook-check, the check of a pull request: it passes only when every hook suite that bin/tests-affected names has one pass of its
# own. Fixture repo with the real check, a stub selector that prints $SELECTED and a stub runner that prints $RESULTS (`ALL` stands for a
# pass of each suite). Then the workflow that calls it, .github/workflows/hook-tests.yml, read as text.
source "$(dirname "$0")/../lib/lib.sh"
readonly WORKFLOW="$src/.github/workflows/hook-tests.yml" SELECTOR_ERROR=2 RUNNER_ERROR=2 USAGE=2
readonly A=kit/hooks/a/test.sh B=kit/hooks/b/test.sh
tmp="$(cd "$(mktemp -d)" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home" GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null; mkdir -p "$HOME"
export SELECTED="$tmp/selected" RESULTS="$tmp/results" ASKED="$tmp/asked" SELECTOR_RC=0 RUNNER_RC=0
repo="$tmp/repo"; mkdir -p "$repo/bin" "$repo/tests"; cp "$src/bin/hook-check" "$repo/bin/"
cat >"$repo/bin/tests-affected" <<'STUB'
#!/usr/bin/env bash
echo "select $*" >>"$ASKED"
cat "$SELECTED"
exit "$SELECTOR_RC"
STUB
cat >"$repo/tests/run.sh" <<'STUB'
#!/usr/bin/env bash
echo "run $*" >>"$ASKED"
while IFS= read -r line; do
  if [ "$line" = ALL ]; then for t in "$@"; do echo "pass $t 3s"; done; else printf '%s\n' "$line"; fi
done <"$RESULTS"
exit "$RUNNER_RC"
STUB
chmod +x "$repo/bin/tests-affected" "$repo/tests/run.sh"
g() { git -C "$repo" -c user.name=t -c user.email=t@example.com -c commit.gpgsign=false "$@"; }
g init -q -b main; g add -A; g commit -qm base; base="$(g rev-parse HEAD)"; g commit -q --allow-empty -m change; head="$(g rev-parse HEAD)"

# judge LABEL EXIT TEXT RESULT-LINE...: both suites are selected, and the runner prints these lines
judge() {
  local label="$1" want="$2" text="$3"; shift; shift; shift
  printf '%s\n' "$A" "$B" >"$SELECTED"; printf '%s\n' "$@" >"$RESULTS"; : >"$ASKED"
  out="$(PATH="${CHECK_PATH:-$PATH}" "$repo/bin/hook-check" "$base" 2>&1)"; check "$label" "$want" $?
  contains "$label" "$text" "$out"
}
judge "both pass" 0 "passed: 2 hook suites" ALL
contains "it asks for the hooks alone, against the base" "select --list-paths --hooks-only $base" "$(cat "$ASKED")"
contains "it names both suites to the runner" "run $A $B" "$(cat "$ASKED")"
contains "it names the commit" "commit $head" "$out"; contains "it names the base" "compared with $base" "$out"
judge "a suite prints a result line of its own" 0 "passed: 2" ALL "  FAIL $A 1s"
judge "a red suite" 1 "FAIL $B" "pass $A 1s" "FAIL $B 1s"
judge "a suite that lacks a tool" 1 "SKIP $B" "pass $A 1s" "SKIP $B 1s"
judge "a pending suite" 1 "PENDING $B" "pass $A 1s" "PENDING $B 1s"
judge "a missing result, runner exit 0" 1 "not every selected suite has one pass" "pass $A 1s"
judge "no result at all, runner exit 0" 1 "not every selected suite has one pass" "nothing"
judge "two results for one suite" 1 "not every selected suite has one pass" ALL "pass $A 1s"
judge "a result nobody asked for" 1 "not every selected suite has one pass" ALL "pass kit/hooks/c/test.sh 1s"
RUNNER_RC="$RUNNER_ERROR" judge "a runner that fails after its passes" 1 "the runner failed (exit $RUNNER_ERROR)" ALL
SELECTOR_RC="$SELECTOR_ERROR" judge "a selector that breaks off" 1 "could not be selected" ALL
lacks "a selector that breaks off: nothing runs" "run " "$(cat "$ASKED")"

: >"$SELECTED"; : >"$ASKED"
out="$("$repo/bin/hook-check" "$base" 2>&1)"; check "no hook is affected" 0 $?
contains "no hook is affected" "affects no hook suite" "$out"
lacks "no hook is affected: the runner is not called, as without names it runs every suite" "run " "$(cat "$ASKED")"
out="$("$repo/bin/hook-check" nowhere 2>&1)"; check "a base that is not there" 1 $?; contains "a base that is not there" "nowhere is not in this checkout" "$out"
"$repo/bin/hook-check" >/dev/null 2>&1; check "no base" "$USAGE" $?
"$repo/bin/hook-check" "" >/dev/null 2>&1; check "an empty base" "$USAGE" $?
nojq_bin "$tmp/no-jq"
out="$(PATH="$tmp/no-jq" "$repo/bin/hook-check" "$base" 2>&1)"; check "a missing program" "$USAGE" $?; contains "a missing program" "jq is not installed" "$out"
# the comparison itself may not break into a pass: without diff and sed a red result stays red
mkdir "$tmp/few"; for program in bash env dirname git jq perl awk sort tee mktemp rm cat; do ln -s "$(command -v "$program")" "$tmp/few/$program"; done
CHECK_PATH="$tmp/few" judge "without diff and sed, a red suite" 1 "not every selected suite has one pass" "FAIL $A 1s"

# --- the workflow: on every request to main, with no way to skip it, no secret and no right to write
has() { grep -qE -- "$2" "$WORKFLOW" || { echo "  the workflow: $1"; fails=$((fails + 1)); }; }
hasnt() { ! grep -vE '^[[:space:]]*#' "$WORKFLOW" | grep -E -- "$2" >/dev/null || { echo "  the workflow: $1"; fails=$((fails + 1)); }; }
has "runs on pull requests" '^  pull_request:$'
has "also when a request is moved to main (edited)" '^    types: \[opened, synchronize, reopened, edited\]$'
has "runs in a merge queue" '^  merge_group:$'
has "calls the check with the base" 'run: bin/hook-check "\$BASE"$'
has "the name that the rules of main ask for" '^    name: hook tests$'
has "reads the merge commit" 'ref: \$\{\{ github\.sha \}\}$'
has "has the whole history" 'fetch-depth: 0$'
has "keeps no token in the checkout" 'persist-credentials: false$'
has "reads only" '^  contents: read$'
hasnt "a filter or a condition leaves requests out" '^[[:space:]]*(paths|paths-ignore|if|continue-on-error):'
hasnt "it uses a secret or a right to write" 'secrets\.|:[[:space:]]*write|write-all|pull_request_target'

[ "$fails" -eq 0 ] || exit 1
exit 0
