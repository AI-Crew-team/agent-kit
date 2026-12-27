#!/usr/bin/env bash
# round-limit: refuse a third or later reviewer round until the owner says yes to that round, and unless it runs on the model
# docs/stages.md names for it. Registered on PreToolUse for Agent (and Task, its old name), in Claude Code only. The model comes
# from kit-bin/models/model (the standard tier's Sonnet), so the unavailable list counts: when the resolver prints nothing, the
# allowed call names no model. It also refuses a second reviewer agent in any round (a description with `second`): the second
# reviewer is Sol through kit-bin/models/sol-review, and when Sol is unavailable only the one reviewer agent runs.
# docs/stages.md allows two review rounds; the owner's yes covers one more round, and each round after needs its own yes.
# Without that, a single yes once ran five more rounds.
#
# An XS or S item gets one round: its round 2 needs the owner's yes too, on any model. The size is the `Size:`
# line of the item's item.md (else its `Tracker size:` line, /build's copy of tracker.size), found from the call's cwd and the id in the description. No size found (a slice of a larger item has its
# own id) means the limit of two, and so does the autoloop (AGENT_KIT_LOOP=1), which has nobody to ask.
#
# It reads the round from the description, as stage-log does ("#338 r3 review", "Reviewer round 3
# for #338"). For a reviewer (subagent_type reviewer or PLUGIN:reviewer) at round 3 or more, it
# denies the call unless the description has the marker `owner-yes` and the call has
# that model (the model counts from round 3 only). The reason says what to ask and how to start the round.
# It stops a forgotten limit, not an agent set on getting past it: anyone can type the marker.
# Each deny is appended to $AGENT_KIT_ROUND_LIMIT_LOG (default ~/.local/state/agent-kit/round-limit.jsonl).
# Fails open: any error, an unrunnable resolver included, means no output, exit 0. Off: AGENT_KIT_ROUND_LIMIT=off.

readonly SWITCH_OFF=off
readonly SWITCH_ON=on
readonly EXTRA_PATH=/opt/homebrew/bin:/usr/local/bin
readonly LOG_DEFAULT_REL=.local/state/agent-kit/round-limit.jsonl
readonly OWNER_YES_MARKER=owner-yes
readonly FIRST_GATED_ROUND=3
readonly FIRST_GATED_ROUND_SMALL=2
readonly SMALL_SIZES='^(XS|S)$' ITEM_FILE=item.md LOOP_SET=1
readonly ID_HASH='#([A-Za-z0-9][A-Za-z0-9._-]*)' ID_KEY='([A-Z][A-Z0-9]*-[0-9]+)'
readonly LATE_ROUND_TOOL=claude LATE_ROUND_NAME=sonnet LATE_ROUND_TIER=standard
readonly BIN_REL=../../bin SECOND_MARKER='(^|[^A-Za-z0-9])second([^A-Za-z0-9]|$)'
readonly LOG_UMASK=077
readonly LOG_DESCRIPTION_CHARS=200

# small_item DESC CWD: true when the item the description names is XS or S and this is not the loop.
small_item() {
  [ "${AGENT_KIT_LOOP:-}" != "$LOOP_SET" ] || return 1
  local id
  if [[ "$1" =~ $ID_HASH ]]; then id="${BASH_REMATCH[1]}"
  elif [[ "$1" =~ $ID_KEY ]]; then id="${BASH_REMATCH[1]}"
  else return 1; fi
  id="${id%"${id##*[A-Za-z0-9]}"}"   # "#6." names item 6
  local size
  size="$(
    cd "$2" && source "$bin/lib.sh" && dir="$(handoff_dir round-limit "$id")" || exit 1
    owner="$(sed -n 's/^Size:[[:space:]]*\([A-Za-z]*\).*/\1/p' "$dir/$ITEM_FILE" | tail -n 1)"
    if [ -n "$owner" ]; then echo "$owner"; else sed -n 's/^Tracker size:[[:space:]]*\([A-Za-z]*\).*/\1/p' "$dir/$ITEM_FILE" | tail -n 1; fi
  )" || return 1
  [[ "$size" =~ $SMALL_SIZES ]]
}

