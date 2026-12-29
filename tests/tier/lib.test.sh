#!/usr/bin/env bash
# tier_model and tier_effort in kit/bin/lib.sh read tiers.json v2 (tool, tier, {model, effort}) and the v1 shape
# (tool, tier, model string) that older release copies still hold.
source "$(dirname "$0")/../lib/lib.sh"
# shellcheck source=/dev/null
source "$src/kit/bin/lib.sh"
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
v2="$tmp/v2.json"; v1="$tmp/v1.json"
cat >"$v2" <<'J'
{"claude": {"light": {"model": "haiku"}, "inherit": {"model": "inherit"}},
 "codex": {"strong": {"model": "fixture-sol", "effort": "high"}, "inherit": {}}}
J
echo '{"claude": {"light": "haiku", "strong": "opus"}}' >"$v1"
same() {   # same LABEL WANT GOT
  [ "$2" = "$3" ] || { echo "  $1: want '$2', got '$3'"; fails=$((fails+1)); }
}

same "v2 model" "fixture-sol" "$(tier_model "$v2" codex strong)"
same "v2 effort" "high" "$(tier_effort "$v2" codex strong)"
same "v2 no effort" "" "$(tier_effort "$v2" claude light)"
same "v2 inherit claude" "inherit" "$(tier_model "$v2" claude inherit)"
same "v2 inherit codex is unset" "" "$(tier_model "$v2" codex inherit)"
same "v2 unknown tier" "" "$(tier_model "$v2" codex huge)"
same "v2 unknown tool" "" "$(tier_model "$v2" cursor light)"
same "v1 string cell is the model" "opus" "$(tier_model "$v1" claude strong)"
same "v1 string cell has no effort" "" "$(tier_effort "$v1" claude strong)"
same "v1 inherit with no row passes through" "inherit" "$(tier_model "$v1" claude inherit)"

exit $((fails > 0))
