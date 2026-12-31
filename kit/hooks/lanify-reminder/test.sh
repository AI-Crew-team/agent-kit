#!/usr/bin/env bash
# Tests for run.sh TOOL: a temp HOME, projects, a stand-in for the Lanify connector's program; check what the hook says to
# each tool. No server, never the real program. Run directly or through kit/bin/doctor. Exit code = number of failures.
set -uo pipefail
for v in $(env | sed -n 's/=.*//;/^GIT_/p'); do unset "$v"; done
readonly TOOLS="claude codex grok antigravity"
readonly KEY=LAN
readonly DAY_SECONDS=86400 NEXT_DAY=1 AFTER_A_WEEK=8
readonly HANG_LIMIT_MS=3000 LINKED_LIMIT_MS=1000
readonly PUBLIC_URL=https://lanify.app/connect.sh
readonly CONNECT_COMMAND="curl -fsSL $PUBLIC_URL | sh"
# shellcheck disable=SC2088  # the line shows the tilde as it is
readonly ON_COMMAND="~/.local/bin/lanify on $KEY"
readonly WARM_UP=warm-up   # with this argument the stand-in ends at once
readonly OLD_EXIT=2 HANG_SECONDS=30 MS_PER_SECOND=1000
# No tool gets a field that blocks, denies or ends a turn.
readonly BLOCKING='["decision", "continue", "stopReason", "terminationBehavior", "errorMessage"]'
here="$(cd "$(dirname "$0")" && pwd)"
kit="$(cd -P "$here/../.." && pwd)"
readonly NO_COMMAND="bash '$kit/bin/host/lanify-sessions' no"
tmp="$(cd "$(mktemp -d)" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home" GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
mkdir -p "$HOME" "$tmp/bin" "$tmp/cwd"
unset AGENT_KIT_LANIFY_REMINDER AGENT_KIT_LOOP AGENT_KIT_PROJECT AGENT_KIT_OS
# a hook that reaches for the network would leave a line here
printf '#!/bin/sh\necho "$*" >>"%s/curl.log"\nexit 1\n' "$tmp" >"$tmp/bin/curl"; chmod +x "$tmp/bin/curl"
export PATH="$tmp/bin:$PATH"
fails=0
state="$HOME/.local/state/agent-kit/lanify-sessions/$KEY"
program="$HOME/.local/bin/lanify"
fail() { echo "  $*"; fails=$((fails + 1)); }

# connector MODE: the program, playing off, on, old (before v0.5.0) or hang
connector() {
  mkdir -p "$(dirname "$program")"
  { printf '#!/bin/sh\n[ "${1-}" != %s ] || exit 0\n' "$WARM_UP"
  case "$1" in
    off) printf 'echo %s\n' "'{\"on\":false,\"project\":null}'" ;;
    on) printf 'echo %s\n' "'{\"on\":true,\"project\":{\"id\":\"project-1\",\"key\":\"$KEY\"}}'" ;;
    old) printf 'echo "Usage: lanify on" >&2\nexit %s\n' "$OLD_EXIT" ;;
    hang) printf 'sleep %s\n' "$HANG_SECONDS" ;;
  esac; } >"$program"
  chmod +x "$program"
  # macOS checks a new program at its first start, which can take longer than the second the hook waits for an answer.
  "$program" "$WARM_UP"
}
project() {   # project DIR [TRACKER]: a repository with a committed adapter; no TRACKER, no adapter
  git init -q -b main "$1"
  echo x >"$1/file"
  [ -z "${2-}" ] || jq -nc --arg n "$2" --arg k "$KEY" '{tracker: {name: $n, project: $k}}' >"$1/agent-kit.json"
  git -C "$1" add -A; git -C "$1" -c user.name=t -c user.email=t@example.com commit -qm first
}
proj="$tmp/project"; project "$proj" lanify
project "$tmp/filetracker" "file"
project "$tmp/noadapter"

