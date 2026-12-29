#!/usr/bin/env bash
# Regression guard: hands-on testing goes through the Playwright MCP server, so no kit text may send an
# agent to the Claude in Chrome extension, `claude --chrome` or computer use. Greps the files the change cleaned.
# The allow-list below is the whole set of lines that may still name them; keep it narrow.
source "$(dirname "$0")/../lib/lib.sh"
cd "$src" || exit 1

files=(
  kit/agents/manual-tester.md kit/agents/builder.md kit/agents/reviewer.md
  kit/skills/retro/SKILL.md
  kit/README.md
)

# Banned, matched on the lower-cased line (so "Claude in Chrome" and "claude in chrome" both hit).
banned='--chrome|claude in chrome|chrome tools|chrome on([^a-z]|$)|computer[ -]use'

# Allowed phrases, lower-cased, removed from a line before the banned check. A line with a banned string
# outside these phrases still fails.
allowed_everywhere=("never use computer use" "no computer use")

hit() {   # hit <file> <line>: succeed when the line names a banned string outside the allow-list
  local f="$1" l p
  l="$(tr '[:upper:]' '[:lower:]' <<<"$2")"
  for p in "${allowed_everywhere[@]}"; do l="${l//"$p"/}"; done
  grep -Eq -- "$banned" <<<"$l"
}

# The scanner itself: it flags each banned string and lets the allowed lines through.
for s in 'run claude --chrome first' 'open it with Claude in Chrome' 'use the Chrome tools' 'Chrome on the desktop' \
         'drive it with computer use' 'Never use computer use, but use computer use for the app'; do
  hit kit/README.md "$s" || { echo "  scanner: did not flag '$s'"; fails=$((fails+1)); }
done
for s in 'Never use computer use.' 'No computer use.' "never the owner's Chrome" 'Chrome only as a browser name'; do
  ! hit kit/README.md "$s" || { echo "  scanner: flagged allowed line '$s'"; fails=$((fails+1)); }
done

# The files: none may name a banned string outside the allow-list.
for f in "${files[@]}"; do
  [ -f "$f" ] || { echo "  $f: missing (renamed? update this list)"; fails=$((fails+1)); continue; }
  n=0
  while IFS= read -r line; do
    n=$((n+1))
    if hit "$f" "$line"; then echo "  $f:$n: live Chrome-extension or computer-use wording: $line"; fails=$((fails+1)); fi
  done <"$f"
done

# manual-tester's frontmatter (its description above all) names no Chrome at all and no computer use.
fm="$(awk 'NR==1 && $0!="---"{exit} NR>1 && $0=="---"{exit} NR>1{print}' kit/agents/manual-tester.md)"
[ -n "$fm" ] || { echo "  manual-tester.md: no frontmatter found"; fails=$((fails+1)); }
lower="$(tr '[:upper:]' '[:lower:]' <<<"$fm")"
! grep -Eq -- 'chrome|computer[ -]use' <<<"$lower" || { echo "  manual-tester.md frontmatter names Chrome or computer use"; fails=$((fails+1)); }

exit "$fails"
