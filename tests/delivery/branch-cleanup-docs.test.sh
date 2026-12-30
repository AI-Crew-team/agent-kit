#!/usr/bin/env bash
# The words around branch cleanup: rules, skills, templates and docs say that merged short-lived branches are deleted, how
# to turn that off and how to bring a branch back; the CHANGELOG has its line. Text checks match key words, not sentences.
source "$(dirname "$0")/../lib/lib.sh"
readonly GAP=240
readonly SETTING=remove_merged_branches
readonly RESTORE_RE='git branch <name> <sha>'
readonly LOG_NAME=deleted-branches.tsv
readonly OPT_OLD=--old-branches
readonly OPT_JUST=--just-landed
readonly OLD_WORDS='branches stay|the branch stays|keeps? branches|keeps its branch'
cd "$src" || exit 1
flat() { tr '\n' ' ' <"$1"; }
has() { grep -Eiq -- "$2" <<<"$3" || { echo "  $1: no match for /$2/"; fails=$((fails+1)); }; }
hasnt() { ! grep -Eiq -- "$2" <<<"$3" || { echo "  $1: still matches /$2/"; fails=$((fails+1)); }; }
k=kit

# nothing says branches stay any more
for f in "$k/rules/AGENTS.global.md" "$k/templates/project/AGENTS.md" "$k/skills/auto-ship/SKILL.md" "$k/skills/build/SKILL.md" \
         "$k/skills/playtest/SKILL.md" "$k/skills/release/SKILL.md" docs/reference/refusals.md bin/public-docs.json; do
  hasnt "$f: no 'branches stay'" "$OLD_WORDS" "$(flat "$f")"
done
hasnt "land.sh template: the branch no longer stays" 'the branch stays' "$(flat "$k/templates/project/land.sh")"
# build: a merged slice's branch goes
has "build: merged slice branches go" "slice[^.]{0,$GAP}branch[^.]{0,$GAP}(delet|remov|goes)|(delet|remov)[^.]{0,$GAP}slice[^.]{0,$GAP}branch" "$(flat "$k/skills/build/SKILL.md")"

# the two landings a session makes by hand name the branch and commit they merged
for f in "$k/skills/build/SKILL.md" "$k/skills/auto-ship/SKILL.md"; do has "$f passes $OPT_JUST" "$OPT_JUST" "$(flat "$f")"; done

# the docs name the setting, the log, the restore command and the option for old branches
docs="$(cat "$k"/docs/*.md "$k/README.md")"
for w in "$SETTING" "$LOG_NAME" "$OPT_OLD" "$OPT_JUST"; do has "docs name $w" "$w" "$docs"; done
grep -qF -- "$RESTORE_RE" <<<"$docs" || { echo "  docs: no restore command '$RESTORE_RE'"; fails=$((fails+1)); }
has "new-machine.md: the setting" "$SETTING" "$(flat "$k/docs/new-machine.md")"
has "driver contract: the branch command" '\| *`branch NAME`' "$(cat "$k/docs/code-host-driver.md")"
has "CHANGELOG has its line" "$SETTING|merged[^.]{0,$GAP}branch[^.]{0,$GAP}(delet|remov)" "$(awk '/^## /{n++} n==1' CHANGELOG.md)"

# a project whose settings name no dev branch has nothing deleted, and the words around deletion say so
for f in "$k/README.md" "$k/docs/new-machine.md" "$k/docs/project-adapter.md" "$k/docs/stages.md" docs/reference/commands.md \
         "$k/templates/project/AGENTS.md" "$k/skills/playtest/SKILL.md" "$k/skills/build/SKILL.md" \
         "$k/skills/auto-ship/SKILL.md"; do
  has "$f: the dev branch is needed" "(names?( a| no)?|no) (\`environments\.dev\.branch\`|dev branch)" "$(flat "$f")"
done

# --old-branches is for a person: no hook, skill or script passes it
passers="$(grep -rlF -- "$OPT_OLD" "$k/hooks" "$k/skills" "$k/bin/landing/auto-land" "$k/bin/landing/catch-up" "$k/templates" 2>/dev/null | grep -v '/test\.sh$' || true)"
for f in $passers; do
  hasnt "$f passes $OPT_OLD to sweep" "sweep[^\`.]{0,$GAP}$OPT_OLD" "$(flat "$f")"
done

exit "$fails"
