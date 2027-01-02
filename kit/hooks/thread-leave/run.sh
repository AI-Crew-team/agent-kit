#!/usr/bin/env bash
# thread-leave TOOL: after a tool call that opened a T3 Code thread whose first line is a stage command for a task, write the
# note {"leave": "<task>"} (stages/live-note leave), so that the Lanify connector takes this session off the task when its
# turn ends. TOOL is claude, codex, grok or antigravity, the hooks file that runs it. The payload is read by its shape: Grok
# also reads ~/.claude and may run the claude entry.
#
# Counted: t3_thread_launch (`message`) and create_threads (each `threads[].prompt`) of any MCP server, only when the call
# succeeded, and only /planning, /build, /playtest, their $ forms and the user's own names for them (the alias-of skills).
# It never blocks a call or says anything: any error means no output, exit 0. Off: AGENT_KIT_LIVE_NOTE=off. Works with
# bash 3.2.

readonly TOOL_CLAUDE=claude TOOL_CODEX=codex TOOL_GROK=grok TOOL_ANTIGRAVITY=antigravity
readonly EXTRA_PATH=/opt/homebrew/bin:/usr/local/bin
readonly STAGES="planning build playtest"
readonly LAUNCH_TOOL=t3_thread_launch MANY_TOOL=create_threads
readonly ANTIGRAVITY_MCP_TOOL=call_mcp_tool
readonly CLAUDE_DIR_DEFAULT_REL=.claude
# An alias skill's marker line, as `grep -H` prints it, to the alias name when it stands for one of the stages.
readonly ALIAS_MARK_RE='^<!-- agent-kit alias-of: [a-z]* -->$'
readonly ALIAS_LINE_TO_PAIR='s|^.*/skills/\([A-Za-z0-9_-]*\)/SKILL\.md:<!-- agent-kit alias-of: \([a-z]*\) -->$|\1 \2|p'

# The session id, the folder, then the item of each thread whose first line is a stage command. Nothing for a failed call
# (an `error`, or Codex's tool_response.isError), another tool or no such line. Antigravity names the MCP tool inside its
# arguments, and Grok nests the arguments one level down.
readonly PAYLOAD_JQ='
  objects
  | select((.error // "") == "" and ((.tool_response | objects | .isError) // false) != true)
  | (if (.toolCall | type) == "object" then
       .toolCall
       | if .name == $mcp then {name: .args.ToolName, args: .args.Arguments} else {name, args} end
     else {name: .tool_name, args: .tool_input} end) as $call
  | ($call.args | if (.tool_input | type) == "object" then .tool_input else . end) as $args
  | ($call.name | strings) as $name
  | [ if ($name | test("(^|_)" + $launch + "$")) then $args.message
      elif ($name | test("(^|_)" + $many + "$")) then $args.threads[]?.prompt?
      else empty end
      | strings | split("\n")[0] // "" | rtrimstr("\r")
      | capture("^[/$](?:" + $commands + ")[ \t]+(?<item>#?(?:[A-Za-z][A-Za-z0-9]*-)?[0-9]+)(?:[ \t]|$)").item ] as $items
  | select($items != [])
  | ((.session_id // .sessionId // .rootConversationId // .conversationId) | strings | select(test("\\S"))) as $session
  | $session, .cwd, $items[]'

here="$(cd -P "$(dirname "$0")" && pwd)"
kit="$(cd -P "$here/../.." && pwd)"

# commands: the stage names and the user's own names for them, as a regex alternation.
commands() {
  local own stage names="${STAGES// /|}"
  while read -r own stage; do
    case " $STAGES " in *" $stage "*) names="$names|$own" ;; esac
  done < <(grep -H -m 1 "$ALIAS_MARK_RE" "${CLAUDE_CONFIG_DIR:-$HOME/$CLAUDE_DIR_DEFAULT_REL}"/skills/*/SKILL.md 2>/dev/null \
    | sed -n "$ALIAS_LINE_TO_PAIR")
  printf '%s' "$names"
}

main() {
  local input parsed sid cwd item
  case "${1:-}" in "$TOOL_CLAUDE" | "$TOOL_CODEX" | "$TOOL_GROK" | "$TOOL_ANTIGRAVITY") ;; *) return 0 ;; esac
  export PATH="$PATH:$EXTRA_PATH"
  command -v jq >/dev/null 2>&1 || return 0
  input="$(cat)"
  # Most calls open no thread: they end here.
  case "$input" in *"$LAUNCH_TOOL"* | *"$MANY_TOOL"*) ;; *) return 0 ;; esac
  parsed="$(jq -r --arg mcp "$ANTIGRAVITY_MCP_TOOL" --arg launch "$LAUNCH_TOOL" --arg many "$MANY_TOOL" \
    --arg commands "$(commands)" "$PAYLOAD_JQ" <<<"$input")"
  [ -n "$parsed" ] || return 0
  unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE
  {
    read -r sid && read -r cwd && [ -n "$cwd" ] && cd "$cwd" || return 0
    while read -r item; do
      bash "$kit/bin/stages/live-note" leave "$item" --session "$sid" </dev/null
    done
  } <<<"$parsed"
}

main "${1:-}" >/dev/null 2>&1 || true
exit 0
