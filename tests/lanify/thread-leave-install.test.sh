#!/usr/bin/env bash
# The real kit's thread-leave hook in the four tools: install registers it once after a tool call, beside the person's own
# hook and the kit's other hooks, the installed command writes the leave note for that tool's payload, a second install adds
# nothing, uninstall takes it out. Codex is told to trust it. Throwaway homes under mktemp; never a real profile.
source "$(dirname "$0")/../lib/lib.sh"
readonly TOOLS="claude codex grok antigravity"
readonly NAMED_ARGS=2   # the tool and the profile
readonly HOOK_REL=hooks/thread-leave/run.sh
readonly OTHER_KIT_HOOKS="lanify-reminder leftovers"
readonly GUARD_REL=hooks/command-guard/run.sh GUARD_MEMBER=agent-kit-guard
readonly MINE="true a-hook-of-mine"
readonly KEY=KIT
readonly ITEM="$KEY-9"
readonly SESSION=11111111-2222-3333-4444-555555555555
readonly ENV_SESSION=99999999-8888-7777-6666-555555555555   # a session id of the environment, not of the payload
readonly BLANK="   "
readonly T3_HASH=0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef
tmp="$(cd "$(mktemp -d)" && pwd -P)"; trap 'chmod -R u+w "$tmp" 2>/dev/null; rm -rf "$tmp"' EXIT
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
unset CLAUDE_CONFIG_DIR CODEX_HOME GROK_HOME T3CODE_HOME AGENT_KIT_PROJECT AGENT_KIT_OS AGENT_KIT_LIVE_NOTE \
  AGENT_KIT_LANIFY_PROJECT AGENT_KIT_TOOL

proj="$tmp/project"; git init -q -b main "$proj"
jq -nc --arg k "$KEY" '{tracker: {name: "Lanify", project: $k}}' >"$proj/agent-kit.json"

