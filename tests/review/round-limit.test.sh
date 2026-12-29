#!/usr/bin/env bash
# kit/hooks/round-limit/run.sh after the review pair: gated from round 3; a gated reviewer call needs
# `owner-yes` and the model `kit-bin/models/model sonnet --tier standard` prints. When the resolver prints nothing, the allowed call has no
# model. Rounds 1 and 2 need neither. A second reviewer agent (a description with `second`) is refused in every round: the second
# reviewer is Sol, and when Sol is unavailable only one reviewer runs. Models come from kit-bin/models/model, so the
# unavailable list (AGENT_KIT_MODELS_OFF) changes the answer.
# An XS or S item (the `Size:` line of its item.md, found from the call's cwd) is gated from round 2: `owner-yes`, any model. The loop,
# which has nobody to ask, keeps the limit of two.
source "$(dirname "$0")/../lib/lib.sh"
readonly HOOK="$src/kit/hooks/round-limit/run.sh"
readonly MODEL_LATE=sonnet MODEL_STRONG=opus
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME"
export AGENT_KIT_ROUND_LIMIT_LOG="$tmp/state/round-limit.jsonl"
unset AGENT_KIT_ROUND_LIMIT AGENT_KIT_LOOP AGENT_KIT_PROJECT
call_cwd=/x

# run DESC [MODEL]: prints the permissionDecision of a reviewer call, "" for none. No MODEL means no model in the call.
run() {
  local input
  input="$(jq -nc --arg d "$1" --arg m "${2:-}" --arg cwd "$call_cwd" \
    '{hook_event_name: "PreToolUse", tool_name: "Agent", cwd: $cwd, tool_input: ({subagent_type: "reviewer", description: $d, prompt: "p"}
      + (if $m == "" then {} else {model: $m} end))}')"
  local out; out="$(printf '%s' "$input" | bash "$HOOK")"
  [ -z "$out" ] || jq -r '.hookSpecificOutput.permissionDecision' <<<"$out"
}
denies() { local got; got="$(run "${@:2}")"; [ "$got" = deny ] || { echo "  $1: want deny, got '$got'"; fails=$((fails+1)); }; }
allows() { local got; got="$(run "${@:2}")"; [ -z "$got" ] || { echo "  $1: want silence, got '$got'"; fails=$((fails+1)); }; }
off() { printf '%s' "$1" >"$tmp/off.txt"; export AGENT_KIT_MODELS_OFF="$tmp/off.txt"; }

off ''
allows "round 1 needs nothing" "#9 r1 review"
allows "round 2 needs nothing" "#9 r2 review"
denies "round 1 second reviewer agent" "#9 r1 review second"
denies "round 2 second reviewer agent on the strong model" "#9 r2 review second" "$MODEL_STRONG"
denies "round 3 without owner-yes" "#9 r3 review" "$MODEL_LATE"
denies "round 3 owner-yes, no model" "#9 r3 review owner-yes"
denies "round 3 owner-yes, wrong model" "#9 r3 review owner-yes" "$MODEL_STRONG"
allows "round 3 owner-yes on the standard tier's Sonnet" "#9 r3 review owner-yes" "$MODEL_LATE"
denies "round 3 second reviewer agent, even with owner-yes on Sonnet" "#9 r3 review second owner-yes" "$MODEL_LATE"
allows "a word that only contains 'second' is no marker" "#9 r1 review secondary-index"
denies "round 4 without owner-yes" "Reviewer round 4 for #9" "$MODEL_LATE"
allows "round 4 owner-yes on Sonnet" "Reviewer round 4 for #9 (owner-yes)" "$MODEL_LATE"

# The resolver prints nothing: the allowed call has no model, and a call that names the unavailable one is refused.
off 'sonnet
'
allows "sonnet off: owner-yes call with no model" "#9 r3 review owner-yes"
denies "sonnet off: the unavailable model is refused" "#9 r3 review owner-yes" "$MODEL_LATE"
off 'opus
'
denies "opus off: a second reviewer agent with no model is still refused" "#9 r3 review second owner-yes"
allows "opus off leaves the standard model alone" "#9 r3 review owner-yes" "$MODEL_LATE"