main() {
  [ "${AGENT_KIT_ROUND_LIMIT:-$SWITCH_ON}" = "$SWITCH_OFF" ] && return 0
  export PATH="$PATH:$EXTRA_PATH"
  command -v jq >/dev/null 2>&1 || return 0
  local input; input="$(cat)"
  [ -n "$input" ] || return 0
  local bin; bin="$(cd "$(dirname "${BASH_SOURCE[0]}")/$BIN_REL" && pwd)" || return 0
  local desc; desc="$(jq -r '.tool_input.description // ""' <<<"$input")" || return 0
  local late_model
  late_model="$("$bin/models/model" "$LATE_ROUND_NAME" --tier "$LATE_ROUND_TIER" --tool "$LATE_ROUND_TOOL")" || return 0
  local second=false
  [[ "$desc" =~ $SECOND_MARKER ]] && second=true
  local first="$FIRST_GATED_ROUND" kind
  kind="$(jq -r '.tool_input.subagent_type // ""' <<<"$input")" || return 0
  if [[ "$kind" =~ (^|:)reviewer$ ]] && small_item "$desc" "$(jq -r '.cwd // "."' <<<"$input")"; then first="$FIRST_GATED_ROUND_SMALL"; fi
  local round
  round="$(jq -r --arg marker "$OWNER_YES_MARKER" --arg model "$late_model" --argjson first "$first" --argjson late "$FIRST_GATED_ROUND" --argjson second "$second" '
    select(.tool_name == "Agent" or .tool_name == "Task")
    | select((.tool_input.subagent_type // "") | test("^([^:]+:)?reviewer$"))
    | (.tool_input.description // "") as $d
    | (.tool_input.model // "") as $m
    | ($d | capture("(?i)(?<![A-Za-z0-9])(?:round +|r)(?<n>[0-9]+)(?![0-9A-Za-z])") | .n | tonumber)
    | select($second or (. >= $first and (($d | test($marker) | not) or (. >= $late and $m != $model))))' <<<"$input" 2>/dev/null)" || return 0
  [ -n "$round" ] || return 0

  local named="the model $late_model" call="model: $late_model in the call"
  [ -n "$late_model" ] || { named="no model argument"; call="no model in the call"; }
  local reason="round-limit: this is review round $round, past the limit of two (docs/stages.md). It needs the owner's yes and runs on $named. If they have not said yes to this round: do not start it, tell them what the last round found, why the next fix should be the last, and ask whether to run round $round. After their yes, start it with owner-yes in the description and $call. A yes covers one round."
  [ "$round" -lt "$FIRST_GATED_ROUND" ] && reason="round-limit: this is review round $round of an XS or S item, which gets one round (docs/stages.md). If the owner has not said yes to this round: do not start it, tell them what round 1 found and what was fixed, and ask whether to run round $round or accept the change as it is. After their yes, start it with owner-yes in the description. A yes covers one round."
  [ "$second" = true ] && reason="round-limit: review round $round has one reviewer agent. The second reviewer is Sol through kit-bin/models/sol-review; when Sol is unavailable, no second reviewer agent runs (docs/stages.md, \"The review pair\"). Do not start this agent. Write the line \"Second reviewer skipped: <the sol-review reason>\" to review-$round-second.md and go on with the first reviewer's report."

  local log="${AGENT_KIT_ROUND_LIMIT_LOG:-$HOME/$LOG_DEFAULT_REL}"
  if mkdir -p "$(dirname "$log")" 2>/dev/null; then
    (umask "$LOG_UMASK"; jq -nc --arg ts "$(date -u +%Y-%m-%dT%H:%M:%SZ)" --arg cwd "$(jq -r '.cwd // ""' <<<"$input")" \
      --arg d "${desc:0:LOG_DESCRIPTION_CHARS}" --argjson r "$round" '{ts: $ts, cwd: $cwd, description: $d, round: $r}' >>"$log") 2>/dev/null || true
  fi
  jq -nc --arg r "$reason" '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: $r}}'
}

main 2>/dev/null || true
exit 0
