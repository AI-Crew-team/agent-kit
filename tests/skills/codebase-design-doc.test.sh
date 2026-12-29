#!/usr/bin/env bash
# codebase-design is a doc, not a skill: kit/docs/codebase-design/ (README.md plus DEEPENING.md and DESIGN-IT-TWICE.md).
# planning and tdd point to it by path; every kit-docs path that names it exists; no pointer to the old skill is left.
# its own grep.
# reads: kit
source "$(dirname "$0")/../lib/lib.sh"
cd "$src" || exit 1
D="kit/docs/codebase-design"

[ ! -e "kit/skills/codebase-design" ] || { echo "  kit/skills/codebase-design still exists"; fails=$((fails+1)); }
for f in README.md DEEPENING.md DESIGN-IT-TWICE.md; do
  [ -f "$D/$f" ] || { echo "  $D/$f missing"; fails=$((fails+1)); }
done
[ "$(head -1 "$D/README.md" 2>/dev/null)" != "---" ] || { echo "  $D/README.md still has skill frontmatter"; fails=$((fails+1)); }
[ ! -e kit/evals/triggers/codebase-design.txt ] || { echo "  trigger eval case file still exists"; fails=$((fails+1)); }

for f in kit/skills/planning/SKILL.md kit/skills/tdd/SKILL.md; do
  grep -q 'kit-docs/codebase-design/README.md' "$f" || { echo "  $f does not point to kit-docs/codebase-design/README.md"; fails=$((fails+1)); }
done

# Every kit-docs path to the doc exists, and its own relative links resolve.
while IFS= read -r ref; do
  [ -e "kit/docs/${ref#kit-docs/}" ] || { echo "  dead pointer: $ref"; fails=$((fails+1)); }
done < <(grep -rhoE 'kit-docs/codebase-design/[A-Za-z-]+\.md' kit/ | sort -u)
while IFS= read -r ref; do
  [ -e "$D/$ref" ] || { echo "  dead link in $D: $ref"; fails=$((fails+1)); }
done < <(grep -hoE '\]\([A-Za-z-]+\.md\)' "$D"/*.md | sed 's/^](//; s/)$//' | sort -u)

# No pointer to the old skill.
old='skills/''codebase-design|Skill tool with "codebase-''design"|`/codebase-''design'
hits="$(grep -rnE "$old" kit/ || true)"
[ -z "$hits" ] || { echo "  pointers to the old skill:"; echo "$hits" | sed 's/^/    /'; fails=$((fails+1)); }

exit "$fails"
