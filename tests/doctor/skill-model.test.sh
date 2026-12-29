#!/usr/bin/env bash
# kit/bin/doctor and a skill's `model:`: the name must be in models.json for at least one tool.
source "$(dirname "$0")/../lib/lib.sh"
fixture
mkdir -p "$repo/kit/bin" "$repo/kit/skills/alpha" "$repo/kit/hooks/guard" "$repo/kit/rules" "$repo/kit/settings/claude" "$repo/kit/docs"
cp -R "$src"/kit/bin/. "$repo/kit/bin/"; cp "$src/kit/budgets.json" "$src/kit/tiers.json" "$repo/kit/"
kit="$repo/kit"
printf 'origin: own\nlicence: MIT\nshare: yes\n' >"$kit/hooks/guard/meta.yaml"; echo 'exit 0' >"$kit/hooks/guard/test.sh"
printf '# rules\n- one\n' >"$kit/rules/AGENTS.global.md"
printf '| Rule | Why |\n|---|---|\n| one | it broke |\n' >"$kit/rules/AGENTS.global.why.md"
echo '{"permissions": {"deny": ["NotebookEdit"]}}' >"$kit/settings/claude/base.json"
cat >"$kit/models.json" <<'J'
{"claude": {"haiku": {"model": "haiku"}, "sonnet": {"model": "sonnet"}, "opus": {"model": "opus"}, "fable": {"model": "fable"}},
 "codex": {"sol": {"model": "fixture-sol", "effort": "high"}}, "gemini": {}, "grok": {}}
J
skill_with() {   # skill_with MODEL-LINE: kit/skills/alpha with that line in its frontmatter
  printf -- '---\nname: alpha\ndescription: Does alpha things.\n%s\nmetadata:\n  origin: own\n  licence: MIT\n  share: yes\n---\nBody\n' "$1" >"$kit/skills/alpha/SKILL.md"
}
skill_with 'model: opus'
out="$("$kit/bin/doctor" 2>&1)"; check "skill with model: opus" 0 $?
skill_with 'model: sonet'
out="$("$kit/bin/doctor" 2>&1)"; check "skill with model: sonet" 1 $?
contains "names the skill" "alpha" "$out"; contains "names the model" "sonet" "$out"
skill_with 'model: sol'
out="$("$kit/bin/doctor" 2>&1)"; check "a name known to one tool only" 0 $?
exit "$fails"
