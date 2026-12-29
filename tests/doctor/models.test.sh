#!/usr/bin/env bash
# kit/bin/doctor and an agent's `model:`: a model must be a name in models.json for some tool,
# `tier:` stays required, and an installed render made before the unavailable list changed is stale.
source "$(dirname "$0")/../lib/lib.sh"
readonly SHIFT_LABEL_AND_TEXT=2
fixture
mkdir -p "$repo/kit/bin" "$repo/kit/skills/alpha" "$repo/kit/hooks/guard" "$repo/kit/rules" "$repo/kit/settings/claude"
cp -R "$src"/kit/bin/. "$repo/kit/bin/"; cp "$src/kit/budgets.json" "$repo/kit/"
kit="$repo/kit"; prof="$tmp/profile"; mkdir -p "$prof"
printf -- '---\nname: alpha\ndescription: Does alpha things.\nmetadata:\n  origin: own\n  licence: MIT\n  share: yes\n---\nBody\n' >"$kit/skills/alpha/SKILL.md"
printf 'origin: own\nlicence: MIT\nshare: yes\n' >"$kit/hooks/guard/meta.yaml"
echo 'exit 0' >"$kit/hooks/guard/test.sh"
printf '# rules\n- one\n' >"$kit/rules/AGENTS.global.md"
printf '| Rule | Why |\n|---|---|\n| one | it broke |\n' >"$kit/rules/AGENTS.global.why.md"
echo '{"permissions": {"deny": ["NotebookEdit"]}}' >"$kit/settings/claude/base.json"
cp "$src/kit/tiers.json" "$kit/"; mkdir -p "$kit/agents" "$kit/docs"
cat >"$kit/models.json" <<'J'
{"claude": {"haiku": {"model": "haiku"}, "sonnet": {"model": "sonnet"}, "opus": {"model": "opus"}, "fable": {"model": "fable"}},
 "codex": {"sol": {"model": "fixture-sol", "effort": "high"}}, "gemini": {}, "grok": {}}
J
echo "a doc the skills point at" >"$kit/docs/stages.md"
agent() {   # agent FRONTMATTER-LINES...: writes kit/agents/builder.md with name, description, the given lines and metadata
  { printf -- '---\nname: builder\ndescription: Builds.\n'; printf '%s\n' "$@"; printf 'metadata:\n  origin: own\n  licence: MIT\n  share: yes\n---\nBuild it.\n'; } >"$kit/agents/builder.md"
}
doc() { "$kit/bin/doctor" "$@" 2>&1; }
expect_fail() {   # expect_fail LABEL TEXT ARGS...
  local label="$1" text="$2"; shift "$SHIFT_LABEL_AND_TEXT"
  local out rc; out="$(doc "$@")"; rc=$?
  check "$label" 1 "$rc"; contains "$label (message)" "$text" "$out"
}

# A name and a tier together are allowed.
agent 'model: sonnet' 'tier: standard'
out="$(doc)"; check "model with tier" 0 $?; lacks "no model error" "names a model" "$out"

# An unknown name, a name with no tier: errors naming the agent.
agent 'model: sonet' 'tier: standard'
expect_fail "model not in models.json" "agent builder"
out="$(doc)"; lacks "an unknown name is not the no-tier error" "with no tier" "$out"
agent 'model: sonnet'
out="$(doc)"; check "model with no tier" 1 $?
contains "model with no tier names the agent" "agent builder" "$out"
contains "model with no tier says so" "names a model with no tier" "$out"
agent 'tier: standard'
out="$(doc)"; check "tier only" 0 $?

# A name that exists only for another tool is accepted (models.json lists sol under codex only).
agent 'model: sol' 'tier: strong'
out="$(doc)"; check "model known to one tool" 0 $?

# An installed agent rendered before a line was added to the unavailable list is stale; the same list at install is not.
agent 'model: sonnet' 'tier: standard'
export AGENT_KIT_MODELS_OFF="$tmp/no-such-list.txt"
"$kit/bin/install" --profile "$prof" >/dev/null 2>&1 || echo "  fixture install failed"
out="$(doc --profile "$prof")"; check "fresh install" 0 $?
printf 'sonnet\n' >"$tmp/off.txt"; export AGENT_KIT_MODELS_OFF="$tmp/off.txt"
expect_fail "list changed after install" "agents/builder.md: differs from a fresh render" --profile "$prof"
"$kit/bin/install" --profile "$prof" >/dev/null 2>&1
out="$(doc --profile "$prof")"; check "reinstall with the same list" 0 $?
export AGENT_KIT_MODELS_OFF="$tmp/no-such-list.txt"
expect_fail "list emptied after install" "agents/builder.md: differs from a fresh render" --profile "$prof"

exit $((fails > 0))
