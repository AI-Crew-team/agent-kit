#!/usr/bin/env bash
# Tests for run.sh TOOL: a temp HOME, made-up projects and payloads in the shapes the four tools send after a tool call. A
# successful launch of a thread whose first line is a stage command writes {"leave": "<task>"} to the session's note for the
# Lanify connector; everything else writes nothing. The hook is silent and exits 0. No server, no connector. Run directly or
# through kit/bin/doctor. Exit code = number of failures.
set -uo pipefail
for v in $(env | sed -n 's/=.*//;/^GIT_/p'); do unset "$v"; done
readonly TOOLS="claude codex grok antigravity"
readonly LAUNCH=t3_thread_launch MANY=create_threads
readonly KEY=KIT
readonly NUMBER=9
readonly ITEM="$KEY-$NUMBER"
readonly OTHER_ITEM="$KEY-10"
readonly THIRD_ITEM="$KEY-11"
readonly LOCAL_SLICE=8.1
readonly SERVER=t3-code
readonly CODEX_SERVER=t3_code
readonly OTHER_SERVER=other_server
readonly REFUSAL="launch refused"
readonly ALIAS=ship-it PLAY_ALIAS=try-it RELEASE_ALIAS=send-it NOT_ALIAS=look-at
here="$(cd "$(dirname "$0")" && pwd)"
kit="$(cd -P "$here/../.." && pwd)"
tmp="$(cd "$(mktemp -d)" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home" GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
unset AGENT_KIT_PROJECT AGENT_KIT_LIVE_NOTE AGENT_KIT_LANIFY_PROJECT AGENT_KIT_TOOL AGENT_KIT_OS CLAUDE_CONFIG_DIR \
  CLAUDE_CODE_SESSION_ID CODEX_THREAD_ID ANTIGRAVITY_CONVERSATION_ID GROK_SESSION_ID
connector="$HOME/.config/lanify-connect"; notes="$connector/notes"
mkdir -p "$connector" "$tmp/elsewhere"
set_up() { echo '{"/a": {"written": "0"}}' >"$connector/setup.json"; }
set_up
fails=0
fail() { echo "  $*"; fails=$((fails + 1)); }

project() {   # project DIR [TRACKER]: a repository with an adapter; no TRACKER, no adapter
  git init -q -b main "$1"
  [ -z "${2-}" ] || jq -nc --arg n "$2" --arg k "$KEY" '{tracker: {name: $n, project: $k}}' >"$1/agent-kit.json"
}
proj="$tmp/project"; project "$proj" Lanify
project "$tmp/filetracker" "the file tracker"
project "$tmp/noadapter"

alias_skill() {   # alias_skill FOLDER NAME STAGE: the alias skill the installer renders
  mkdir -p "$1/skills/$2"
  printf -- '---\nname: %s\n---\n<!-- agent-kit alias-of: %s -->\n' "$2" "$3" >"$1/skills/$2/SKILL.md"
}
alias_skill "$HOME/.claude" "$ALIAS" build
alias_skill "$HOME/.claude" "$PLAY_ALIAS" playtest
alias_skill "$HOME/.claude" "$RELEASE_ALIAS" release
mkdir -p "$HOME/.claude/skills/$NOT_ALIAS"; printf -- '---\nname: %s\n---\nBody.\n' "$NOT_ALIAS" >"$HOME/.claude/skills/$NOT_ALIAS/SKILL.md"

sid_of() { echo "session-$1"; }
launch_args() { jq -nc --arg m "$1" '{title: "a", message: $m}'; }   # launch_args MESSAGE
many_args() { jq -nc '{threads: [$ARGS.positional[] | {title: "c", prompt: .}]}' --args "$@"; }   # many_args PROMPT...

