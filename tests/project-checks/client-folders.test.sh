#!/usr/bin/env bash
# kit/project-checks/client-folders.sh PROJECT_DIR: a project with parts names its clients/ folders after the platform, and its copy of
# check-layout.sh is the one without a closed list of names.
# Exit codes as kit/project-checks/README.md: 0 done, 1 missing (line 1 says what is wrong, then the edits), 2 does not apply (no
# agent-kit.json, no `parts`, or neither scripts/check-layout.sh nor clients/).
source "$(dirname "$0")/../lib/lib.sh"
readonly EXIT_NOT_APPLICABLE=2
readonly CHECKSUM_BITS=256
readonly CHECK_NAME=client-folders
readonly TPL="$src/kit/templates/project/check-layout.sh"
readonly RUNNER="$src/kit/bin/checks/project-checks"
readonly PARTS='{"parts":{"server":{"path":"server"}}}'
readonly OLD_SCRIPT='readonly CLIENT_ALLOWED="apple android windows linux"'
readonly MV_APPLE='git mv clients/apple clients/macos'
readonly COPY_SCRIPT='templates/project/check-layout.sh'
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"
trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME"
chk="$src/kit/project-checks/$CHECK_NAME.sh"
[ -f "$chk" ] || { echo "  $chk does not exist"; fails=$((fails+1)); }

# fresh ADAPTER_JSON DIR...: a new project folder with that adapter (none when empty) and those folders
fresh() {
  p="$tmp/p"; rm -rf "$p"; mkdir -p "$p/scripts"
  [ -z "$1" ] || printf '%s\n' "$1" >"$p/agent-kit.json"
  shift; local d; for d in "$@"; do mkdir -p "$p/$d"; done
}
run() { out="$(bash "$chk" "$p" 2>&1)"; rc=$?; }

fresh "" clients/apple; run; check "no adapter: does not apply" "$EXIT_NOT_APPLICABLE" "$rc"
fresh '{"check":"true"}' clients/apple; run; check "a flat project: does not apply" "$EXIT_NOT_APPLICABLE" "$rc"
fresh "$PARTS" server; run; check "no clients/ and no layout script: does not apply" "$EXIT_NOT_APPLICABLE" "$rc"

fresh "$PARTS" server clients/macos clients/web; cp "$TPL" "$p/scripts/"; run
check "current script and exact names: done" 0 "$rc"; check "done: no output" "" "$out"
fresh "$PARTS" server clients/macos; run; check "exact names and no layout script: done" 0 "$rc"

fresh "$PARTS" server clients/apple; cp "$TPL" "$p/scripts/"; run
check "clients/apple: missing" 1 "$rc"; contains "clients/apple: the rename" "$MV_APPLE" "$out"; contains "clients/apple: the adapter" agent-kit.json "$out"
lacks "clients/apple with the current script: no copy step" "$COPY_SCRIPT" "$out"

fresh "$PARTS" server; printf '%s\n' "$OLD_SCRIPT" >"$p/scripts/check-layout.sh"; run
check "the old script: missing" 1 "$rc"; contains "the old script: the copy step" "$COPY_SCRIPT" "$out"
lacks "the old script and no clients/apple: no rename" "git mv" "$out"

fresh "$PARTS" server clients/apple misc; printf '%s\n' "$OLD_SCRIPT" >"$p/scripts/check-layout.sh"; run
check "old script and clients/apple: missing" 1 "$rc"
contains "both: the rename" "$MV_APPLE" "$out"; contains "both: the copy step" "$COPY_SCRIPT" "$out"
lacks "another layout problem is not this check's" "misc" "$out"

# the folder is renamed, but agent-kit.json still names the old one somewhere
half='{"parts":{"macos":{"path":"clients/macos","check":"cd clients/macos && true"}},"test_paths":["clients/apple/Tests/**"]}'
fresh "$half" clients/macos; cp "$TPL" "$p/scripts/"; run
check "a path left behind: missing" 1 "$rc"; contains "a path left behind: names it" "still names clients/apple" "$out"
lacks "a path left behind: the new path is fine" "still names clients/macos" "$out"
fresh "${half/clients\/apple/clients\/macos}" clients/macos; cp "$TPL" "$p/scripts/"; run
check "every path changed: done" 0 "$rc"
fresh '{"parts":{"server":{"path":"server"}},"test_paths":["server/internal/clients/api/**","clients/*/Tests/**"]}' server clients/macos; run
check "a module named clients and a glob are no client folder: done" 0 "$rc"

fresh "$PARTS" clients/apple; before="$(find "$p" -type f -exec shasum -a "$CHECKSUM_BITS" {} + | sort)"
rout="$(AGENT_KIT_LOCAL_PROJECT_CHECKS="$tmp/none" "$RUNNER" "$p" --only "$CHECK_NAME" 2>&1)"; rrc=$?
check "through the runner: exit" 1 "$rrc"; contains "through the runner: names the check" "FAIL $CHECK_NAME: " "$rout"
check "the check changes no file" "$before" "$(find "$p" -type f -exec shasum -a "$CHECKSUM_BITS" {} + | sort)"

first_words="$(sed -n 's/^# changelog: By hand: //p' "$chk" 2>/dev/null)"
[ -n "$first_words" ] || { echo "  line 2 of $CHECK_NAME.sh is not '# changelog: By hand: ...'"; fails=$((fails+1)); }
contains "the changelog holds the line the check names" "$first_words" "$(cat "$src/CHANGELOG.md")"
contains "the changelog names the check" "project-checks/$CHECK_NAME.sh" "$(cat "$src/CHANGELOG.md")"
exit "$fails"
