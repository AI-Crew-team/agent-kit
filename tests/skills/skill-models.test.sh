#!/usr/bin/env bash
# fresh-review maps model words to tiers (a guard that the mapping stays), and the overview never
# offers, asks about or starts a code review.
source "$(dirname "$0")/../lib/lib.sh"
readonly SHOWN_HITS=5
fr="$(cat "$src/kit/skills/fresh-review/SKILL.md")"
for pair in 'Haiku light' 'Sonnet standard' 'Opus strong' 'Fable top'; do
  contains "fresh-review maps $pair" "$pair" "$fr"
done
contains "fresh-review: all four pairs in one line" "Haiku light, Sonnet standard, Opus strong, Fable top" "$fr"
contains "fresh-review: a tier word maps to itself" '(`light`, `standard`, `strong`, `top`)' "$fr"

for term in 'code review' '--reviewed' 'review-bar'; do
  hits="$(grep -rniF -e "$term" "$src/kit/skills/playtest/references" "$src/kit/skills/playtest/scripts" 2>/dev/null | grep -v '/scripts/vendor/' || true)"
  [ -z "$hits" ] || { echo "  the overview still has '$term':"; sed 's/^/    /' <<<"$hits" | head -n "$SHOWN_HITS"; fails=$((fails+1)); }
done
exit "$fails"
