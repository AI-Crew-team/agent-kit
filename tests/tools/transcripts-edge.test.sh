#!/usr/bin/env bash
# kit/bin/insights/check-history and kit/bin/insights/repeats. Transcripts are generated here (made up, no real text),
# so tests/tools/transcripts.test.sh and its fixture keep their counts.
#  - check-history counts check-commit runs whose path is quoted and runs behind `timeout N`, and still skips
#    commands that only mention the name (grep, rg, echo, cat of a doc).
#  - repeats prints a URL as U, not as part of a path (`https://host/x` was `https:/P`).
source "$(dirname "$0")/../lib/lib.sh"
readonly SNIPPET_CHARS=700 SHOW_LINES=3 TIMEOUT_PLAIN=120 TIMEOUT_LONG=300 TIMEOUT_SHORT=30
readonly WANT_PASS=2 WANT_WEEK_CALLS=6 URL_SESSIONS=3 WANT_SESSIONS=3 WANT_USES_TWO_URLS=6 WANT_USES_ONE_URL=3
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME"
unset CLAUDE_CONFIG_DIR
bin="$src/kit/bin/insights"
profile="$tmp/profile"; proj="$profile/projects/-home-u-edge"; mkdir -p "$proj"

has()   { grep -qE -- "$2" <<<"$3" || { echo "  $1: no line matching /$2/ in: $(head -c "$SNIPPET_CHARS" <<<"$3")"; fails=$((fails+1)); }; }
hasnt() { ! grep -qE "kit/bin/[a-z-]+: No such file" <<<"$3" || { echo "  $1: command is missing"; fails=$((fails+1)); return; }
  ! grep -qE -- "$2" <<<"$3" || { echo "  $1: output has a line matching /$2/: $(grep -E -- "$2" <<<"$3" | head -n "$SHOW_LINES")"; fails=$((fails+1)); }; }
colp() { printf '(^|[[:space:]])%s' "$1"; }

n=0
call() {   # call FILE COMMAND RESULT: one Bash tool_use and its tool_result, unique ids
  n=$((n+1))
  jq -nc --arg id "e$n" --arg c "$2" --arg s "$(basename "$1" .jsonl)" '{type: "assistant", uuid: ("u" + $id), sessionId: $s,
    timestamp: "2026-12-02T10:00:00.000Z", message: {id: ("m" + $id), role: "assistant",
    content: [{type: "tool_use", id: $id, name: "Bash", input: {command: $c}}]}}' >>"$1"
  jq -nc --arg id "e$n" --arg r "$3" --arg s "$(basename "$1" .jsonl)" '{type: "user", uuid: ("r" + $id), sessionId: $s,
    timestamp: "2026-12-02T10:00:01.000Z", message: {role: "user", content: [{type: "tool_result", tool_use_id: $id, content: $r}]}}' >>"$1"
}

# --- check-history: one call per label, so a miss shows as a zero ------------------------------------------------------
f="$proj/sess-ch.jsonl"
# shellcheck disable=SC2088  # a literal ~ in the command text, as the agent typed it
call "$f" '~/.claude/kit-bin/checks/check-commit abc123' 'check-commit: passed before for this HEAD'           # plain: always counted
call "$f" '"$HOME/.claude/kit-bin/checks/check-commit" abc123' 'check-commit: passed'                           # quoted path
call "$f" 'timeout '"$TIMEOUT_PLAIN"' check-commit abc123' 'check-commit: the check failed'                              # behind timeout
call "$f" 'timeout '"$TIMEOUT_LONG"' "$HOME/agent-kit/kit/bin/checks/check-commit" abc123' 'check-commit: tree is not clean'   # both
call "$f" 'cd "$HOME/proj" && "$HOME/.claude/kit-bin/checks/check-commit" abc123' 'check-commit: HEAD is def456' # quoted, after cd &&
call "$f" "'$HOME/.claude/kit-bin/checks/check-commit' abc123" 'check-commit: passed'                             # single-quoted path
# Only mention the name: none of these may count (each result says "passed", so a miscount shows under pass).
call "$f" 'grep -n check-commit docs/stages.md' 'check-commit passed'
call "$f" 'grep -rn "check-commit" docs/' 'check-commit passed'
call "$f" 'timeout '"$TIMEOUT_SHORT"' grep -n check-commit kit/bin/doctor' 'check-commit passed'
call "$f" 'rg "check-commit" ~/.claude' 'check-commit passed'
call "$f" 'echo "run check-commit before you say done"' 'check-commit passed'
call "$f" 'cat docs/check-commit.md' 'check-commit passed'
call "$f" 'git log --oneline -- kit/bin/checks/check-commit' 'check-commit passed'
call "$f" 'ls "$HOME/.claude/kit-bin/checks/check-commit"' 'check-commit passed'
call "$f" 'timeout '"$TIMEOUT_SHORT"' cat "$HOME/.claude/kit-bin/checks/check-commit"' 'check-commit passed'