bad() { echo "  $*"; fails=$((fails+1)); }
install_for() {   # install_for TOOL PROFILE [ARGS...]
  local tool="$1" profile="$2"; shift "$NAMED_ARGS"
  case "$tool" in
    claude) "$src/kit/bin/install" --profile "$profile" --no-brain --no-projects "$@" 2>&1 ;;
    *) "$src/kit/bin/install" --target "$tool" --profile "$profile" "$@" 2>&1 ;;
  esac
}
# entries FILE TOOL: the groups that run after a tool call, as {matcher, hooks}, one per line
entries() {
  if [ "$2" = antigravity ]; then jq -c '.[] | .PostToolUse[]?' "$1" 2>/dev/null
  else jq -c '.hooks.PostToolUse[]?' "$1" 2>/dev/null; fi
}
commands() { entries "$1" "$2" | jq -r '.hooks[]?.command'; }
# called TOOL NAME: the name the tool gives its matcher for the launch tool NAME
called() {
  case "$1" in
    claude) echo "mcp__t3-code__$2" ;;
    codex) echo "mcp__t3_code__$2" ;;
    grok) echo "t3-code__$2" ;;
    antigravity) echo call_mcp_tool ;;
  esac
}
registered() {   # registered LABEL FILE TOOL
  local name n
  [ "$(jq --arg h "$HOOK_REL" '[.. | strings | select(contains($h))] | length' "$2")" = 1 ] &&
    [ "$(commands "$2" "$3" | grep -c "$HOOK_REL")" = 1 ] || { bad "$1: not registered exactly once after a tool call"; return; }
  commands "$2" "$3" | grep "$HOOK_REL" | grep -Eq "run\.sh'? $3\$" || bad "$1: the command does not name its tool"
  for name in t3_thread_launch create_threads; do
    n="$(called "$3" "$name")"
    entries "$2" "$3" | jq -e -s --arg h "$HOOK_REL" --arg n "$n" 'map(select(any(.hooks[]; .command | contains($h)))) | .[0]
      | (.matcher // "") as $m | ($m == "" or $m == "*" or ($n | test($m))) and all(.hooks[]; .type == "command" and .timeout > 0
        and (has("failClosed") or has("onFailure") | not))' >/dev/null || bad "$1: the entry does not run for $n, or may block"
  done
  if [ "$3" = antigravity ]; then
    jq -e --arg g "$GUARD_MEMBER" --arg h "$HOOK_REL" '.[$g] | tostring | contains($h) | not' "$2" >/dev/null || bad "$1: inside the guard's member"
    entries "$2" "$3" | jq -e -s --arg h "$HOOK_REL" 'any(.[]; has("matcher") and any(.hooks[]?; .command | contains($h)))' >/dev/null ||
      bad "$1: no group with a matcher, as a tool event needs"
  fi
  grep -qxF "$MINE" < <(commands "$2" "$3") || bad "$1: the person's own hook is gone or changed"
}
others_stay() {   # others_stay LABEL FILE TOOL: the guard and the other kit hooks are there once each
  local h
  for h in $OTHER_KIT_HOOKS; do
    [ "$(jq --arg h "hooks/$h/run.sh" '[.. | strings | select(contains($h))] | length' "$2")" = 1 ] || bad "$1: $h is not there once"
  done
  [ "$3" = claude ] || [ "$(jq --arg h "$GUARD_REL" '[.. | strings | select(contains($h))] | length' "$2")" = 1 ] || bad "$1: the guard is not there once"
}
# payload TOOL ok|failed: what that tool sends after a launch
payload() {
  jq -nc --arg t "$1" --arg o "$2" --arg s "$SESSION" --arg d "$proj" --arg m "/build $ITEM" '
    {title: "a", message: $m} as $a
    | if $t == "antigravity" then {conversationId: $s, rootConversationId: $s, cwd: $d, hookEventName: "PostToolUse",
        toolCall: {name: "call_mcp_tool", args: {ServerName: "t3-code", ToolName: "t3_thread_launch", Arguments: $a}},
        error: (if $o == "ok" then "" else "launch refused" end)}
      elif $t == "grok" then {tool_name: "t3-code__t3_thread_launch", tool_input: $a} as $call
        | {sessionId: $s, session_id: $s, cwd: $d, toolName: "t3-code__t3_thread_launch", toolInput: $call,
           tool_name: "t3-code__t3_thread_launch", tool_input: $call,
           hook_event_name: (if $o == "ok" then "PostToolUse" else "PostToolUseFailure" end)}
          + (if $o == "ok" then {} else {error: "launch refused"} end)
      elif $t == "codex" then {session_id: $s, cwd: $d, hook_event_name: "PostToolUse", tool_name: "mcp__t3_code__t3_thread_launch",
        tool_input: $a, tool_response: {content: [], isError: ($o != "ok")}}
      else {session_id: $s, cwd: $d, tool_name: "mcp__t3-code__t3_thread_launch", tool_input: $a}
        + (if $o == "ok" then {hook_event_name: "PostToolUse", tool_response: []}
           else {hook_event_name: "PostToolUseFailure", error: "launch refused"} end)
      end'
}
writes_note() {   # writes_note LABEL FILE TOOL: the installed command, given that tool's payload
  local cmd out left note="$HOME/.config/lanify-connect/notes/$SESSION.json"
  cmd="$(commands "$2" "$3" | grep "$HOOK_REL")"
  [ -n "$cmd" ] || { bad "$1: no installed command to run"; return; }
  rm -rf "$HOME/.config/lanify-connect"; mkdir -p "$HOME/.config/lanify-connect"
  echo '{"/a": {"written": "0"}}' >"$HOME/.config/lanify-connect/setup.json"
  out="$(cd "$tmp" && payload "$3" failed | sh -c "$cmd" 2>&1)" && [ -z "$out" ] || bad "$1: a failed launch: exit or output: $out"
  [ ! -e "$note" ] || bad "$1: a failed launch wrote a note"
  out="$(cd "$tmp" && payload "$3" ok | jq -c 'del(.session_id, .sessionId, .conversationId, .rootConversationId)' | sh -c "$cmd" 2>&1)" &&
    [ -z "$out" ] || bad "$1: a launch with no session id: exit or output: $out"
  left="$(find "$HOME/.config/lanify-connect" -path '*/notes/*' -type f)"
  [ -z "$left" ] || { bad "$1: a launch with no session id wrote ${left##*/}"; rm -f "$HOME/.config/lanify-connect/notes/"*; }
  local id
  for id in "" "$BLANK"; do
    out="$(cd "$tmp" && payload "$3" ok |
      jq -c --arg v "$id" 'with_entries(if .key | IN("session_id", "sessionId", "conversationId", "rootConversationId") then .value = $v else . end)' |
      CLAUDE_CODE_SESSION_ID="$ENV_SESSION" CODEX_THREAD_ID="$ENV_SESSION" ANTIGRAVITY_CONVERSATION_ID="$ENV_SESSION" \
        GROK_SESSION_ID="$ENV_SESSION" sh -c "$cmd" 2>&1)" && [ -z "$out" ] || bad "$1: a launch with the session id '$id': exit or output: $out"
    left="$(find "$HOME/.config/lanify-connect" -path '*/notes/*' -type f)"
    [ -z "$left" ] || { bad "$1: a launch with the session id '$id' wrote ${left##*/}"; rm -f "$HOME/.config/lanify-connect/notes/"*; }
  done
  out="$(cd "$tmp" && payload "$3" ok | sh -c "$cmd" 2>&1)" && [ -z "$out" ] || bad "$1: exit or output: $out"
  [ "$(jq -cS . "$note" 2>/dev/null)" = "$(jq -ncS --arg t "$ITEM" '{leave: $t}')" ] || bad "$1: no leave note from the installed command"
}

