#!/usr/bin/env bash
# A skill tagged codex that only the owner may start (disable-model-invocation: true) carries
# agents/openai.yaml with allow_implicit_invocation: false, so Codex does not load it on its own. An untagged skill
# has no such file. Runs against the real kit and the brain's skills.
source "$(dirname "$0")/../lib/lib.sh"
cd "$src" || exit 1
readonly OPENAI_YAML="agents/openai.yaml"
readonly OPENAI_KEY="allow_implicit_invocation: false"

# fm_has FILE REGEX: a frontmatter line matches.
fm_has() { awk 'NR==1 && $0=="---" {fm=1; next} fm && $0=="---" {exit} fm' "$1" | grep -Eq "$2"; }

n_skills=0; n_typed=0
for f in kit/skills/*/SKILL.md brain-template/skills/*/SKILL.md; do
  dir="$(dirname "$f")"; name="$(basename "$dir")"; n_skills=$((n_skills+1))
  yaml="$dir/$OPENAI_YAML"
  if fm_has "$f" '^[[:space:]]+tools:[[:space:]]*\[([^]]*[, ])?codex([, ][^]]*)?\]' && fm_has "$f" '^disable-model-invocation:[[:space:]]*true'; then
    n_typed=$((n_typed+1))
    if [ -f "$yaml" ] && grep -q '^policy:' "$yaml" && grep -qE "^[[:space:]]+${OPENAI_KEY}[[:space:]]*\$" "$yaml"; then :
    else echo "  $name: tagged codex and typed-only, but $OPENAI_YAML lacks policy.$OPENAI_KEY"; fails=$((fails+1)); fi
  elif fm_has "$f" '^[[:space:]]+tools:[[:space:]]*\[([^]]*[, ])?codex([, ][^]]*)?\]'; then :
  elif [ -e "$yaml" ]; then echo "  $name: not tagged codex but has $OPENAI_YAML"; fails=$((fails+1)); fi
done
# The four brain skills go to Codex and Antigravity.
for name in brain-ask brain-capture brain-lint brain-triage; do
  fm_has "brain-template/skills/$name/SKILL.md" '^[[:space:]]+tools:.*codex.*antigravity' || { echo "  $name: not tagged codex and antigravity"; fails=$((fails+1)); }
done
[ "$n_skills" -gt 0 ] || { echo "  the frontmatter scan found no skill: it is broken"; fails=$((fails+1)); }
echo "  scanned $n_skills skills, $n_typed tagged codex and typed-only"

# The scan sees both tags in a throwaway skill.
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
printf -- '---\nname: x\ndisable-model-invocation: true\nmetadata:\n  tools: [claude, codex]\n---\n' >"$tmp/SKILL.md"
fm_has "$tmp/SKILL.md" '^[[:space:]]+tools:[[:space:]]*\[([^]]*[, ])?codex([, ][^]]*)?\]' || { echo "  scan misses the codex tag"; fails=$((fails+1)); }
fm_has "$tmp/SKILL.md" '^disable-model-invocation:[[:space:]]*true' || { echo "  scan misses disable-model-invocation"; fails=$((fails+1)); }
exit "$((fails > 0))"