payload() {   # payload TOOL DIR: the start of a session as that tool sends it
  case "$1" in
    claude | codex) jq -nc --arg d "$2" '{hook_event_name: "SessionStart", source: "startup", cwd: $d, session_id: "s"}' ;;
    grok) jq -nc --arg d "$2" '{hookEventName: "session_start", cwd: $d, workspaceRoot: $d, source: "new", sessionId: "s"}' ;;
    antigravity) jq -nc --arg d "$2" '{hookEventName: "SessionStart", cwd: $d, conversationId: "c", workspacePaths: [$d]}' ;;
  esac
}
# run LABEL TOOL [DIR]: sets out; the hook exits 0 and says JSON or nothing
run() {
  local rc
  out="$(cd "$tmp/cwd" && payload "$2" "${3:-$proj}" | { bash "$here/run.sh" "$2"; rc=$?; cat >/dev/null; exit "$rc"; })"; rc=$?
  [ "$rc" = 0 ] || fail "$1: exit $rc"
  [ -z "$out" ] || jq -e . >/dev/null 2>&1 <<<"$out" || fail "$1: not JSON: $out"
}
silent() { run "$@"; [ -z "$out" ] || fail "$1: want nothing, got: $out"; }
line_of() {   # line_of TOOL: the line the person sees, from out
  case "$1" in
    antigravity) jq -r '.injectSteps[0].systemMessage.metadata.user_markdown // empty' <<<"$out" 2>/dev/null ;;
    *) jq -r '.systemMessage // empty' <<<"$out" 2>/dev/null ;;
  esac
}
has() { case "$3" in *"$2"*) ;; *) fail "$1: want '$2', got: ${3:-nothing}" ;; esac; }
# shaped LABEL TOOL: exactly the fields of that tool, and none that blocks
shaped() {
  local filter
  case "$2" in
    claude | codex) filter='(keys == ["hookSpecificOutput", "systemMessage"]) and (.hookSpecificOutput | keys == ["additionalContext", "hookEventName"])
      and .hookSpecificOutput.hookEventName == "SessionStart"' ;;
    grok) filter='keys == ["systemMessage"]' ;;
    antigravity) filter='(keys == ["injectSteps"]) and (.injectSteps | length == 1) and (.injectSteps[0] | keys == ["systemMessage"])
      and (.injectSteps[0].systemMessage | (keys == ["metadata", "systemMessage"]) and (.metadata | keys == ["user_markdown"]))' ;;
  esac
  jq -e "$filter" >/dev/null 2>&1 <<<"$out" || fail "$1: wrong fields: ${out:-nothing}"
  jq -e --argjson b "$BLOCKING" '[.. | objects | keys[]] - $b == [.. | objects | keys[]]' >/dev/null 2>&1 <<<"$out" || fail "$1: a blocking field, or nothing: ${out:-nothing}"
}
context_of() {   # context_of TOOL: what the model is told; grok gets nothing
  case "$1" in
    claude | codex) jq -r '.hookSpecificOutput.additionalContext // empty' <<<"$out" 2>/dev/null ;;
    antigravity) jq -r '.injectSteps[0].systemMessage.systemMessage // empty' <<<"$out" 2>/dev/null ;;
  esac
}
shown_ago() { mkdir -p "$state"; echo "$(($(date +%s) - $1 * DAY_SECONDS))" >"$state/shown"; }
forget() { rm -rf "$HOME/.local/state"; }
clean() { [ -z "$(git -C "$1" status --porcelain)" ] || fail "$2: git status is not clean: $(git -C "$1" status --porcelain)"; }
ms() { perl -MTime::HiRes=time -e 'printf "%.0f\n", time * shift' "$MS_PER_SECOND"; }

# --- day 0, 1 and 8 in each tool ---------------------------------------------------------------------------------------------
connector off
for tool in $TOOLS; do
  forget
  run "$tool, day 0" "$tool"
  shaped "$tool, day 0" "$tool"
  line="$(line_of "$tool")"
  has "$tool: the line names the command with the key" "$ON_COMMAND" "$line"
  has "$tool: the line names the way to say no" "$NO_COMMAND" "$line"
  [ -n "$line" ] && [ "$(wc -l <<<"$line" | tr -d ' ')" = 1 ] || fail "$tool: the line is not one line: ${line:-nothing}"
  case "$line" in *"$PUBLIC_URL"*) fail "$tool: the connect command though the program is there: $line" ;; esac
  [ "$tool" = grok ] || has "$tool: the model is told the line" "${line:-a line}" "$(context_of "$tool")"
  [ -f "$state/shown" ] || fail "$tool: the time of the reminder is not recorded"
  shown_ago "$NEXT_DAY"
  silent "$tool, day 1" "$tool"
  shown_ago "$AFTER_A_WEEK"
  run "$tool, day 8" "$tool"
  has "$tool, day 8" "$ON_COMMAND" "$(line_of "$tool")"
  shaped "$tool, day 8" "$tool"
done
clean "$proj" "after the reminders"

