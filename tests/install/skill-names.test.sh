#!/usr/bin/env bash
# install --brain reads BRAIN/skill-names.tsv (`kit-name<TAB>own-name` per line) and writes an alias skill
# DIR/skills/<own-name>/SKILL.md for each line. The alias reads the original SKILL.md when it runs, so kit updates
# reach it; the original stays installed. A removed line removes its alias. Never touches a real profile.
source "$(dirname "$0")/../lib/lib.sh"
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
kit="$tmp/kit"; prof="$tmp/profile"; brain="$tmp/brain"
mkdir -p "$kit/bin" "$kit/rules" "$kit/skills/alpha" "$kit/skills/implement" "$prof" "$brain/skills/notes"
cp -R "$src"/kit/bin/. "$kit/bin/"; cp "$src/kit/tiers.json" "$src/kit/budgets.json" "$kit/"
echo '# global rules' >"$kit/rules/AGENTS.global.md"
printf -- '---\nname: alpha\ndescription: Alpha does\n  two lines.\nmetadata:\n  origin: own\n  licence: own\n  share: yes\n---\nBody.\n' >"$kit/skills/alpha/SKILL.md"
printf -- '---\nname: implement\ndescription: Builds.\ndisable-model-invocation: true\nmetadata:\n  origin: own\n  licence: own\n  share: yes\n---\nBuild.\n' >"$kit/skills/implement/SKILL.md"
echo '# index' >"$brain/index.md"
printf -- '---\nname: notes\ndescription: Notes.\n---\nN.\n' >"$brain/skills/notes/SKILL.md"
inst() { "$kit/bin/install" --profile "$prof" "$@" 2>&1; }
alias_of() { sed -n 's/^<!-- agent-kit alias-of: \(.*\) -->$/\1/p' "$prof/skills/$1/SKILL.md" 2>/dev/null; }

printf '# my names\nalpha\tfirst\n\nimplement\tbuild\nnotes\tjot\n' >"$brain/skill-names.tsv"
out="$(inst --brain "$brain")"; check "aliases written" 0 $?
contains "plan names the alias" "skills/first/SKILL.md" "$out"
[ "$(alias_of first)" = alpha ] || { echo "  first is not an alias of alpha"; fails=$((fails+1)); }
[ "$(alias_of build)" = implement ] || { echo "  build is not an alias of implement"; fails=$((fails+1)); }
[ "$(alias_of jot)" = notes ] || { echo "  a brain skill gets no alias"; fails=$((fails+1)); }
[ "$(readlink "$prof/skills/alpha")" = "$kit/skills/alpha" ] || { echo "  the original is no longer linked"; fails=$((fails+1)); }
a="$(cat "$prof/skills/first/SKILL.md" 2>/dev/null)"
contains "alias name" "name: first" "$a"
contains "description copied whole" 'description: "Alpha does two lines."' "$a"
contains "typed only" "disable-model-invocation: true" "$a"
contains "reads the original" "$prof/skills/alpha/SKILL.md" "$a"
contains "passes the arguments" '$ARGUMENTS' "$a"
[ "$(grep -c '^disable-model-invocation:' "$prof/skills/build/SKILL.md")" = 1 ] || { echo "  build has the field twice"; fails=$((fails+1)); }
out="$("$kit/bin/doctor" --profile "$prof" 2>&1)"; check "doctor clean" 0 $?
out="$(inst)"; check "rerun" 0 $?; contains "rerun changes nothing" "nothing to change" "$out"

# A new description in the kit reaches the alias at the next install.
perl -pi -e 's/^description: Alpha does/description: Alpha now does/' "$kit/skills/alpha/SKILL.md"
out="$(inst)"; check "description changed" 0 $?
grep -q 'description: "Alpha now does two lines.' "$prof/skills/first/SKILL.md" || { echo "  alias kept the old description"; fails=$((fails+1)); }

# A list saved with CRLF line endings works the same.
perl -pi -e 's/\n/\r\n/' "$brain/skill-names.tsv"
out="$(inst)"; check "crlf list" 0 $?; contains "crlf changes nothing" "nothing to change" "$out"
perl -pi -e 's/\r\n/\n/' "$brain/skill-names.tsv"

# Bad lines: refused, nothing changed.
bad() {   # bad label line text-in-output
  cp "$brain/skill-names.tsv" "$tmp/names.bak"
  printf '%b\n' "$2" >>"$brain/skill-names.tsv"
  out="$(inst)"; check "$1" 1 $?; contains "$1: named" "$3" "$out"
  mv "$tmp/names.bak" "$brain/skill-names.tsv"
}
bad "unknown skill" 'nosuch\tother' "skill-names.tsv line 6: no skill named nosuch"
bad "alias takes a skill's name" 'alpha\tnotes' "skill-names.tsv line 6: notes is already a skill"
bad "alias used twice" 'implement\tfirst' "skill-names.tsv line 6: first is named twice"
bad "bad characters" 'alpha\tMy Name' "skill-names.tsv line 6: 'My Name' is not a skill name"
bad "no tab" 'alpha first' "skill-names.tsv line 6: want kit-name<TAB>own-name"
[ "$(alias_of first)" = alpha ] || { echo "  a refused run changed the aliases"; fails=$((fails+1)); }

# An alias file edited by hand is a conflict, like a rendered agent.
echo extra >>"$prof/skills/first/SKILL.md"
out="$(inst)"; check "edited alias" 1 $?; contains "edited alias named" "skills/first/SKILL.md" "$out"
perl -0pi -e 's/extra\n\z//' "$prof/skills/first/SKILL.md"

# A removed line removes its alias and its folder.
printf 'implement\tbuild\n' >"$brain/skill-names.tsv"
out="$(inst)"; check "line removed" 0 $?
[ ! -e "$prof/skills/first" ] || { echo "  removed alias left behind"; fails=$((fails+1)); }
[ -f "$prof/skills/build/SKILL.md" ] || { echo "  kept alias removed"; fails=$((fails+1)); }

# No list: no aliases. --no-brain and --uninstall take them out.
out="$(inst --no-brain)"; check "forget brain" 0 $?
[ ! -e "$prof/skills/build" ] || { echo "  --no-brain left the alias"; fails=$((fails+1)); }
out="$(inst --brain "$brain")"; check "brain again" 0 $?
[ -f "$prof/skills/build/SKILL.md" ] || { echo "  alias not back"; fails=$((fails+1)); }
out="$(inst --uninstall)"; check "uninstall" 0 $?
[ ! -e "$prof/skills/build" ] || { echo "  uninstall left the alias"; fails=$((fails+1)); }

exit "$fails"
