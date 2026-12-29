#!/usr/bin/env bash
# A typed-only skill (disable-model-invocation: true) cannot be loaded by the model: the Skill tool refuses it. So no
# skill, agent or global rule may tell the model to call or run one. It names the file to read and follow instead. A line
# that tells the owner to type the command says "owner".
source "$(dirname "$0")/../lib/lib.sh"
cd "$src" || exit 1

names="$(for f in kit/skills/*/SKILL.md; do
  awk 'NR==1 && $0=="---" {fm=1; next} fm && $0=="---" {exit}
       fm && /^disable-model-invocation:[[:space:]]*true/ {n=split(FILENAME, p, "/"); print p[n-1]}' "$f"
done | paste -sd '|' -)"
[ -n "$names" ] || { echo "  found no typed-only skill: the frontmatter scan is broken"; fails=$((fails+1)); }

# scan DIR...: print each line that sends the model to a typed-only skill.
scan() {
  grep -rnE --include='*.md' --exclude='ADAPTATION.md' "Skill tool[^.]*[\"\`]($names)[\"\`]" "$@"
  grep -rnE --include='*.md' --exclude='ADAPTATION.md' "[Rr]un( the)? \`?/($names)([^a-z-]|\$)" "$@" | grep -vi 'owner'
}

hits="$(scan kit/skills kit/agents kit/rules)"
[ -z "$hits" ] || { echo "  the model is sent to a typed-only skill (name the file to read and follow):"; sed 's/^/    /' <<<"$hits"; fails=$((fails+1)); }

# The scan itself catches both forms and allows a line for the owner.
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
first="${names%%|*}"
printf 'Call the Skill tool with "%s" now.\n' "$first" >"$tmp/a.md"
printf 'When done, run `/%s`.\n' "$first" >"$tmp/b.md"
printf 'Tell the owner to run `/%s` again.\n' "$first" >"$tmp/c.md"
out="$(scan "$tmp")"
contains "scan: Skill tool form" "a.md" "$out"
contains "scan: run form" "b.md" "$out"
lacks "scan: a line for the owner" "c.md" "$out"

exit "$((fails > 0))"