out="$("$bin/check-history" --profile "$profile" --since 2026-01-01 2>&1)"; rc=$?; check "check-history" 0 "$rc"
has "plain call, passed before: 1" "$(colp pass-recorded)[[:space:]]+1([[:space:]]|$)" "$out"
has "double-quoted path (and single-quoted): pass 2, the greps and docs add none" "$(colp pass)[[:space:]]+${WANT_PASS}([[:space:]]|$)" "$out"
has "behind timeout N: fail 1" "$(colp fail)[[:space:]]+1([[:space:]]|$)" "$out"
has "timeout N and a quoted path: dirty-tree 1" "$(colp refused/dirty-tree)[[:space:]]+1([[:space:]]|$)" "$out"
has "cd && and a quoted path: head-mismatch 1" "$(colp refused/head-mismatch)[[:space:]]+1([[:space:]]|$)" "$out"
has "the greps, rg, echo, cat, ls and git log add no unknown" "$(colp unknown)[[:space:]]+0([[:space:]]|$)" "$out"
has "6 calls in the week of 2026-12-02 (ISO week 49)" "(2026-W49|2026-11-30).*(^|[[:space:]])${WANT_WEEK_CALLS}([[:space:]]|$)" "$out"

# --- repeats: URLs ----------------------------------------------------------------------------------------------------
# Three sessions, each with two different URLs after the same command: one form `curl -s U`, 3 sessions, 6 uses.
for s in $(seq 1 "$URL_SESSIONS"); do
  g="$proj/sess-url$s.jsonl"
  call "$g" 'curl -s https://example.com/api/v1/items' 'ok'
  call "$g" 'curl -s http://localhost:3000/health?x=1' 'ok'
  call "$g" 'curl -o /tmp/out.json https://example.com/data/file.json' 'ok'
  call "$g" 'git clone https://github.com/someone/repo.git' 'ok'
  call "$g" 'cat /tmp/notes.txt' 'ok'
done
out="$("$bin/repeats" --profile "$profile" --since 2026-01-01 2>&1)"; rc=$?; check "repeats" 0 "$rc"
has "URLs become U: two hosts, one form" "$(colp "$WANT_SESSIONS")[[:space:]]+${WANT_USES_TWO_URLS}[[:space:]]+curl -s U[[:space:]]*\$" "$out"
has "a path before a URL: P then U" "$(colp "$WANT_SESSIONS")[[:space:]]+${WANT_USES_ONE_URL}[[:space:]]+curl -o P U[[:space:]]*\$" "$out"
has "git clone URL" "$(colp "$WANT_SESSIONS")[[:space:]]+${WANT_USES_ONE_URL}[[:space:]]+git clone U[[:space:]]*\$" "$out"
has "plain paths are still P" "$(colp "$WANT_SESSIONS")[[:space:]]+${WANT_USES_ONE_URL}[[:space:]]+cat P[[:space:]]*\$" "$out"
hasnt "no half-masked URL (https:/P)" 'https?:/|://|example\.com|localhost|github\.com' "$out"

exit "$fails"
