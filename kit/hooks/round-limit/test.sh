#!/usr/bin/env bash
# Tests for run.sh: feed PreToolUse JSON for an Agent call, read the decision.
# Run directly or through kit/bin/doctor. Exit code = number of failures.
set -uo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
tmp="$(cd "$(mktemp -d)" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME"
export AGENT_KIT_ROUND_LIMIT_LOG="$tmp/state/round-limit.jsonl"
unset AGENT_KIT_ROUND_LIMIT
# Run by a git hook or a debugging agent, GIT_DIR and friends are set; the fixture's `git init` would then rewrite that repo's config.
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE
export AGENT_KIT_MODELS_OFF="$tmp/no-models-off"
readonly LOG_MODE=600
readonly ISSUE_MAIN=338 ISSUE_SMALL=5 ROUND_GATED=3 ROUND_MARKED=7
readonly MODEL_LATE=sonnet MODEL_STRONG=opus
fails=0

# run TOOL TYPE DESC [MODEL]: prints the permissionDecision, "" for none. No MODEL means no model in the call.
run() {
  local input out rc
  input="$(jq -nc --arg t "$1" --arg a "$2" --arg d "$3" --arg m "${4:-}" \
    '{hook_event_name: "PreToolUse", tool_name: $t, cwd: "/x", tool_input: ({subagent_type: $a, description: $d, prompt: "p"}
      + (if $m == "" then {} else {model: $m} end))}')"
  out="$(bash "$here/run.sh" <<<"$input")"; rc=$?
  [ "$rc" = 0 ] || { echo "  exit $rc for: $1 $2 '$3'"; fails=$((fails + 1)); }
  [ -z "$out" ] || jq -r '.hookSpecificOutput.permissionDecision' <<<"$out"
}
denies() { local got; got="$(run "$@")"; [ "$got" = deny ] || { echo "  want deny for $1 $2 '$3', got '$got'"; fails=$((fails + 1)); }; }
allows() { local got; got="$(run "$@")"; [ -z "$got" ] || { echo "  want silence for $1 $2 '$3', got '$got'"; fails=$((fails + 1)); }; }

# A third or later review round needs the owner's yes, marked in the description, and the Sonnet model.
denies Agent reviewer "#$ISSUE_MAIN r3 review"
denies Agent reviewer "#$ISSUE_MAIN r4 review"
denies Agent reviewer "#$ISSUE_MAIN r4 review" "$MODEL_LATE"
denies Agent reviewer "Reviewer round $ROUND_GATED for #$ISSUE_MAIN"
denies Agent reviewer "TRELLO-351 r12 review"
denies Agent agent-kit:reviewer "#$ISSUE_SMALL r5 review"
denies Task reviewer "#$ISSUE_SMALL r4 review"
denies Agent reviewer "#$ISSUE_SMALL R4 review"
denies Agent reviewer "#$ISSUE_MAIN r4 review owner-yes"
denies Agent reviewer "#$ISSUE_MAIN r4 review owner-yes" "$MODEL_STRONG"
denies Agent reviewer "Reviewer round $ROUND_MARKED for #$ISSUE_MAIN (owner-yes)" "$MODEL_STRONG"

# Allowed: rounds 1 and 2, a marked round on Sonnet, no round, other agents.
allows Agent reviewer "#$ISSUE_MAIN r1 review"
allows Agent reviewer "Reviewer round 2 for #$ISSUE_MAIN"
allows Agent reviewer "#$ISSUE_MAIN r2 review"
allows Agent reviewer "#$ISSUE_MAIN r4 review owner-yes" "$MODEL_LATE"
allows Agent reviewer "Reviewer round $ROUND_MARKED for #$ISSUE_MAIN (owner-yes)" "$MODEL_LATE"
allows Agent reviewer "Review #319 docs"
allows Agent reviewer "#$ISSUE_MAIN r40x review"
allows Agent builder "#$ISSUE_MAIN r4 build"
allows Agent test-author "#$ISSUE_MAIN r5 test"
allows Agent reviewer-helper "#$ISSUE_MAIN r4 review"
allows Bash "" "#$ISSUE_MAIN r4 review"
AGENT_KIT_ROUND_LIMIT=off allows Agent reviewer "#$ISSUE_MAIN r4 review"
out="$(printf 'not json' | bash "$here/run.sh")"; rc=$?
[ "$rc" = 0 ] && [ -z "$out" ] || { echo "  bad input: exit $rc, output '$out'"; fails=$((fails + 1)); }

# The deny names the round, the marker and the model, and is logged.
out="$(jq -nc --arg d "#$ISSUE_MAIN r3 review" '{hook_event_name: "PreToolUse", tool_name: "Agent", cwd: "/x",
  tool_input: {subagent_type: "reviewer", description: $d, prompt: "p"}}' | bash "$here/run.sh")"
reason="$(jq -r '.hookSpecificOutput.permissionDecisionReason' <<<"$out")"
case "$reason" in *"round $ROUND_GATED"*"owner-yes"*"model: $MODEL_LATE"*) ;; *) echo "  reason lacks round or marker: $reason"; fails=$((fails + 1)) ;; esac
[ "$(jq -r '.hookSpecificOutput.hookEventName' <<<"$out")" = PreToolUse ] || { echo "  hookEventName wrong: $out"; fails=$((fails + 1)); }
[ "$(tail -1 "$AGENT_KIT_ROUND_LIMIT_LOG" | jq -r .description)" = "#$ISSUE_MAIN r3 review" ] || { echo "  log line wrong"; fails=$((fails + 1)); }
[ "$(stat -c %a "$AGENT_KIT_ROUND_LIMIT_LOG" 2>/dev/null || stat -f %Lp "$AGENT_KIT_ROUND_LIMIT_LOG")" = "$LOG_MODE" ] \
  || { echo "  log is not mode 600"; fails=$((fails + 1)); }

