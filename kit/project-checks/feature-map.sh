#!/usr/bin/env bash
# changelog: A project's verification feature map now has a contract, and doctor checks it.
# A project with a verification skill (.claude/skills/verify-*/features/) keeps a README.md that lists every feature
# file there, and each feature file has `channel:` and `paths:` in its frontmatter, a `How to get to it (user POV)`
# section and a `Status:` line (docs/feature-map.md). A project with no such folder does not apply.
set -uo pipefail
readonly EXIT_NOT_APPLICABLE=2
readonly SKILLS_DIR=.claude/skills
readonly VERIFY_SKILL_PREFIX=verify-
readonly FEATURES_DIR=features
readonly README=README.md
readonly FRONTMATTER_FENCE=---
readonly SINGLE_QUOTE="'"
readonly HAS_PATHS=yes
readonly STATUS_LINE='^Status:'
readonly HOW_TO_GET_THERE_HEADING='^## How to get to it \(user POV\)[[:space:]]*$'
dir="$1"
shopt -s nullglob
folders=("$dir/$SKILLS_DIR/$VERIFY_SKILL_PREFIX"*"/$FEATURES_DIR")
[ "${#folders[@]}" -gt 0 ] || exit "$EXIT_NOT_APPLICABLE"

problems=()
for f in "${folders[@]}"; do
  [ -d "$f" ] || continue
  rel="${f#"$dir"/}"
  readme="$f/$README"
  if [ ! -f "$readme" ]; then
    problems+=("$rel has no README.md. Add an index that lists every feature file (docs/feature-map.md).")
  fi
  for ff in "$f"/*.md; do
    base="$(basename "$ff")"
    [ "$base" = "$README" ] && continue
    name="$rel/$base"
    if [ -f "$readme" ]; then
      esc="$(printf '%s' "$base" | sed 's/[][\.*^$+?(){}|/]/\\&/g')"
      if ! grep -Eq "\\((\\./)?$esc\\)|\`$esc\`|\`(\\./)?$esc\`" "$readme"; then
        problems+=("$rel/README.md does not list $base. Add a line to its Features list: - [Name](./$base): one sentence.")
      fi
    fi
    fm="$(awk -v fence="$FRONTMATTER_FENCE" 'NR == 1 { if ($0 != fence) exit; next } $0 == fence { exit } { print }' "$ff")"
    channel="$(printf '%s\n' "$fm" | awk -v squote="$SINGLE_QUOTE" '/^channel:/ { v = $0; sub(/^channel:[ \t]*/, "", v); gsub("[\"" squote " \t]", "", v); print v; exit }')"
    case "$channel" in
      script|browser|desktop|chrome) ;;
      "") problems+=("$name has no channel: in its frontmatter. Add channel: script, browser or desktop.") ;;
      *) problems+=("$name has channel: $channel. Use script, browser or desktop.") ;;
    esac
    has_paths="$(printf '%s\n' "$fm" | awk -v yes="$HAS_PATHS" '
      /^paths:/ { v = $0; sub(/^paths:[ \t]*/, "", v); if (v != "" && v != "[]") { print yes; exit } inlist = 1; next }
      inlist && /^[ \t]*- / { print yes; exit }
      /^[^ \t]/ { inlist = 0 }')"
    [ "$has_paths" = "$HAS_PATHS" ] || problems+=("$name has no paths: in its frontmatter. List the globs of the code the feature runs on.")
    grep -Eq "$HOW_TO_GET_THERE_HEADING" "$ff" ||
      problems+=("$name has no '## How to get to it (user POV)' section. Add it after '## Sub-features'.")
    grep -Eq "$STATUS_LINE" "$ff" ||
      problems+=("$name has no Status: line. Add one under the first paragraph: Status: proven on <date> (evidence <path>), or Status: not run yet.")
  done
done

[ "${#problems[@]}" -gt 0 ] || exit 0
first="${problems[0]%%. *}"
if [ "${#problems[@]}" -gt 1 ]; then echo "$first (and $((${#problems[@]} - 1)) more in the feature map)"; else echo "$first"; fi
for p in "${problems[@]}"; do echo "$p"; done
echo "The contract is docs/feature-map.md in the kit."
exit 1
