#!/usr/bin/env bash
# tests/linux/build.sh --affected, the check `linux package tests` of a pull request: it runs the Linux package suites that
# bin/tests-affected names, and passes only when each ends well with `ok` as its last line. Fixture repo with the real script, a stub
# selector that prints $SELECTED, stub tools, and suites that say how they end. Then the two workflows that call it, read as text.
source "$(dirname "$0")/../lib/lib.sh"
readonly WORKFLOW="$src/.github/workflows/linux-package-tests.yml" RELEASE_WORKFLOW="$src/.github/workflows/linux.yml" BUILD="$src/tests/linux/build.sh"
readonly SELECTOR_ERROR=2
readonly A=tests/linux-package.test.sh B=tests/linux-wrapper.test.sh
tmp="$(cd "$(mktemp -d)" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home" GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null; mkdir -p "$HOME"
export SELECTED="$tmp/selected" ASKED="$tmp/asked" SELECTOR_RC=0 TOOLS_RC=0
repo="$tmp/repo"; mkdir -p "$repo/bin" "$repo/tests/linux" "$repo/packaging" "$tmp/stubs"
cp "$BUILD" "$src/tests/linux/common.sh" "$repo/tests/linux/"
printf '#!/usr/bin/env bash\necho "select $*" >>"$ASKED"\ncat "$SELECTED"\nexit "$SELECTOR_RC"\n' >"$repo/bin/tests-affected"
printf '#!/usr/bin/env bash\necho "pinned tools" >>"$ASKED"\nexit "$TOOLS_RC"\n' >"$repo/packaging/fetch-linux-tools"
printf '#!/usr/bin/env bash\necho "sudo $*" >>"$ASKED"\n' >"$tmp/stubs/sudo"
chmod +x "$repo/bin/tests-affected" "$repo/packaging/fetch-linux-tools" "$tmp/stubs/sudo"
g() { git -C "$repo" -c user.name=t -c user.email=t@example.com -c commit.gpgsign=false "$@"; }
g init -q -b main; g add -A; g commit -qm base; base="$(g rev-parse HEAD)"; g commit -q --allow-empty -m change; head="$(g rev-parse HEAD)"
affected() { PATH="$tmp/stubs:$PATH" bash "$repo/tests/linux/build.sh" --affected "$@" 2>&1; }

# judge LABEL EXIT TEXT LINE...: two suites are selected; the first ends well, and the second is made of these lines, or is not there
judge() {
  local label="$1" want="$2" text="$3"; shift; shift; shift
  printf '%s\n' "$A" "$B" >"$SELECTED"; : >"$ASKED"
  echo 'echo "suite A"; echo ok' >"$repo/$A"; rm -f "${repo:?}/${B:?}"
  [ $# -eq 0 ] || printf '%s\n' "$@" >"$repo/$B"
  out="$(affected "$base")"; check "$label" "$want" $?
  contains "$label" "$text" "$out"
}
judge "both end well" 0 "passed: $A $B" "echo ok"
contains "it asks for the Linux suites alone, against the base" "select --list-paths --linux-only $base" "$(cat "$ASKED")"
contains "it gets the tools" "createrepo-c" "$(cat "$ASKED")"; contains "and the pinned ones" "pinned tools" "$(cat "$ASKED")"
contains "it names the commit" "commit $head" "$out"; contains "it names the base" "compared with $base" "$out"
judge "a red suite" 1 "failed: $B; skipped: none" "echo '1 failed'; exit 1"
judge "an early ok, then a failure" 1 "failed: $B" "echo ok; exit 1"
judge "an early ok, then more, exit 0" 1 "skipped: $B" "echo ok; echo 'suite-incomplete: no rpm'"
judge "a suite that lacks a tool" 1 "failed: $B" ". '$src/tests/results/incomplete.sh'; incomplete 'no dpkg-deb'; end_suite 0"
judge "a suite without a word" 1 "skipped: $B" "true"
judge "an ok with more on its line" 1 "skipped: $B" "echo 'all ok'"
judge "a suite that is not there" 1 "failed: $B"
TOOLS_RC=1 judge "the tools cannot be fetched" 1 "" "echo ok"
lacks "the tools cannot be fetched: no suite runs" "suite A" "$out"
SELECTOR_RC="$SELECTOR_ERROR" judge "a selector that breaks off" 1 "could not be selected" "echo ok"
lacks "a selector that breaks off: no suite runs" "suite A" "$out"

echo 'echo "suite B"; echo ok' >"$repo/$B"; echo 'exit 1' >"$repo/$A"
out="$(affected "$base")"; check "the first suite is red" 1 $?; contains "the first suite is red: the second still runs" "suite B" "$out"
echo tests/linux-new.test.sh >"$SELECTED"
out="$(affected "$base")"; check "a suite the script does not know" 1 $?; contains "a suite the script does not know" "not in PACKAGE_SUITES" "$out"
: >"$SELECTED"; : >"$ASKED"
out="$(affected "$base")"; check "no suite is affected" 0 $?; contains "no suite is affected" "affects no Linux package suite" "$out"
lacks "no suite is affected: no tools" sudo "$(cat "$ASKED")"
out="$(affected nowhere)"; check "a base that is not there" 1 $?; contains "a base that is not there" "'nowhere' is not in this checkout" "$out"
affected "" >/dev/null; check "an empty base" 1 $?
affected >/dev/null; check "no base" 1 $?

# --- the whole build for a tag runs every Linux suite there is, and publishing waits for it
check "PACKAGE_SUITES names every Linux suite" "$(cd "$src" && printf '%s\n' tests/linux-*.test.sh | LC_ALL=C sort)" \
  "$(sed -n 's/^readonly PACKAGE_SUITES=(\(.*\))$/\1/p' "$BUILD" | tr ' ' '\n' | LC_ALL=C sort)"
check "the whole build ends with all of them" 'run_suites "${PACKAGE_SUITES[@]}"' "$(tail -n 1 "$BUILD")"
file="$RELEASE_WORKFLOW"
has() { grep -qE -- "$2" "$file" || { echo "  ${file##*/}: $1"; fails=$((fails + 1)); }; }
hasnt() { ! grep -vE '^[[:space:]]*#' "$file" | grep -E -- "$2" >/dev/null || { echo "  ${file##*/}: $1"; fails=$((fails + 1)); }; }
has "the build job runs the whole build" 'tests/linux/build\.sh "\$RUNNER_TEMP/linux-out"$'
has "publishing waits for build and install" '^    needs: \[build, install\]$'

# --- the workflow: on every request to main, with no way to skip it, no secret and no right to write
file="$WORKFLOW"
has "runs on pull requests" '^  pull_request:$'
has "also when a request is moved to main (edited)" '^    types: \[opened, synchronize, reopened, edited\]$'
has "runs in a merge queue" '^  merge_group:$'
has "calls the check with the base" 'run: tests/linux/build\.sh --affected "\$BASE"$'
has "the name that the rules of main ask for" '^    name: linux package tests$'
has "reads the merge commit" 'ref: \$\{\{ github\.sha \}\}$'
has "has the whole history" 'fetch-depth: 0$'
has "keeps no token in the checkout" 'persist-credentials: false$'
has "reads only" '^  contents: read$'
hasnt "a filter or a condition leaves requests out" '^[[:space:]]*(paths|paths-ignore|if|continue-on-error):'
hasnt "it uses a secret or a right to write" 'secrets\.|:[[:space:]]*write|write-all|pull_request_target'

[ "$fails" -eq 0 ] || exit 1
exit 0