# An estimate is not a confirmed size: only `Size:` (else `Tracker size:`) gates round 2 of a small item.
proj="$tmp/proj"; mkdir -p "$proj/private/features/$ISSUE_SMALL-thing"; git init -q "$proj"
sized_round2() {   # sized_round2 LINE...: the decision for round 2 of the item whose item.md holds the lines
  local input out
  printf '%s\n' "$@" >"$proj/private/features/$ISSUE_SMALL-thing/item.md"
  input="$(jq -nc --arg d "#$ISSUE_SMALL r2 review" --arg c "$proj" '{hook_event_name: "PreToolUse", tool_name: "Agent", cwd: $c,
    tool_input: {subagent_type: "reviewer", description: $d, prompt: "p"}}')"
  out="$(bash "$here/run.sh" <<<"$input")"
  [ -z "$out" ] || jq -r '.hookSpecificOutput.permissionDecision' <<<"$out"
}
[ "$(sized_round2 'Size: S (owner, 2026-01-02)')" = deny ] || { echo "  control: round 2 of an owner-sized S item is not gated"; fails=$((fails + 1)); }
[ -z "$(sized_round2 'Size estimate: S (one change, 2026-01-02)')" ] || { echo "  an estimated S gates round 2"; fails=$((fails + 1)); }
[ -z "$(sized_round2 'Size estimate: XS (one change, 2026-01-02)' 'Size: M (owner, 2026-01-02)')" ] || { echo "  an estimate overrides the owner's M"; fails=$((fails + 1)); }
[ "$(sized_round2 'Size estimate: L (several areas, 2026-01-02)' 'Tracker size: S (2026-01-02)')" = deny ] || { echo "  an estimate overrides the tracker size"; fails=$((fails + 1)); }

# The late-round model comes from kit-bin/models/model: here a copied kit whose models.json has no sonnet, so the standard tier's model counts.
alt="$tmp/kit"; mkdir -p "$alt/hooks/round-limit" "$alt/bin/models"; cp "$here/run.sh" "$alt/hooks/round-limit/run.sh"; cp "$here/../../bin/lib.sh" "$alt/bin/"; cp "$here"/../../bin/models/{model,tier} "$alt/bin/models/"
echo '{"claude": {"standard": {"model": "claude-sonnet-5-5"}}}' >"$alt/tiers.json"; echo '{"claude": {}}' >"$alt/models.json"
alt_run() {   # alt_run DESC [MODEL]: the decision of the copied hook, "" for none
  local input out
  input="$(jq -nc --arg d "$1" --arg m "${2:-}" '{hook_event_name: "PreToolUse", tool_name: "Agent", cwd: "/x",
    tool_input: ({subagent_type: "reviewer", description: $d, prompt: "p"} + (if $m == "" then {} else {model: $m} end))}')"
  out="$(printf '%s' "$input" | bash "$alt/hooks/round-limit/run.sh")"
  [ -z "$out" ] || jq -r '.hookSpecificOutput.permissionDecision' <<<"$out"
}
[ "$(alt_run "#$ISSUE_MAIN r4 review owner-yes" "$MODEL_LATE")" = deny ] || { echo "  tiers file ignored: sonnet allowed where the standard tier is claude-sonnet-5-5"; fails=$((fails + 1)); }
[ -z "$(alt_run "#$ISSUE_MAIN r4 review owner-yes" claude-sonnet-5-5)" ] || { echo "  the standard tier's model was refused"; fails=$((fails + 1)); }
out="$(jq -nc --arg d "#$ISSUE_MAIN r3 review" '{hook_event_name: "PreToolUse", tool_name: "Agent", cwd: "/x",
  tool_input: {subagent_type: "reviewer", description: $d, prompt: "p"}}' | bash "$alt/hooks/round-limit/run.sh")"
case "$(jq -r '.hookSpecificOutput.permissionDecisionReason' <<<"$out")" in *"model: claude-sonnet-5-5"*) ;; *) echo "  reason does not name the standard tier's model: $out"; fails=$((fails + 1)) ;; esac
rm "$alt/tiers.json"
[ -z "$(alt_run "#$ISSUE_MAIN r4 review")" ] || { echo "  no tiers.json must allow the call (fail open)"; fails=$((fails + 1)); }

# A marked branch (slices/loop-branch) in the call's folder is the loop, which has nobody to ask: a small item keeps two rounds.
lb="$here/../../bin/slices/loop-branch"
if [ -x "$lb" ]; then
  git -C "$proj" -c user.name=t -c user.email=t@example.com commit -q --allow-empty -m one
  git -C "$proj" switch -q -c loop-work
  [ "$(sized_round2 'Size: S (owner, 2026-01-02)')" = deny ] || { echo "  control: round 2 of a small item on an unmarked branch is not gated"; fails=$((fails + 1)); }
  (cd "$proj" && "$lb" add loop-work >/dev/null 2>&1) || { echo "  loop-branch add failed"; fails=$((fails + 1)); }
  [ -z "$(sized_round2 'Size: S (owner, 2026-01-02)')" ] || { echo "  a marked branch gates round 2 of a small item"; fails=$((fails + 1)); }
else
  echo "  marked branch: kit/bin/slices/loop-branch is missing"; fails=$((fails + 1))
fi

if [ "$fails" = 0 ]; then echo "round-limit: all tests pass"; else echo "round-limit: $fails failed"; fi
exit "$fails"
