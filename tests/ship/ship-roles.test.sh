#!/usr/bin/env bash
# kit/bin/models/ship-roles: which model takes which role of the shipping workflow, in T3 Code (a catalog file) and outside it
# (--local TOOL), and the checks of an executed model. All ids, catalogs and tools are made up.
source "$(dirname "$0")/../lib/lib.sh"
readonly EXIT_NOT=1
readonly EXIT_MISSING=3
readonly ROLES_LACKED=2
tool="$src/kit/bin/models/ship-roles"
tmp="$(cd "$(mktemp -d)" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME"
export AGENT_KIT_SHIP_ROLES="$tmp/no-override.json"
printf '{"ids":{"codex":{"sol":"gpt-6.3-sol","astra":"gpt-6-astra"},"gemini":{"neon":"gemini-3.1-neon"}},"checked_at":0}\n' >"$tmp/resolved.json"
export AGENT_KIT_RESOLVED="$tmp/resolved.json"
printf '#!/bin/sh\nexit 0\n' >"$tmp/stub"; chmod +x "$tmp/stub"
export AGENT_KIT_CLAUDE="$tmp/stub" AGENT_KIT_CODEX="$tmp/stub" AGENT_KIT_AGY="$tmp/stub"

[ -f "$tool" ] || { echo "  kit/bin/models/ship-roles does not exist"; fails=$((fails+1)); }
eq() { [ "$2" = "$3" ] || { echo "  $1: expected '$2', got '$3'"; fails=$((fails+1)); }; }
q() { jq -r "$1" <<<"$out" 2>/dev/null; }
run() { out="$(bash "$tool" "$@" 2>"$tmp/err")"; rc=$?; err="$(cat "$tmp/err")"; }
# catalog INHERITED PROVIDER...: PROVIDER is "id|driver|canRunChildTask|model,model".
catalog() {
  local inherited="$1" p id driver can models; shift
  for p in "$@"; do
    IFS='|' read -r id driver can models <<<"$p"
    jq -nc --arg i "$id" --arg d "$driver" --argjson c "$can" --arg m "$models" \
      '{providerInstanceId: $i, driverKind: $d, canRunChildTask: $c, models: [$m | split(",")[] | select(. != "") | {id: .}]}'
  done | jq -s --arg i "$inherited" '{inheritedProviderInstanceId: $i, providers: .}' >"$tmp/catalog.json"
}
resolve() { run resolve --catalog "$tmp/catalog.json"; }
# picked ROLE: "provider model preferred"
picked() { q ".$1 | \"\(.provider) \(.model) \(.preferred)\""; }
review_of() { q ".review[] | select(.family == \"$1\") | \"\(.provider) \(.model) \(.required)\""; }
lack() { q ".missing[] | select(.family == \"$1\") | .required" | sort -u | paste -sd ' ' -; }

full=('cl|claudeAgent|true|claude-opus-5,claude-sonnet-5' 'cx|codex|true|gpt-6.3-sol,gpt-6-astra' 'ag|antigravity|true|gemini-3.1-neon')
catalog cl "${full[@]}"; resolve
check "full catalog" 0 "$rc"
eq "tests" "cl claude-sonnet-5 true" "$(picked tests)"
eq "code" "cl claude-sonnet-5 true" "$(picked code)"
eq "ui takes neon" "ag gemini-3.1-neon true" "$(picked ui)"
eq "tests route" t3 "$(q .tests.route)"
eq "tests family" sonnet "$(q .tests.family)"
eq "review opus" "cl claude-opus-5 true" "$(review_of opus)"
eq "review sol" "cx gpt-6.3-sol false" "$(review_of sol)"
eq "nothing missing" 0 "$(q '.missing | length')"

# Strict family: a Codex with only Sol never fills Opus or Sonnet.
catalog cx 'cx|codex|true|gpt-6.3-sol'; resolve
check "codex alone" "$EXIT_MISSING" "$rc"
for role in tests code ui; do
  got="$(q ".$role.model // \"\"")"; case "$got" in *sol*) echo "  codex alone: $role got Sol ($got)"; fails=$((fails+1)) ;; esac
done
eq "codex alone: opus missing and required" true "$(lack opus)"
eq "codex alone: sonnet missing" true "$([ -n "$(lack sonnet)" ] && echo true)"
[ "$(printf '%s\n' "$err" | grep -c .)" -ge "$ROLES_LACKED" ] || { echo "  codex alone: want one stderr line per missing role: $err"; fails=$((fails+1)); }
q . >/dev/null; jq -e . <<<"$out" >/dev/null || { echo "  codex alone: no JSON with exit 3"; fails=$((fails+1)); }

