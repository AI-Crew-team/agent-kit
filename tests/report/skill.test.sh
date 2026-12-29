#!/usr/bin/env bash
# /report-bug is started by the person only, and it shows the preview, gets a yes and only then sends.
source "$(dirname "$0")/../lib/lib.sh"
readonly FRONTMATTER_FENCES=2
dir="$src/kit/skills/report-bug"; skill="$dir/SKILL.md"; yaml="$dir/agents/openai.yaml"; doc="$src/kit/docs/bug-reports.md"
for f in "$skill" "$yaml" "$doc"; do [ -f "$f" ] || { echo "  missing ${f#"$src"/}"; exit 1; }; done
fm="$(awk 'NR==1 && $0=="---" {fm=1; next} fm && $0=="---" {exit} fm' "$skill")"
body="$(awk '$0=="---" {n++; next} n>=fences' fences="$FRONTMATTER_FENCES" "$skill")"
has() { grep -qE -- "$2" <<<"$3" || { echo "  $1"; fails=$((fails+1)); }; }   # has LABEL ERE TEXT
has "not typed only" '^disable-model-invocation:[[:space:]]*true' "$fm"
has "origin" '^[[:space:]]+origin:[[:space:]]*own' "$fm"
has "licence" '^[[:space:]]+licence:[[:space:]]*MIT' "$fm"
has "share" '^[[:space:]]+share:[[:space:]]*yes' "$fm"
for t in claude codex grok antigravity; do has "tools lacks $t" "^[[:space:]]+tools:.*[[ ,]${t}[],]" "$fm"; done
grep -q '^policy:' "$yaml" && grep -qE '^[[:space:]]+allow_implicit_invocation: false[[:space:]]*$' "$yaml" ||
  { echo "  openai.yaml does not turn implicit invocation off"; fails=$((fails+1)); }

# the order: preview, then the person's yes, then send
at() { grep -niE -- "$1" <<<"$body" | head -1 | cut -d: -f1; }   # at ERE: the first body line that matches
p="$(at 'bug-report[^`]* preview|`preview')"; s="$(at 'bug-report[^`]* send|`send')"; c="$(at 'confirm')"
[ -n "$p" ] && [ -n "$s" ] && [ -n "$c" ] || { echo "  the skill does not name preview, confirm and send"; exit 1; }
[ "$p" -lt "$s" ] || { echo "  send comes before preview"; fails=$((fails+1)); }
[ "$c" -le "$s" ] || { echo "  the confirmation comes after send"; fails=$((fails+1)); }
has "no --confirm digest on send" '\-\-confirm' "$body"
has "security problems are not sent to SECURITY.md" 'SECURITY\.md' "$body"
for w in attach session cancel accepted 'not sent' 'Discord' 'Windows'; do has "the skill does not mention $w" "$w" "$body"; done
for w in 'Discord' 'redact' 'report\.json' 'reports@ai-crew\.dev'; do has "bug-reports.md does not mention $w" "$w" "$(cat "$doc")"; done
exit "$((fails > 0))"
