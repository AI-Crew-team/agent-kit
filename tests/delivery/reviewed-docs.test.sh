#!/usr/bin/env bash
# What a person reads about the reviewed commit and tag pushes: the stages that ask for "merge" record the commit
# first, the docs name the tool, and the kit no longer lists the two limits. Only the names are checked, not the wording.
source "$(dirname "$0")/../lib/lib.sh"
readonly KIT="$src/kit"
says() { grep -qiE -- "$2" "$KIT/$1" 2>/dev/null || { echo "  $1 does not mention '$2'"; fails=$((fails + 1)); }; }
for f in skills/playtest/SKILL.md skills/release/SKILL.md docs/ship-workflow.md; do says "$f" 'reviewed set'; done
says skills/release/SKILL.md 'reviewed set --branch'
for f in README.md docs/change-requests.md docs/stages.md docs/project-adapter.md docs/code-host-driver.md; do says "$f" 'reviewed'; done
says README.md 'kit-bin/gates/reviewed|gates/reviewed|`reviewed'
says README.md 'tag'
! grep -q 'Two known limits' "$KIT/README.md" || { echo "  kit/README.md still lists the two known limits"; fails=$((fails + 1)); }
! grep -qi 'reviewed set' "$KIT/rules/AGENTS.global.md" || { echo "  the global rules gained a line about the tool"; fails=$((fails + 1)); }
# Where the word's time is unknown, the pages that make the promise say what counts then.
for f in README.md docs/change-requests.md; do says "$f" 'last recorded commit'; done
# glab has no --verify-tag, so the gap is stated, on the page that may name a host (host-neutral.test.sh); the README links it.
says docs/code-host-driver.md 'glab release create'
says docs/code-host-driver.md 'gh release create.*--verify-tag'
says README.md 'docs/code-host-driver\.md'
[ "$fails" = 0 ] && echo "reviewed-docs: all tests pass"
exit "$fails"