one_tool() {   # one_tool TOOL: in a HOME of its own
  local tool="$1" profile file t3="" f out before own
  export HOME="$tmp/$tool/user"; mkdir -p "$HOME"
  own="$(jq -nc --arg c "$MINE" '{hooks: {PostToolUse: [{matcher: "mine", hooks: [{type: "command", command: $c}]}]}}')"
  case "$tool" in
    claude) profile="$HOME/.claude"; file="$profile/settings.json" ;;
    codex) profile="$HOME/.codex"; file="$profile/hooks.json" ;;
    grok) profile="$HOME/.grok"; file="$profile/hooks/agent-kit.json" ;;
    antigravity) profile="$HOME/.gemini"; file="$profile/config/hooks.json"
      t3="$HOME/.t3/userdata/providers/antigravity/$T3_HASH/config/hooks.json"
      own="$(jq -nc --arg c "$MINE" '{mine: {PostToolUse: [{matcher: "mine", hooks: [{type: "command", command: $c}]}]}}')" ;;
  esac
  for f in "$file" ${t3:+"$t3"}; do mkdir -p "$(dirname "$f")"; printf '%s\n' "$own" >"$f"; done
  out="$(install_for "$tool" "$profile")" || { bad "$tool: install failed: $out"; return; }
  if [ "$tool" = codex ]; then
    case "$(grep -F '/hooks' <<<"$out")" in *thread-leave*) ;; *) bad "codex: the trust message does not name thread-leave" ;; esac
  fi
  for f in "$file" ${t3:+"$t3"}; do
    registered "$tool: $f" "$f" "$tool"
    others_stay "$tool: $f" "$f" "$tool"
    writes_note "$tool: $f" "$f" "$tool"
  done
  # update reads the manifest's hook list
  jq -e '[.hooks[].path] | any(endswith("/hooks/thread-leave"))' "$profile/.agent-kit/manifest.json" >/dev/null 2>&1 ||
    bad "$tool: the manifest does not list the hook"
  before="$(jq -S . "$file" ${t3:+"$t3"})"
  out="$(install_for "$tool" "$profile")" || bad "$tool: second install failed: $out"
  [ "$before" = "$(jq -S . "$file" ${t3:+"$t3"})" ] || bad "$tool: a second install changed the hooks"
  out="$(install_for "$tool" "$profile" --uninstall)" || bad "$tool: uninstall failed: $out"
  for f in "$file" ${t3:+"$t3"}; do
    [ "$(commands "$f" "$tool")" = "$MINE" ] || bad "$tool: after uninstall $f does not hold only the person's hook"
  done
}

for tool in $TOOLS; do
  ( fails=0; one_tool "$tool" >"$tmp/$tool.out" 2>&1; echo "$fails" >"$tmp/$tool.fails" ) &
done
wait
for tool in $TOOLS; do
  cat "$tmp/$tool.out"
  count="$(cat "$tmp/$tool.fails" 2>/dev/null)"; fails=$((fails + ${count:-1}))
done
exit "$((fails > 0))"
