#!/usr/bin/env bash
# principles and unslop are docs, not skills: kit/docs/principles/ (an index README and one file per principle) and
# kit/docs/unslop.md. Readers point to them at fixed steps; every kit-docs path that names them exists; no pointer to the
# old skills is left. Old skill paths are spelled in two pieces so this file never matches its own grep.
# reads: kit
source "$(dirname "$0")/../lib/lib.sh"
readonly WANT_PRINCIPLE_FILES=6

# --- the real kit ------------------------------------------------------------------------------------------------------
cd "$src" || exit 1
P="kit/docs/principles"; U="kit/docs/unslop.md"
for d in kit/skills/principles kit/skills/unslop; do
  [ ! -e "$d" ] || { echo "  $d still exists"; fails=$((fails+1)); }
done
[ -f "$P/README.md" ] && [ -f "$U" ] || { echo "  principles README or unslop doc missing"; fails=$((fails+1)); }
for f in "$P/README.md" "$U"; do
  [ "$(head -1 "$f" 2>/dev/null)" != "---" ] || { echo "  $f still has skill frontmatter"; fails=$((fails+1)); }
done
n="$(find "$P" -name '*.md' ! -name README.md ! -name ADAPTATION.md | wc -l | tr -d ' ')"
[ "$n" = "$WANT_PRINCIPLE_FILES" ] || { echo "  expected $WANT_PRINCIPLE_FILES principle files, found $n"; fails=$((fails+1)); }
[ ! -e kit/evals/triggers/principles.txt ] || { echo "  trigger eval case file for principles still exists"; fails=$((fails+1)); }

# Readers and what each points to.
want() {   # want FILE NAME...
  local f="$1"; shift
  for w in "$@"; do grep -q -- "$w" "$f" || { echo "  $f does not point to $w"; fails=$((fails+1)); }; done
}
want kit/agents/reviewer.md fix-root-causes.md boundary-discipline.md subtract-before-you-add.md kit-docs/principles/
want kit/skills/planning/SKILL.md kit-docs/principles/sequence-verifiable-units.md kit-docs/principles/type-system-discipline.md
want kit/skills/diagnosing-bugs/SKILL.md kit-docs/principles/explain-the-number.md
want kit/rules/AGENTS.global.md kit-docs/unslop.md
want kit/skills/sup/SKILL.md kit-docs/unslop.md
! grep -q 'subtract-before-you-add' kit/agents/builder.md || { echo "  builder points to subtract-before-you-add (contradicts its brief rules)"; fails=$((fails+1)); }

# Each principle file has a reader, and the README's table lists it.
for f in "$P"/*.md; do
  name="$(basename "$f" .md)"
  case "$name" in README|ADAPTATION) continue ;; esac
  grep -rq -- "$name\.md" kit/skills kit/agents kit/rules || { echo "  $name has no reader"; fails=$((fails+1)); }
  grep -qF -- "| [$name]($name.md) |" "$P/README.md" || { echo "  the README table does not list $name"; fails=$((fails+1)); }
done

# Every kit-docs path to these docs exists.
while IFS= read -r ref; do
  [ -e "kit/docs/${ref#kit-docs/}" ] || { echo "  dead pointer: $ref"; fails=$((fails+1)); }
done < <(grep -rhoE 'kit-docs/(principles/[a-z-]+\.md|unslop\.md)' kit/ | sort -u)

# No pointer to the old skills.
old="skills/""principles|skills/""unslop|\*\*principles\*\* skill|\*\*unslop\*\* skill|principle skills"
hits="$(grep -rnE "$old" kit/ || true)"
[ -z "$hits" ] || { echo "  pointers to the old skills:"; echo "$hits" | sed 's/^/    /'; fails=$((fails+1)); }

exit "$fails"