# payload TOOL ok|failed NAME ARGS [DIR [SERVER]]: what the tool's hook receives after the call of NAME with ARGS
payload() {
  local tool="$1" outcome="$2" name="$3" args="$4" dir="${5:-$proj}" server="${6:-}" sid
  sid="$(sid_of "$tool")"
  case "$tool" in
    claude) jq -nc --arg s "$sid" --arg d "$dir" --arg n "mcp__${server:-$SERVER}__$name" --argjson a "$args" --arg o "$outcome" --arg e "$REFUSAL" '
      {session_id: $s, cwd: $d, permission_mode: "default", tool_name: $n, tool_input: $a, tool_use_id: "call_0"}
      + if $o == "ok" then {hook_event_name: "PostToolUse", tool_response: [{type: "text", text: "{\"threadId\": \"stub-1\"}"}]}
        else {hook_event_name: "PostToolUseFailure", error: $e, is_interrupt: false} end' ;;
    codex) jq -nc --arg s "$sid" --arg d "$dir" --arg n "mcp__${server:-$CODEX_SERVER}__$name" --argjson a "$args" --arg o "$outcome" '
      {session_id: $s, turn_id: "turn-1", cwd: $d, hook_event_name: "PostToolUse", permission_mode: "default", tool_name: $n,
       tool_input: $a, tool_use_id: "call_0", tool_response: {content: [{type: "text", text: "{}"}], isError: ($o != "ok")}}' ;;
    grok) jq -nc --arg s "$sid" --arg d "$dir" --arg n "${server:-$SERVER}__$name" --argjson a "$args" --arg o "$outcome" --arg e "$REFUSAL" '
      {tool_name: $n, tool_input: $a} as $call
      | {sessionId: $s, session_id: $s, cwd: $d, workspaceRoot: $d, toolName: $n, toolUseId: "call_0", toolInput: $call,
         tool_name: $n, tool_input: $call, tool_use_id: "call_0"}
      + if $o == "ok" then {hookEventName: "post_tool_use", hook_event_name: "PostToolUse",
          toolResult: {success: {content: []}}, tool_response: {success: {content: []}}}
        else {hookEventName: "post_tool_use_failure", hook_event_name: "PostToolUseFailure", error: $e} end' ;;
    antigravity) jq -nc --arg s "$sid" --arg d "$dir" --arg n "$name" --arg v "${server:-$SERVER}" --argjson a "$args" --arg o "$outcome" --arg e "$REFUSAL" '
      {conversationId: $s, rootConversationId: $s, cwd: $d, workspacePaths: [$d], hookEventName: "PostToolUse",
       toolCall: {id: "call-0", name: "call_mcp_tool", args: {ServerName: $v, ToolName: $n, Arguments: $a}},
       error: (if $o == "ok" then "" else $e end), result: (if $o == "ok" then "{}" else "" end)}' ;;
  esac
}

file() { echo "$notes/$(sid_of "$1").json"; }
note() { jq -cS . "$(file "$1")" 2>/dev/null || echo none; }
leave_note() { jq -ncS --arg t "$1" '{leave: $t}'; }
fresh() { rm -rf "$notes"; }
# hook LABEL RUN_AS [HOOK]: feeds stdin to the hook from a folder that is no project; it exits 0 and says nothing
hook() {
  local out rc
  out="$(cd "$tmp/elsewhere" && bash "${3:-$here/run.sh}" "$2" 2>&1)"; rc=$?
  [ "$rc" = 0 ] || fail "$1: exit $rc"
  [ -z "$out" ] || fail "$1: want no output, got: $out"
}
# leaves LABEL TOOL ITEM NAME ARGS: a successful call leaves the item
leaves() {
  fresh
  payload "$2" ok "$4" "$5" | hook "$1" "$2"
  [ "$(note "$2")" = "$(leave_note "$3")" ] || fail "$1: want the note $(leave_note "$3"), got $(note "$2")"
}
nothing_written() { [ -z "$(find "$notes" -type f 2>/dev/null)" ] || fail "$1: a note was written: $(cat "$notes"/* 2>/dev/null)"; }
stays() {   # stays LABEL TOOL NAME ARGS: a successful call writes nothing
  fresh
  payload "$2" ok "$3" "$4" | hook "$1" "$2"
  nothing_written "$1"
}

