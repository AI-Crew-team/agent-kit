#!/usr/bin/env bash
# kit/bin/install rendering an agent's `model:` next to its `tier:`: the model name first,
# the tier as the fallback, `model: inherit` when neither is available. Fixture kit with its own tiers.json and models.json:
# the standard tier maps to a model other than sonnet, so step 1 (the name) and step 2 (the tier) are told apart.
source "$(dirname "$0")/../lib/lib.sh"
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
kit="$tmp/kit"; prof="$tmp/profile"
mkdir -p "$kit/bin" "$kit/rules" "$kit/skills" "$kit/agents" "$kit/settings/claude" "$kit/hooks" "$prof"
cp -R "$src"/kit/bin/. "$kit/bin/"
echo '# global rules' >"$kit/rules/AGENTS.global.md"
echo '{}' >"$kit/settings/claude/base.json"
jq '.claude.standard = {"model": "mid-model"}' "$src/kit/tiers.json" >"$kit/tiers.json"
cat >"$kit/models.json" <<'J'
{"claude": {"haiku": {"model": "haiku"}, "sonnet": {"model": "sonnet"}, "opus": {"model": "opus"}, "fable": {"model": "fable"}},
 "codex": {"sol": {"model": "fixture-sol", "effort": "high"}}, "gemini": {}, "grok": {}}
J
printf -- '---\nname: builder\ndescription: Builds.\nmodel: sonnet\ntier: standard\n---\nBuild it.\n' >"$kit/agents/builder.md"
printf -- '---\nname: finder\ndescription: Finds.\ntier: light\n---\nFind it.\n' >"$kit/agents/finder.md"
inst() { "$kit/bin/install" --profile "$prof" 2>&1; }
count() { grep -c "$1" "$2" 2>/dev/null; }   # count PATTERN FILE: matching lines (0 when none)
off() { printf '%s' "$1" >"$tmp/off.txt"; export AGENT_KIT_MODELS_OFF="$tmp/off.txt"; }
model_line() { sed -n 's/^model: //p' "$prof/agents/$1.md"; }

# model sonnet and tier standard render model: sonnet, as the only model line, with no tier line.
off ''
inst >/dev/null; check "install" 0 $?
same() { [ "$2" = "$3" ] || { echo "  $1: want '$2', got '$3'"; fails=$((fails+1)); }; }
same "builder renders its model name" "sonnet" "$(model_line builder)"
same "builder has one model line" 1 "$(count '^model:' "$prof/agents/builder.md")"
same "builder has no tier line" 0 "$(count '^tier:' "$prof/agents/builder.md")"
same "tier-only agent unchanged" "haiku" "$(model_line finder)"
jq -e '.rendered[] | select(.dest | endswith("builder.md")) | .tier == "standard" and .model == "sonnet"' "$prof/.agent-kit/manifest.json" >/dev/null \
  || { echo "  manifest row lacks tier standard and model sonnet"; fails=$((fails+1)); }

# sonnet off -> the standard tier's model; that one off too -> inherit.
off 'sonnet
'
inst >/dev/null; check "install with sonnet off" 0 $?
same "sonnet off renders the standard tier's model" "mid-model" "$(model_line builder)"
same "sonnet off leaves the tier-only agent alone" "haiku" "$(model_line finder)"
jq -e '.rendered[] | select(.dest | endswith("builder.md")) | .model == "mid-model"' "$prof/.agent-kit/manifest.json" >/dev/null \
  || { echo "  manifest row lacks the resolved model mid-model"; fails=$((fails+1)); }
off 'sonnet
mid-model
'
inst >/dev/null; check "install with both off" 0 $?
same "both off renders inherit" "inherit" "$(model_line builder)"
same "both off keeps one model line" 1 "$(count '^model:' "$prof/agents/builder.md")"
# Back to nothing off: the render returns to the model name.
off ''
inst >/dev/null; check "install with nothing off" 0 $?
same "nothing off renders sonnet again" "sonnet" "$(model_line builder)"

# A resolved model name in the list turns the agent's model off the same way as its kit name.
off 'mid-model
'
inst >/dev/null; check "install with the tier's model off" 0 $?
same "the tier's model off does not touch a name that is available" "sonnet" "$(model_line builder)"

# Bad case: a comment, blank and space-only lines and a trailing space turn off only what they name.
off '# sonnet is not off here

   
opus  
'
inst >/dev/null; check "install with a messy list" 0 $?
same "a comment line does not turn sonnet off" "sonnet" "$(model_line builder)"
same "a messy list does not turn off the light tier" "haiku" "$(model_line finder)"
printf -- '---\nname: critic\ndescription: Critics.\nmodel: opus\ntier: strong\n---\nCritic.\n' >"$kit/agents/critic.md"
inst >/dev/null; check "install with opus off" 0 $?
same "'opus  ' with trailing spaces turns opus off, and the strong tier is opus too, so inherit" "inherit" "$(model_line critic)"

exit $((fails > 0))
