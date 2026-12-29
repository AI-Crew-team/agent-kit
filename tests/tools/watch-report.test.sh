#!/usr/bin/env bash
# kit/bin/insights/watch-report over a made-up log.
source "$(dirname "$0")/../lib/lib.sh"
readonly TS_WORKTREE_LOSS=2026-11-25T10:02:00Z
readonly WANT_HEADER="watch-report: 6 lines, 1 sessions" WANT_RM_ROW="rm-rf           4          1    1       2"
readonly WANT_FOLDERS="folders: /a (3), /b (1)" WANT_SINCE_HEADER="watch-report: 5 lines"
readonly WANT_SINCE_ROW="rm-rf           3          1    1       1"
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
log="$tmp/w.jsonl"
line() { jq -nc --arg e "$1" --arg t "$2" --arg r "$3" --arg i "$4" --arg c "$5" --arg ts "$6" \
  '{ts: $ts, event: $e, session: "s", cwd: $c, tool_use_id: $t, tool: "Bash", rules: ($r | split(" ")), input: $i}' >>"$log"; }
line PreToolUse t1 rm-rf 'rm -rf node_modules' /a 2026-11-25T10:00:00Z
line PostToolUse t1 rm-rf 'rm -rf node_modules' /a 2026-11-25T10:00:01Z
line PreToolUse t2 rm-rf 'rm -rf node_modules' /a 2026-11-25T10:01:00Z
line PostToolUseFailure t2 rm-rf 'rm -rf node_modules' /a 2026-11-25T10:01:01Z
line PreToolUse t3 "rm-rf worktree-loss" 'cd /b && git clean -fd; rm -rf x' /b "$TS_WORKTREE_LOSS"
line PreToolUse t0 rm-rf 'rm -rf old' /a 2026-11-20T10:00:00Z
out="$("$src/kit/bin/insights/watch-report" "$log")"; check "report runs" 0 $?
contains "header" "$WANT_HEADER" "$out"
contains "rm-rf counts" "$WANT_RM_ROW" "$out"
contains "worktree-loss never ran" "worktree-loss   1          0    0       1" "$out"
contains "top input" "2x  rm -rf node_modules" "$out"
contains "folders" "$WANT_FOLDERS" "$out"
out="$("$src/kit/bin/insights/watch-report" --since 2026-11-25 "$log")"
contains "since filters" "$WANT_SINCE_HEADER" "$out"
contains "since counts" "$WANT_SINCE_ROW" "$out"
out="$("$src/kit/bin/insights/watch-report" "$tmp/none.jsonl")"; check "missing log" 0 $?; contains "missing named" "no log at" "$out"
[ "$fails" -eq 0 ] || echo "$out" >&2; exit "$fails"