# Claude models offered by another driver do not count, and sol/astra only come from codex.
catalog ag 'ag|antigravity|true|claude-opus-5,claude-sonnet-5,gpt-6.3-sol,gemini-neon' ; resolve
check "claude via antigravity" "$EXIT_MISSING" "$rc"
eq "antigravity claude opus does not count" "" "$(review_of opus)"
eq "antigravity gpt sol does not count" "" "$(review_of sol)"
eq "a neon with no version counts" "ag gemini-neon true" "$(picked ui)"
catalog cl 'cl|claudeAgent|true|claude-opus-5,claude-sonnet-5,gemini-3.1-neon'; resolve
eq "neon only from antigravity" "cl claude-sonnet-5 false" "$(picked ui)"

# Sol missing is allowed; Opus missing is not, even with Sol there.
catalog cl 'cl|claudeAgent|true|claude-opus-5,claude-sonnet-5'; resolve
check "sol missing" 0 "$rc"
eq "sol missing is not required" false "$(lack sol)"
eq "ui falls back to sonnet" "cl claude-sonnet-5 false" "$(picked ui)"
eq "ui fallback family" sonnet "$(q .ui.family)"
catalog cl 'cl|claudeAgent|true|claude-sonnet-5' 'cx|codex|true|gpt-6.3-sol'; resolve
check "opus missing with sol there" "$EXIT_MISSING" "$rc"
eq "opus missing is required" true "$(lack opus)"
grep -qi opus <<<"$err" || { echo "  opus missing: stderr does not name opus: $err"; fails=$((fails+1)); }

# Newest version by number, not by text.
catalog cl 'cl|claudeAgent|true|claude-opus-4-9,claude-opus-4-10,claude-sonnet-10,claude-sonnet-9' 'cx|codex|true|gpt-9.9-sol,gpt-10.1-sol'; resolve
eq "4-10 over 4-9" "cl claude-opus-4-10 true" "$(review_of opus)"
eq "10 over 9" "cl claude-sonnet-10 true" "$(picked tests)"
eq "10.1 over 9.9" "cx gpt-10.1-sol false" "$(review_of sol)"

# A preview is no neon.
catalog cl 'cl|claudeAgent|true|claude-opus-5,claude-sonnet-5' 'ag|antigravity|true|gemini-4.1-neon-preview,gemini-3.1-neon'; resolve
eq "a preview is not the family" "ag gemini-3.1-neon true" "$(picked ui)"

# The inherited instance first, then catalog order; an instance that cannot run child tasks is never used.
catalog b 'a|claudeAgent|true|claude-opus-5,claude-sonnet-5' 'b|claudeAgent|true|claude-opus-5,claude-sonnet-5'; resolve
eq "inherited instance first" "b claude-sonnet-5 true" "$(picked tests)"
catalog zz 'a|claudeAgent|true|claude-opus-5,claude-sonnet-5' 'b|claudeAgent|true|claude-opus-5,claude-sonnet-5'; resolve
eq "catalog order when nothing is inherited" "a claude-sonnet-5 true" "$(picked tests)"
catalog a 'a|claudeAgent|false|claude-opus-5,claude-sonnet-5' 'b|claudeAgent|true|claude-opus-4-5,claude-sonnet-4-5'; resolve
eq "a disabled instance is never used" "b claude-sonnet-4-5 true" "$(picked tests)"
catalog a 'a|claudeAgent|false|claude-opus-5,claude-sonnet-5'; resolve
check "only a disabled instance" "$EXIT_MISSING" "$rc"

# The models-off list counts a family as missing.
catalog cl "${full[@]}"
printf '# off here\nsol\n' >"$tmp/off"
AGENT_KIT_MODELS_OFF="$tmp/off" resolve
check "sol switched off" 0 "$rc"; eq "sol off: no sol review" "" "$(review_of sol)"; eq "sol off: missing" false "$(lack sol)"
printf 'opus\n' >"$tmp/off"
AGENT_KIT_MODELS_OFF="$tmp/off" resolve
check "opus switched off" "$EXIT_MISSING" "$rc"; eq "opus off: missing" true "$(lack opus)"

# The override file replaces single keys.
catalog cl "${full[@]}"
printf '{"tests":["opus"]}\n' >"$tmp/override.json"
AGENT_KIT_SHIP_ROLES="$tmp/override.json" resolve
check "override" 0 "$rc"; eq "override: tests" "cl claude-opus-5 true" "$(picked tests)"; eq "override: code unchanged" "cl claude-sonnet-5 true" "$(picked code)"
unset AGENT_KIT_SHIP_ROLES
mkdir -p "$HOME/.config/agent-kit"; printf '{"code":["opus"]}\n' >"$HOME/.config/agent-kit/ship-roles.json"
resolve; eq "default override path" "cl claude-opus-5 true" "$(picked code)"
rm "$HOME/.config/agent-kit/ship-roles.json"
export AGENT_KIT_SHIP_ROLES="$tmp/no-override.json"
jq -e '.lead == ["opus","astra"] and .tests == ["sonnet"] and .code == ["sonnet"] and .ui == ["neon","sonnet"] and .review.required == ["opus"] and .review.optional == ["sol"]' \
  "$src/kit/ship-roles.json" >/dev/null 2>&1 || { echo "  kit/ship-roles.json: not the agreed defaults"; fails=$((fails+1)); }

