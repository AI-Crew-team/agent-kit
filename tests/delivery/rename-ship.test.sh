#!/usr/bin/env bash
# check-ledger: this suite scans whole folders, so these globs make every file below them an input: kit/* kit/*/ bin/* tests/*/
# the rename of the two ship skills: the old send skill is now auto-ship and the old stop skill is now approve-ship. Hard rename: no alias folder, no shim. This suite checks that
#
# 1. no tracked file under kit/, bin/ or tests/ names an old skill, and no path does;
# 2. the two new skill folders exist, their shared procedure is kit/docs/ship-workflow.md, and the old folders are gone;
# 3. each SKILL.md carries the new name and says how it differs from Claude Code's built-in /ship;
#
# The old names are built from pieces, so that this file does not spell them and passes its own scan.
# reads: kit bin tests
source "$(dirname "$0")/../lib/lib.sh"
cd "$src" || exit 1
readonly MAX_PATHS_SHOWN=12
readonly BUILTIN_SHIP='built-in /ship'

OLD_SEND="full"; OLD_SEND="${OLD_SEND}-send"
OLD_STOP="full"; OLD_STOP="${OLD_STOP}-stop"

# --- 1: no old name ---------------------------------------------------------------------------------------------
bad=""
while IFS= read -r f; do
  [ -n "$f" ] || continue
  bad="$bad $f"
done < <(git grep -I -l -E -e "${OLD_SEND}|${OLD_STOP}" -- kit bin tests ':(exclude,glob)kit/skills/*/scripts/vendor/**' | LC_ALL=C sort)
[ -z "$bad" ] || { echo "  an old skill name is still named in:"; printf '    %s\n' $bad; fails=$((fails+1)); }
paths="$(git ls-files kit bin tests | /usr/bin/grep -E -e "${OLD_SEND}|${OLD_STOP}" || true)"
[ -z "$paths" ] || { echo "  a tracked path still carries an old name:"; sed 's/^/    /' <<<"$paths" | head -n "$MAX_PATHS_SHOWN"; fails=$((fails+1)); }

# --- 2: the new folders exist, the old ones are gone -----------------------------------------------------------------------------------
for p in auto-ship/SKILL.md approve-ship/SKILL.md; do
  [ -f "kit/skills/$p" ] || { echo "  kit/skills/$p does not exist"; fails=$((fails+1)); }
done
[ -f kit/docs/ship-workflow.md ] || { echo "  kit/docs/ship-workflow.md does not exist"; fails=$((fails+1)); }
for old in "$OLD_SEND" "$OLD_STOP"; do
  [ ! -e "kit/skills/$old" ] || { echo "  kit/skills/$old still exists (no alias folder)"; fails=$((fails+1)); }
done
for s in auto-ship approve-ship; do
  /usr/bin/grep -qF 'kit-docs/ship-workflow.md' "kit/skills/$s/SKILL.md" || { echo "  $s does not read kit-docs/ship-workflow.md"; fails=$((fails+1)); }
done

# --- 3: name and the difference from the built-in /ship --------------------------------------------------------------------------------
for s in auto-ship approve-ship; do
  f="kit/skills/$s/SKILL.md"
  [ -f "$f" ] || continue
  [ "$(sed -n 's/^name: *//p' "$f" | head -n 1)" = "$s" ] || { echo "  $f: frontmatter name is not $s"; fails=$((fails+1)); }
  desc="$(sed -n 's/^description: *//p' "$f" | head -n 1)"
  contains "$f description says how it differs from the built-in /ship" "$BUILTIN_SHIP" "$desc"
  contains "$f description names its own command" "/$s" "$desc"
done

exit "$fails"