# --- no program on this computer ---------------------------------------------------------------------------------------------
rm -f "$program"
for tool in $TOOLS; do
  forget
  run "$tool, missing program" "$tool"
  shaped "$tool, missing program" "$tool"
  line="$(line_of "$tool")"
  has "$tool, missing program: the connect command" "$CONNECT_COMMAND" "$line"
  has "$tool, missing program: the command with the key" "$ON_COMMAND" "$line"
  has "$tool, missing program: the way to say no" "$NO_COMMAND" "$line"
  [ -n "$line" ] && [ "$(wc -l <<<"$line" | tr -d ' ')" = 1 ] || fail "$tool, missing program: the line is not one line"
  urls="$(grep -oE 'https?://[^ "\\]+' <<<"$out" | sort -u)"
  [ "$urls" = "$PUBLIC_URL" ] || fail "$tool, missing program: addresses other than the public one: ${urls:-none}"
done
forget
(cd "$proj" && bash "$kit/bin/host/lanify-sessions" no >/dev/null 2>&1) || fail "missing program, a no: the line's own command failed"
for tool in $TOOLS; do silent "$tool, missing program, after a no" "$tool"; done
clean "$proj" "after a no"

# --- a connector before v0.5.0 -----------------------------------------------------------------------------------------------
forget; connector old
for tool in $TOOLS; do silent "$tool, connector before v0.5.0" "$tool"; done

# --- nothing to say ----------------------------------------------------------------------------------------------------------
forget; connector on
for tool in $TOOLS; do silent "$tool, linked folder" "$tool"; done

connector off
forget; mkdir -p "$state"; : >"$state/declined"
for tool in $TOOLS; do silent "$tool, after a no" "$tool"; done

forget
for tool in $TOOLS; do
  silent "$tool, file tracker" "$tool" "$tmp/filetracker"
  silent "$tool, no adapter" "$tool" "$tmp/noadapter"
  AGENT_KIT_LANIFY_REMINDER=off silent "$tool, off switch" "$tool"
  AGENT_KIT_LOOP=1 silent "$tool, the loop" "$tool"
done

forget; connector hang
started="$(ms)"; silent "hanging program" claude; took=$(($(ms) - started))
[ "$took" -lt "$HANG_LIMIT_MS" ] || fail "hanging program: the hook took $took ms"

# a file where the state folder belongs: no time can be recorded, so the line would show at each start
connector off; forget; mkdir -p "$HOME/.local"; : >"$HOME/.local/state"
for tool in $TOOLS; do silent "$tool, state folder that cannot be written" "$tool"; done
rm -f "$HOME/.local/state"

# --- the start of a session stays fast ---------------------------------------------------------------------------------------
connector on; shown_ago "$AFTER_A_WEEK"
started="$(ms)"; silent "linked folder, an old reminder" claude; took=$(($(ms) - started))
[ "$took" -lt "$LINKED_LIMIT_MS" ] || fail "linked folder: the hook took $took ms"

# --- a payload that says nothing ---------------------------------------------------------------------------------------------
connector off; forget
for tool in $TOOLS; do
  for bad in "" "not json" "[]"; do
    out="$(cd "$tmp/cwd" && printf '%s' "$bad" | { bash "$here/run.sh" "$tool"; rc=$?; cat >/dev/null; exit "$rc"; })"; rc=$?
    [ "$rc" = 0 ] || fail "$tool, payload '$bad': exit $rc"
    [ -z "$out" ] || fail "$tool, payload '$bad', outside a project: $out"
  done
done

# --- a marked branch (stages/loop-branch) in the call's folder is the loop --------------------------------------------------
lb="$kit/bin/stages/loop-branch"
if [ -x "$lb" ]; then
  connector off; forget
  git -C "$proj" switch -q -c loop-work
  (cd "$proj" && "$lb" add loop-work >/dev/null 2>&1) || fail "loop-branch add failed"
  for tool in $TOOLS; do silent "$tool, a marked branch" "$tool"; done
  git -C "$proj" switch -q main
  run "after the marked branch" claude
  has "on an unmarked branch the line is back" "$ON_COMMAND" "$(line_of claude)"
  git -C "$proj" branch -q -D loop-work
else
  fail "marked branch: kit/bin/stages/loop-branch is missing"
fi

[ ! -e "$tmp/curl.log" ] || fail "the hook ran curl"
clean "$proj" "at the end"
[ "$fails" = 0 ] && echo "lanify-reminder: all tests pass"
exit "$fails"