# check: the executed model id is of the family.
for pair in 'opus claude-opus-5' 'sonnet claude-sonnet-4-5' 'sol gpt-6.3-sol' 'astra gpt-6-astra' 'neon gemini-3.1-neon'; do
  run check --family "${pair%% *}" --model "${pair##* }"; check "check $pair" 0 "$rc"
done
for pair in 'opus claude-sonnet-5' 'sonnet claude-opus-5' 'sol gpt-6-astra' 'opus gpt-6.3-sol' 'opus opus' 'sonnet sonnet' 'neon gemini-4.1-neon-preview'; do
  run check --family "${pair%% *}" --model "${pair##* }"; check "check refuses $pair" "$EXIT_NOT" "$rc"
  [ -n "$out$err" ] || { echo "  check $pair: no line"; fails=$((fails+1)); }
done
run lead --model claude-opus-5; check "lead opus" 0 "$rc"
run lead --model gpt-6-astra; check "lead astra" 0 "$rc"
run lead --model claude-sonnet-5; check "lead sonnet" "$EXIT_NOT" "$rc"
run lead --model gpt-6.3-sol; check "lead sol" "$EXIT_NOT" "$rc"

# A model that is switched off never counts, also when an alias ran it.
for off in sonnet claude-sonnet-5; do
  printf '%s\n' "$off" >"$tmp/off"
  for id in claude-sonnet-5 'claude-sonnet-5[1m]'; do
    AGENT_KIT_MODELS_OFF="$tmp/off" run check --family sonnet --model "$id"; check "off $off: check $id" "$EXIT_NOT" "$rc"
  done
  AGENT_KIT_MODELS_OFF="$tmp/off" run check --family opus --model claude-opus-5; check "off $off: opus still counts" 0 "$rc"
done
printf 'opus\n' >"$tmp/off"
AGENT_KIT_MODELS_OFF="$tmp/off" run lead --model claude-opus-5; check "off opus: may not lead" "$EXIT_NOT" "$rc"
contains "off opus: says why" "models-off" "$out"
AGENT_KIT_MODELS_OFF="$tmp/off" run lead --model gpt-6-astra; check "off opus: astra leads" 0 "$rc"

# --local TOOL, outside T3.
run resolve --local claude
check "local claude" 0 "$rc"
eq "local claude: tests" "agent sonnet" "$(q '"\(.tests.route) \(.tests.model)"')"
eq "local claude: opus review" "agent opus" "$(q '.review[] | select(.family == "opus") | "\(.route) \(.model)"')"
eq "local claude: sol through codex" "codex-cli gpt-6.3-sol" "$(q '.review[] | select(.family == "sol") | "\(.route) \(.model)"')"
for t in codex grok antigravity; do
  run resolve --local "$t"
  check "local $t" 0 "$rc"
  eq "local $t: sonnet route" claude-cli "$(q .tests.route)"
  eq "local $t: opus route" claude-cli "$(q '.review[] | select(.family == "opus") | .route')"
  eq "local $t: ui through agy" agy-cli "$(q .ui.route)"
done
AGENT_KIT_CLAUDE="$tmp/nothing" run resolve --local codex
check "local codex with no claude" "$EXIT_MISSING" "$rc"
case "$(q '.tests.model // ""')$(q '.code.model // ""')$(q '.review[] | select(.family == "opus") | .model')" in *sol*) echo "  local codex: Sol stands in for Claude"; fails=$((fails+1)) ;; esac
eq "local codex with no claude: opus missing" true "$(lack opus)"
AGENT_KIT_CODEX="$tmp/nothing" run resolve --local claude
check "local claude with no codex" 0 "$rc"; eq "no codex: sol missing" false "$(lack sol)"
printf '{"ids":{},"checked_at":0}\n' >"$tmp/empty.json"
AGENT_KIT_RESOLVED="$tmp/empty.json" run resolve --local claude
check "no known sol id" 0 "$rc"; eq "no known sol id: no tier fallback" "" "$(q '.review[] | select(.family == "sol") | .model')"
eq "no known sol id: missing" false "$(lack sol)"
AGENT_KIT_AGY="$tmp/nothing" run resolve --local claude
eq "no agy: ui falls back" "sonnet false" "$(q '"\(.ui.family) \(.ui.preferred)"')"

exit "$fails"