# --- each tool: a launch, many threads, a failed call ------------------------------------------------------------------------
for tool in $TOOLS; do
  leaves "$tool: /build on the first line" "$tool" "$ITEM" "$LAUNCH" "$(launch_args "/build $ITEM"$'\n'"rest")"
  leaves "$tool: $MANY" "$tool" "$ITEM" "$MANY" "$(many_args "\$playtest $ITEM")"
  for command in "/planning" "/playtest" "\$build" "\$planning" "/$ALIAS" "\$$ALIAS" "/$PLAY_ALIAS"; do
    leaves "$tool: $command" "$tool" "$ITEM" "$LAUNCH" "$(launch_args "$command $ITEM")"
    leaves "$tool: $command in $MANY" "$tool" "$ITEM" "$MANY" "$(many_args "$command $ITEM")"
  done
  for name in "$LAUNCH" "$MANY"; do
    args="$(launch_args "/build $ITEM")"; [ "$name" = "$LAUNCH" ] || args="$(many_args "/build $ITEM")"
    fresh
    payload "$tool" failed "$name" "$args" | hook "$tool: a failed $name" "$tool"
    nothing_written "$tool: a failed $name"
    mkdir -p "$notes"; echo '{"role": "Build", "task": "'"$ITEM"'"}' >"$(file "$tool")"; before="$(cat "$(file "$tool")")"
    payload "$tool" failed "$name" "$args" | hook "$tool: a failed $name over a note" "$tool"
    [ "$(cat "$(file "$tool")")" = "$before" ] || fail "$tool: a failed $name changed the note"
  done
  stays "$tool: a command on line two" "$tool" "$LAUNCH" "$(launch_args "Please go on."$'\n'"/build $ITEM")"
  stays "$tool: a command after an empty first line" "$tool" "$LAUNCH" "$(launch_args $'\n'"/build $ITEM")"
  stays "$tool: a command on line two of a prompt" "$tool" "$MANY" "$(many_args "Notes"$'\n'"/build $ITEM")"
  # a launch for another item adds its leave and keeps the old stage aside, under keys the connector does not apply again
  mkdir -p "$notes"; echo '{"role": "Build", "task": "'"$ITEM"'"}' >"$(file "$tool")"
  payload "$tool" ok "$LAUNCH" "$(launch_args "/build $OTHER_ITEM")" | hook "$tool: another item" "$tool"
  [ "$(note "$tool")" = "$(jq -ncS --arg t "$ITEM" --arg l "$OTHER_ITEM" '{kept_role: "Build", kept_task: $t, leave: $l}')" ] ||
    fail "$tool: another item: got $(note "$tool")"
done

# --- the message -------------------------------------------------------------------------------------------------------------
for text in "/build #$ITEM" "/build $ITEM and then report back" "/build $NUMBER" "/build #$NUMBER" "/build kit-$NUMBER"; do
  leaves "the text '$text'" claude "$ITEM" "$LAUNCH" "$(launch_args "$text")"
done
for text in "Please run /build $ITEM" "/build" "/release $ITEM" "/buildx $ITEM" "build $ITEM" "/build $LOCAL_SLICE" \
  "/$RELEASE_ALIAS $ITEM" "/$NOT_ALIAS $ITEM" "Look at $ITEM"; do
  stays "the text '$text'" claude "$LAUNCH" "$(launch_args "$text")"
done
custom="$tmp/claude-config"; alias_skill "$custom" own-build build
CLAUDE_CONFIG_DIR="$custom" leaves "an alias in CLAUDE_CONFIG_DIR" claude "$ITEM" "$LAUNCH" "$(launch_args "/own-build $ITEM")"
fresh
payload claude ok "$LAUNCH" "$(launch_args "/build $ITEM")" "$proj" "$OTHER_SERVER" | hook "another server name" claude
[ "$(note claude)" = "$(leave_note "$ITEM")" ] || fail "another server name: got $(note claude)"
stays "another tool with such a message" claude send_message "$(launch_args "/build $ITEM")"
leaves "a later thread of $MANY has the command" claude "$ITEM" "$MANY" "$(many_args "Look around" "/build $ITEM")"

