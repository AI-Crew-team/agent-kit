#!/usr/bin/env bash
# kit/bin/doctor lints the brain skills a profile linked: a lint FAIL in a brain skill fails doctor
# and names it, as for a kit skill; a clean one passes.
source "$(dirname "$0")/../lib/lib.sh"
fixture
kit="$repo/kit"; prof="$tmp/profile"; brain="$tmp/brain"
mkdir -p "$kit/bin" "$kit/skills/alpha" "$kit/hooks/guard" "$kit/rules" "$kit/settings/claude" "$kit/docs" "$kit/agents" "$prof" "$brain/skills/notes"
cp -R "$src"/kit/bin/. "$kit/bin/"; cp "$src/kit/budgets.json" "$src/kit/tiers.json" "$src/kit/models.json" "$kit/"
printf -- '---\nname: alpha\ndescription: Does alpha things.\nmetadata:\n  origin: own\n  licence: MIT\n  share: yes\n---\nBody\n' >"$kit/skills/alpha/SKILL.md"
printf 'origin: own\nlicence: MIT\nshare: yes\n' >"$kit/hooks/guard/meta.yaml"; echo 'exit 0' >"$kit/hooks/guard/test.sh"
printf '# rules\n- one\n' >"$kit/rules/AGENTS.global.md"
printf '| Rule | Why |\n|---|---|\n| one | it broke |\n' >"$kit/rules/AGENTS.global.why.md"
echo '{"permissions": {"deny": ["NotebookEdit"]}}' >"$kit/settings/claude/base.json"
echo '# index' >"$brain/index.md"
bskill() { printf -- '---\nname: notes\n%s\n---\nBody.\n' "$1" >"$brain/skills/notes/SKILL.md"; }
install_doc() { "$kit/bin/install" --profile "$prof" --brain "$brain" >/dev/null 2>&1; "$kit/bin/doctor" --profile "$prof" 2>&1; }

bskill 'description: Takes notes.'
out="$(install_doc)"; check "clean brain skill" 0 $?
contains "the brain skill was linted" "skill lint: 2 skills" "$out"
bskill 'metadata: none'
out="$(install_doc)"; check "brain skill with no description" 1 $?
contains "names the brain skill" "skill notes: lint: frontmatter has no description" "$out"

# A file the linter cannot read, and a linter that dies, both fail doctor: neither counts as a clean skill.
bskill 'description: Takes notes.'
ln -s nowhere.md "$brain/skills/notes/gone.md"
out="$(install_doc)"; check "brain skill with a dangling file" 1 $?
contains "names the unreadable file" "skill notes: lint: cannot read gone.md" "$out"
rm "$brain/skills/notes/gone.md"
echo 'throw new Error("boom");' >"$kit/bin/checks/check-skill.mjs"
out="$(install_doc)"; check "linter crash" 1 $?
contains "names the skill whose lint crashed" "skill notes: lint: the linter crashed (exit 1)" "$out"
exit "$fails"
