#!/usr/bin/env bash
# install --brain links BRAIN/skills/<name>/ and renders BRAIN/agents/<name>.md like the kit's own: the owner's
# private skills and agents, which never reach the kit export or the starter. --no-brain and --uninstall take
# them out again. A brain skill or agent with a kit name is a conflict. Never touches a real profile.
source "$(dirname "$0")/../lib/lib.sh"
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
kit="$tmp/kit"; prof="$tmp/profile"; brain="$tmp/brain"
mkdir -p "$kit/bin" "$kit/rules" "$kit/skills/alpha" "$kit/agents" "$prof" "$brain/skills/notes" "$brain/agents"
cp -R "$src"/kit/bin/. "$kit/bin/"; cp "$src/kit/tiers.json" "$src/kit/budgets.json" "$kit/"
echo '# global rules' >"$kit/rules/AGENTS.global.md"
printf -- '---\nname: alpha\ndescription: Alpha.\nmetadata:\n  origin: own\n  licence: own\n  share: yes\n---\nBody.\n' >"$kit/skills/alpha/SKILL.md"
printf -- '---\nname: reviewer\ndescription: Reviews.\ntier: light\nmetadata:\n  origin: own\n  licence: own\n  share: yes\n---\nReview.\n' >"$kit/agents/reviewer.md"
echo '# index' >"$brain/index.md"
printf -- '---\nname: notes\ndescription: Notes.\nmetadata:\n  origin: own\n  licence: own\n  share: no\n---\nBody.\n' >"$brain/skills/notes/SKILL.md"
printf -- '---\nname: reader\ndescription: Reads.\ntier: strong\n---\nRead.\n' >"$brain/agents/reader.md"
inst() { "$kit/bin/install" --profile "$prof" "$@" 2>&1; }

out="$(inst)"; check "kit only" 0 $?
[ ! -e "$prof/skills/notes" ] || { echo "  brain skill linked without a brain"; fails=$((fails+1)); }

out="$(inst --brain "$brain")"; check "with brain" 0 $?
[ "$(readlink "$prof/skills/notes")" = "$brain/skills/notes" ] || { echo "  brain skill not linked"; fails=$((fails+1)); }
[ "$(readlink "$prof/skills/alpha")" = "$kit/skills/alpha" ] || { echo "  kit skill not linked"; fails=$((fails+1)); }
grep -qx 'model: opus' "$prof/agents/reader.md" 2>/dev/null || { echo "  brain agent not rendered with its tier"; fails=$((fails+1)); }
contains "brain skill shown" "skills/notes" "$out"
out="$("$kit/bin/doctor" --profile "$prof" 2>&1)"; check "doctor clean" 0 $?
out="$(inst)"; check "rerun" 0 $?; contains "rerun changes nothing" "nothing to change" "$out"

# A brain skill or agent named like a kit one: refused, nothing changed.
mkdir -p "$brain/skills/alpha"; echo x >"$brain/skills/alpha/SKILL.md"
out="$(inst)"; check "skill name clash" 1 $?; contains "skill clash named" "skills/alpha" "$out"
rm -r "$brain/skills/alpha"
cp "$brain/agents/reader.md" "$brain/agents/reviewer.md"
out="$(inst)"; check "agent name clash" 1 $?; contains "agent clash named" "agents/reviewer.md" "$out"
rm "$brain/agents/reviewer.md"

# A skill dropped from the brain is unlinked.
mkdir -p "$brain/skills/extra"; echo e >"$brain/skills/extra/SKILL.md"
out="$(inst)"; check "added skill" 0 $?; [ -L "$prof/skills/extra" ] || { echo "  added skill not linked"; fails=$((fails+1)); }
rm -r "$brain/skills/extra"
out="$(inst)"; check "dropped skill" 0 $?; [ ! -e "$prof/skills/extra" ] && [ ! -L "$prof/skills/extra" ] || { echo "  dropped skill still linked"; fails=$((fails+1)); }

out="$(inst --no-brain)"; check "forget brain" 0 $?
[ ! -L "$prof/skills/notes" ] || { echo "  --no-brain left the brain skill"; fails=$((fails+1)); }
[ ! -e "$prof/agents/reader.md" ] || { echo "  --no-brain left the brain agent"; fails=$((fails+1)); }
[ -L "$prof/skills/alpha" ] || { echo "  --no-brain dropped a kit skill"; fails=$((fails+1)); }

out="$(inst --brain "$brain")"; check "brain again" 0 $?
out="$(inst --uninstall)"; check "uninstall" 0 $?
[ ! -L "$prof/skills/notes" ] && [ ! -e "$prof/agents/reader.md" ] || { echo "  uninstall left brain items"; fails=$((fails+1)); }

exit "$fails"
