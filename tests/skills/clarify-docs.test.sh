#!/usr/bin/env bash
# clarify: the skill asks the owner only when an answer changes what a user sees or can do, costs money
# or adds a dependency, cannot be undone, or contradicts an approved decision; every other finding is the agent's
# `My call:`, listed in one "My calls" block. The old depth question and batch veto are gone. Text checks match key
# tokens, so any sensible wording passes.
# shellcheck disable=SC2016
source "$(dirname "$0")/../lib/lib.sh"
cd "$src" || exit 1
sk=kit/skills/clarify/SKILL.md
for f in "$sk" kit/bin/gates/brief-ready; do [ -f "$f" ] || { echo "  $f does not exist"; fails=$((fails+1)); }; done
body="$(cat "$sk")"
has()  { grep -Eiq -- "$2" <<<"$body" || { echo "  $sk: $1 (no match for $2)"; fails=$((fails+1)); }; }
hasnt() { ! grep -Eiq -- "$2" <<<"$body" || { echo "  $sk: $1 (still matches $2)"; fails=$((fails+1)); }; }

# The four conditions, in the step that replaced "set the depth".
has "condition a: what a user sees or can do" 'users will notice.*see.*able to do'
has "condition b: money, paid service, dependency" 'money.*(paid service|dependency)'
has "condition c: cannot be undone, one-way door" 'one-way: reverting the commits would not'
readonly ONE_WAY_SECTION=9
has "names the blast-radius one-way-door section" "blast-radius\\.md.*section ${ONE_WAY_SECTION}"
has "condition d: contradicts an approved decision" 'against a decision the owner has approved'
# The My call format and the My calls block.
has "My call format" 'My call: <decision> \(<why>\)'
has "My calls block title" '\*\*My calls\*\*'
has "the block asks nothing" 'My calls.*no question in it'
has "doubt means decide and list" 'cannot tell which side.*settle it yourself'
has "asked ones one at a time, recommended first" 'one question per message.*advice first'
# The removed rules.
hasnt "no batch veto" 'batch veto|batch-veto|batch question'
hasnt "no depth question" 'which (of the two )?depths?|set the depth|Set the depth'
hasnt "no L and XL ask everything" 'ask every finding'
# brief-ready is told about My call.
grep -qF 'My call:' kit/bin/gates/brief-ready || { echo "  kit/bin/gates/brief-ready: header does not name My call:"; fails=$((fails+1)); }
grep -qF 'My call:' <<<"$body" && grep -Eq 'brief-ready.*My call|My call.*brief-ready|`My call:` lines' <<<"$body" || { echo "  $sk: step 9 does not say brief-ready skips My call lines"; fails=$((fails+1)); }

[ "$fails" = 0 ] && echo "clarify-docs: all tests pass"
exit "$fails"
