#!/usr/bin/env bash
# kit/bin/checks/project-checks reads an owner-local folder of checks: $AGENT_KIT_LOCAL_PROJECT_CHECKS, default
# $HOME/.config/agent-kit/project-checks. A local NAME.sh follows the contract of kit/project-checks/README.md (0 done, 1 missing,
# 2 does not apply). A missing folder changes nothing, a local check named like a kit check is ignored, and --only finds local checks.
# Folders and checks are made up; the real ~/.config is never read (HOME and the env var point into a temp folder).
source "$(dirname "$0")/../lib/lib.sh"
readonly EXIT_FAILED=1
readonly EXIT_NOT_APPLICABLE=2
readonly EXIT_USAGE=2
readonly EXIT_BROKEN_RC=7
readonly LOCAL_FAIL=local-fail
readonly LOCAL_PASS=local-pass
readonly LOCAL_SKIP=local-skip
readonly LOCAL_BROKEN=local-broken
readonly KIT_CLASH=mutation-configured
readonly FAIL_LINE='the local step is missing'
readonly FIX_LINE='do the local fix'
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"
trap 'rm -rf "$tmp"' EXIT
trap 'exit 1' INT TERM HUP PIPE
export HOME="$tmp/home"; mkdir -p "$HOME"
runner="$src/kit/bin/checks/project-checks"
proj="$tmp/proj"; mkdir -p "$proj"
loc="$tmp/local"; mkdir -p "$loc"
[ -f "$src/kit/project-checks/$KIT_CLASH.sh" ] || { echo "  kit check $KIT_CLASH.sh is missing"; fails=$((fails+1)); }

mkcheck() { printf '#!/usr/bin/env bash\n%s\n' "$2" >"$loc/$1.sh"; }   # mkcheck NAME BODY
mkcheck "$LOCAL_FAIL" "echo '$FAIL_LINE'; echo '$FIX_LINE'; exit $EXIT_FAILED"
mkcheck "$LOCAL_PASS" "exit 0"
mkcheck "$LOCAL_SKIP" "exit $EXIT_NOT_APPLICABLE"
mkcheck "$LOCAL_BROKEN" "exit $EXIT_BROKEN_RC"
# a local check with a kit check's name: it would fail, but the kit's check must win
mkcheck "$KIT_CLASH" "echo 'LOCAL CLASH RAN'; exit $EXIT_FAILED"
run() { out="$(AGENT_KIT_LOCAL_PROJECT_CHECKS="$loc" bash "$runner" "$proj" "$@" 2>&1)"; rc=$?; }   # run ARGS

run --all
check "local: a failing local check fails the run" "$EXIT_FAILED" "$rc"
contains "local: the failure line names the check and says what is wrong" "FAIL $LOCAL_FAIL: $FAIL_LINE" "$out"
contains "local: the fix line is indented" "     $FIX_LINE" "$out"
contains "local: a passing local check is listed" "ok   $LOCAL_PASS" "$out"
contains "local: a skipped local check is listed" "skip $LOCAL_SKIP (does not apply)" "$out"
contains "local: a broken local check is reported" "FAIL $LOCAL_BROKEN: the check itself broke (exit $EXIT_BROKEN_RC)" "$out"
lacks "local: a local check named like a kit check is ignored" "LOCAL CLASH RAN" "$out"
[ "$(grep -c "$KIT_CLASH" <<<"$out")" -le 1 ] || { echo "  local: the clashing name shows more than once"; fails=$((fails+1)); }

# only passing and skipped local checks: the run is clean
rm -f "$loc/$LOCAL_FAIL.sh" "$loc/$LOCAL_BROKEN.sh" "$loc/$KIT_CLASH.sh"
run
check "local: passing and skipped local checks leave exit 0" 0 "$rc"
lacks "local: no FAIL line" "FAIL" "$out"

# --only
run --only "$LOCAL_PASS"; check "--only: a passing local check" 0 "$rc"
run --only "$LOCAL_SKIP"; check "--only: a skipped local check exits 2" "$EXIT_NOT_APPLICABLE" "$rc"
mkcheck "$LOCAL_FAIL" "echo '$FAIL_LINE'; exit $EXIT_FAILED"
run --only "$LOCAL_FAIL"; check "--only: a failing local check" "$EXIT_FAILED" "$rc"; contains "--only: the failure is named" "FAIL $LOCAL_FAIL: $FAIL_LINE" "$out"
run --only no-such-check; check "--only: an unknown name is a usage error" "$EXIT_USAGE" "$rc"
contains "--only: an unknown name is said" "unknown check" "$out"

# a trailing slash on the folder must not let a local check shadow a kit check
mkcheck "$KIT_CLASH" "echo 'LOCAL CLASH RAN'; exit $EXIT_FAILED"
out="$(AGENT_KIT_LOCAL_PROJECT_CHECKS="$loc/" bash "$runner" "$proj" --all 2>&1)"
lacks "trailing slash: a local check named like a kit check is still ignored" "LOCAL CLASH RAN" "$out"
rm -f "$loc/$KIT_CLASH.sh"

# a missing folder changes nothing
out="$(AGENT_KIT_LOCAL_PROJECT_CHECKS="$tmp/does-not-exist" bash "$runner" "$proj" --all 2>&1)"; rc=$?
lacks "missing folder: no local check shows" "$LOCAL_PASS" "$out"
mkdir -p "$tmp/empty-local"
out_kit="$(AGENT_KIT_LOCAL_PROJECT_CHECKS="$tmp/empty-local" bash "$runner" "$proj" --all 2>&1)"
check "missing folder: the same output as an empty folder" "$out" "$out_kit"
check "missing folder: the kit's own checks still run (exit is theirs)" 0 "$rc"

# the default folder is $HOME/.config/agent-kit/project-checks
mkdir -p "$HOME/.config/agent-kit/project-checks"
printf '#!/usr/bin/env bash\nexit 0\n' >"$HOME/.config/agent-kit/project-checks/$LOCAL_PASS.sh"
out="$(env -u AGENT_KIT_LOCAL_PROJECT_CHECKS bash "$runner" "$proj" --all 2>&1)"; rc=$?
contains "default folder: a check under HOME/.config/agent-kit/project-checks runs" "ok   $LOCAL_PASS" "$out"

# the README says so, in neutral words
readme="$(cat "$src/kit/project-checks/README.md")"
contains "README names the env var" AGENT_KIT_LOCAL_PROJECT_CHECKS "$readme"
lacks "README does not name the brain" "brain" "$readme"

[ "$fails" -eq 0 ] || exit 1
exit 0