# --- once for each thread that names an item ---------------------------------------------------------------------------------
copy="$tmp/kit"; mkdir -p "$copy/hooks"; cp -R "$kit/bin" "$copy/"; cp -R "$here" "$copy/hooks/thread-leave"
calls="$tmp/calls"
mv "$copy/bin/stages/live-note" "$copy/bin/stages/live-note.real"
printf '#!/usr/bin/env bash\necho "$*" >>"%s"\nexec "$(dirname "$0")/live-note.real" "$@"\n' "$calls" >"$copy/bin/stages/live-note"
chmod +x "$copy/bin/stages/live-note"
fresh; : >"$calls"
payload claude ok "$MANY" "$(many_args "/build $ITEM" "Only notes" "/planning $OTHER_ITEM" "\$playtest $THIRD_ITEM")" |
  hook "three commands in four threads" claude "$copy/hooks/thread-leave/run.sh"
want="$(for item in "$ITEM" "$OTHER_ITEM" "$THIRD_ITEM"; do echo "leave $item --session $(sid_of claude)"; done)"
[ "$(cat "$calls")" = "$want" ] || fail "one call for each thread with a command: got: $(cat "$calls")"

# --- the payload -------------------------------------------------------------------------------------------------------------
# Grok also reads ~/.claude settings and may run the claude entry: the payload is read by its shape
fresh
payload grok ok "$LAUNCH" "$(launch_args "/build $ITEM")" | hook "grok's payload in the claude entry" claude
[ "$(note grok)" = "$(leave_note "$ITEM")" ] || fail "grok's payload in the claude entry: got $(note grok)"
# the session is the payload's, not one of the environment
fresh
payload codex ok "$LAUNCH" "$(launch_args "/build $ITEM")" |
  CLAUDE_CODE_SESSION_ID=outer-session hook "the payload's session" codex
[ "$(note codex)" = "$(leave_note "$ITEM")" ] && [ ! -e "$notes/outer-session.json" ] || fail "the payload's session: got $(note codex)"
# an Antigravity subagent: the connector names a session by its root conversation
fresh
payload antigravity ok "$LAUNCH" "$(launch_args "/build $ITEM")" | jq -c '.conversationId = "child-conversation"' |
  hook "a subagent's call" antigravity
[ "$(note antigravity)" = "$(leave_note "$ITEM")" ] && [ ! -e "$notes/child-conversation.json" ] ||
  fail "a subagent's call: the note is not the root conversation's: $(ls "$notes" 2>/dev/null)"
fresh; mkdir -p "$notes"; echo '{"role": "Build", "task": "'"$ITEM"'", "end": "SUCCEEDED"}' >"$(file claude)"
payload claude ok "$LAUNCH" "$(launch_args "/build $ITEM")" | hook "over a note with an end" claude
[ "$(note claude)" = "$(jq -ncS --arg t "$ITEM" '{leave: $t, end: "SUCCEEDED"}')" ] || fail "over a note with an end: got $(note claude)"
fresh
for text in "" "not json {{{" "[]" "{}" '{"tool_name": "mcp__t3-code__t3_thread_launch"}'; do
  printf '%s' "$text" | hook "the input '$text'" claude
done
nothing_written "broken inputs"

# --- where nothing happens ---------------------------------------------------------------------------------------------------
for dir in "$tmp/filetracker" "$tmp/noadapter" "$tmp/elsewhere"; do
  for tool in $TOOLS; do
    fresh
    payload "$tool" ok "$LAUNCH" "$(launch_args "/build $ITEM")" "$dir" | hook "$tool in $(basename "$dir")" "$tool"
    nothing_written "$tool in $(basename "$dir")"
  done
done
fresh
payload claude ok "$LAUNCH" "$(launch_args "/build $ITEM")" | AGENT_KIT_LIVE_NOTE=off hook "the switch off" claude
nothing_written "the switch off"
rm -f "$connector/setup.json"
for tool in $TOOLS; do
  fresh
  payload "$tool" ok "$LAUNCH" "$(launch_args "/build $ITEM")" | hook "$tool with no setup.json" "$tool"
  [ ! -e "$notes" ] || fail "$tool with no setup.json: a notes folder was made"
done
rm -rf "$connector"
payload claude ok "$LAUNCH" "$(launch_args "/build $ITEM")" | hook "no connector folder" claude
[ ! -e "$connector" ] || fail "no connector folder: something was made"

for line in "origin: own" "licence: MIT" "share: yes"; do
  grep -qx "$line" "$here/meta.yaml" 2>/dev/null || fail "meta.yaml lacks '$line'"
done
exit "$fails"
