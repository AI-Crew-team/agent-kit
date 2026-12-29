#!/usr/bin/env bash
# kit/project-checks/commit-hooks.sh: a kit project needs commits_since in agent-kit.json and the kit's commit-msg hook.
source "$(dirname "$0")/../lib/lib.sh"
readonly EXIT_FOUND=1
readonly EXIT_NOT_APPLICABLE=2
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
pc="$src/kit/project-checks/commit-hooks.sh"
run() { bash "$pc" "$1" 2>&1; }

mkdir -p "$tmp/plain"; out="$(run "$tmp/plain")"; check "no adapter" "$EXIT_NOT_APPLICABLE" $?
mkdir -p "$tmp/nogit"; echo '{}' >"$tmp/nogit/agent-kit.json"; out="$(run "$tmp/nogit")"; check "not a git repo" "$EXIT_NOT_APPLICABLE" $?

r="$tmp/p"; git init -q -b main "$r"; echo '{}' >"$r/agent-kit.json"
out="$(run "$r")"; rc=$?; check "no commits_since and no hook" "$EXIT_FOUND" "$rc"
contains "no commits_since: line 1 says so" "agent-kit.json has no commits_since" "$(head -n 1 <<<"$out")"
contains "no commits_since: names the hook fix too" "kit-bin/checks/commit-hooks repo" "$out"
echo '{"commits_since": "2026-01-01T00:00:00Z"}' >"$r/agent-kit.json"
out="$(run "$r")"; rc=$?; check "commits_since, no hook" "$EXIT_FOUND" "$rc"
contains "no hook: line 1 says so" "does not have the kit's current commit-msg and pre-push hooks" "$(head -n 1 <<<"$out")"
"$src/kit/bin/checks/commit-hooks" repo "$r" >/dev/null 2>&1
out="$(run "$r")"; rc=$?; check "commits_since and the hook" 0 "$rc"
echo '{}' >"$r/agent-kit.json"
out="$(run "$r")"; rc=$?; check "the hook without commits_since" "$EXIT_FOUND" "$rc"

r="$tmp/priv"; git init -q -b main "$r"; mkdir -p "$r/private"; echo '{"commits_since": "2026-01-01"}' >"$r/private/agent-kit.json"
"$src/kit/bin/checks/commit-hooks" repo "$r" >/dev/null 2>&1
out="$(run "$r")"; rc=$?; check "private/agent-kit.json" 0 "$rc"

exit "$fails"