# An XS or S item: round 1 is free, round 2 needs the owner's yes, round 3 the yes and the model.
off ''
call_cwd="$tmp/project"; features="$call_cwd/private/features"
git init -q "$call_cwd"; echo '{}' >"$call_cwd/agent-kit.json"
readonly ID_S=6 ID_XS=7 ID_M=8
for item in "$ID_S:S" "$ID_XS:XS" "$ID_M:M" "KAN-9:S"; do
  mkdir -p "$features/${item%%:*}-x"; echo "Size: ${item##*:} (owner, 2026-12-23)" >"$features/${item%%:*}-x/item.md"
done
mkdir -p "$features/10-x"; echo 'Title: no size' >"$features/10-x/item.md"
# `Tracker size: <X> (<date>)` is /build's copy of tracker.size. The owner's `Size:` line outranks it.
readonly ID_T11=11 ID_T12=12 ID_T13=13 ID_T14=14 ID_T15=15
tracker_item() {   # tracker_item DIR LINE...: an item folder whose item.md holds the lines
  local d="$features/$1-x"; shift; mkdir -p "$d"; printf '%s\n' "$@" >"$d/item.md"
}
tracker_item $ID_T11 'Title: t' 'Tracker size: S (2026-12-23)'
tracker_item $ID_T12 'Tracker size: S (2026-12-23)' 'Size: M (owner, 2026-12-23)'
tracker_item $ID_T13 'Tracker size: M (2026-12-23)' 'Size: S (owner, 2026-12-23)'
tracker_item $ID_T14 'Tracker size: M (2026-12-23)'
tracker_item $ID_T15 'Size: XL (owner, 2026-12-22)' 'Size: S (owner, 2026-12-23)' 'Tracker size: XL (2026-12-23)'
denies "Tracker size S: round 2 without owner-yes" "#${ID_T11} r2 review"
allows "Tracker size S: round 1 is free" "#${ID_T11} r1 review"
allows "Tracker size S, owner Size M beside it: round 2 is free" "#${ID_T12} r2 review"
denies "Tracker size M, owner Size S beside it: round 2 gated" "#${ID_T13} r2 review"
allows "Tracker size M alone: round 2 is free" "#${ID_T14} r2 review"
denies "last owner Size line wins over an earlier one and the tracker line" "#${ID_T15} r2 review"
allows "S: round 1 is free" "#6 r1 review"
denies "S: round 2 without owner-yes" "#6 r2 review"
denies "S: round 2 in the long form" "Reviewer round 2 for #6"
denies "S: round 2 after an id with a full stop" "#6. r2 review"
denies "S: round 2 after an id with a trailing dash" "#6- r2 review"
allows "S: round 2 owner-yes needs no model" "#6 r2 review owner-yes"
allows "S: round 2 owner-yes on the strong model" "#6 r2 review owner-yes" "$MODEL_STRONG"
denies "S: round 3 owner-yes without the model" "#6 r3 review owner-yes"
allows "S: round 3 owner-yes on Sonnet" "#6 r3 review owner-yes" "$MODEL_LATE"
allows "XS: round 1 is free" "#7 r1 review" "$MODEL_LATE"
denies "XS: round 2 without owner-yes" "#7 r2 review" "$MODEL_LATE"
allows "XS: round 2 owner-yes" "#7 r2 review owner-yes" "$MODEL_LATE"
denies "S with a tracker key: round 2 without owner-yes" "KAN-9 r2 review"
allows "M: round 2 is free" "#8 r2 review"
allows "no Size line: round 2 is free" "#10 r2 review"
allows "an id with no folder (a slice): round 2 is free" "#99 r2 review"
export AGENT_KIT_LOOP=1
allows "S in the loop: round 2 is free" "#6 r2 review"
denies "S in the loop: round 3 is still gated" "#6 r3 review"
unset AGENT_KIT_LOOP
exit "$fails"
