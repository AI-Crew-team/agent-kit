#!/usr/bin/env bash
# The owner's own words for glossary terms must survive the session: the glossary format keeps them beside each term,
# the interview writes them before the session ends, and the kit keeps transcripts 90 days (Claude Code's default is 30).
source "$(dirname "$0")/../lib/lib.sh"
readonly MIN_RETENTION_DAYS=90
k="$src/kit"
need() { grep -qF -- "$2" "$3" || { echo "  $1: ${3#"$src"/} lacks '$2'"; fails=$((fails+1)); }; }

need "glossary terms stay in the code's language" "Terms in the code's language" "$k/skills/domain-modeling/GLOSSARY-FORMAT.md"
need "glossary keeps the owner's word beside a term" "owner's own word" "$k/skills/domain-modeling/GLOSSARY-FORMAT.md"
need "domain-modeling writes the owner's word inline" "owner's own word" "$k/skills/domain-modeling/SKILL.md"
need "interview writes terms before the session ends" "before the session ends" "$k/skills/interview/SKILL.md"

days="$(jq -r '.cleanupPeriodDays // empty' "$k/settings/claude/retention.json" 2>/dev/null)"
[ "${days:-0}" -ge "$MIN_RETENTION_DAYS" ] || { echo "  settings/claude/retention.json: cleanupPeriodDays is '${days}', want $MIN_RETENTION_DAYS or more"; fails=$((fails+1)); }

[ "$fails" -eq 0 ] || exit 1
exit 0
