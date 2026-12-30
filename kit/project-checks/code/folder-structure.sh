#!/usr/bin/env bash
# changelog: By hand: give an existing project the folder structure check
# Applies to a project with an agent-kit.json (committed, or private/) and tracked source. It must run check-structure.sh
# and name a structure profile for the source outside the folders that have one by their name. A part needs a profile unless
# it has files and none of them is source. The kit's own repo does not apply.
set -uo pipefail
source "$(dirname "$0")/lib/wired.sh"
readonly PRIVATE_DIR=private
# what counts as source: the extensions of the languages the structure check reads
readonly SOURCE='\.(ts|tsx|mts|cts|js|jsx|mjs|cjs|vue|astro|svelte|css|scss|sass|less|html|htm|go|swift|kt|kts|java|cs|xaml|rs|py|pyi|rb|pl|pm|sh|bash|zsh|fish|ps1|psm1|psd1|sql|graphql|gql|proto|c|h|cpp|cc|cxx|hpp|hh|m|mm|vala|vapi|dart|php|lua|blp)$'
# folders that have a profile without being named, directly under the project or a part
readonly OWN_PROFILE_FOLDERS='(scripts|docs|contracts|\.[^/]+)/'
# the call of the wrapper; the first group is the script, the second what ends the call
readonly STRUCTURE_CALL="([^[:space:]\"'=\`(;&|]*check-structure\\.sh)[\"']?([[:space:]\"'),};&|]|\$)"

dir="$1"
[ ! -f "$dir/$KIT_REPO_MARKER" ] || exit "$EXIT_NOT_APPLICABLE"
adapter="$dir/$ADAPTER_NAME" private=""
if [ ! -f "$adapter" ]; then
  adapter="$dir/$PRIVATE_DIR/$ADAPTER_NAME" private="$PRIVATE_DIR/"
fi
[ -f "$adapter" ] || exit "$EXIT_NOT_APPLICABLE"
tracked="$(git -C "$dir" ls-files --cached 2>/dev/null | grep -vE '(^|/)node_modules/')"
grep -qE "$SOURCE" <<<"$tracked" || exit "$EXIT_NOT_APPLICABLE"

# has_source LIST: LIST holds source outside the folders that have a profile by their name. The filtered list is captured:
# under pipefail, `grep -q` at the end of a pipe turns a match into a failure by SIGPIPE
has_source() {
  local own
  own="$(grep -vE "^$OWN_PROFILE_FOLDERS" <<<"$1")"
  grep -qE "$SOURCE" <<<"$own"
}

# needs_profile PATH: the folder PATH of a part holds source of its own, or no file at all yet
needs_profile() {
  local inside
  inside="$(awk -v p="$1/" 'index($0, p) == 1 { print substr($0, length(p) + 1) }' <<<"$tracked")"
  [ -z "$inside" ] && return 0
  has_source "$inside"
}

bare=()
if jq -e '.parts | type == "object" and length > 0' "$adapter" >/dev/null 2>&1; then
  while IFS=$'\t' read -r name path; do
    if needs_profile "$path"; then bare+=("$name"); fi
  done < <(jq -r '.parts | to_entries[] | select(.value.profile == null) | [.key, .value.path] | @tsv' "$adapter")
elif ! jq -e '.layout.profile | type == "string"' "$adapter" >/dev/null 2>&1; then
  if has_source "$tracked"; then bare=(-); fi
fi
called=0
wired "$dir" "$STRUCTURE_CALL" && called=1
[ "$called" = 1 ] && [ "${#bare[@]}" -eq 0 ] && exit "$EXIT_DONE"

call="bash scripts/structure/check-structure.sh"
# private/ is only in the main worktree, so the call of the private layout names its files from there
[ -z "$private" ] || call="bash \"$MAIN_WORKTREE/${private}scripts/structure/check-structure.sh\" --config \"$MAIN_WORKTREE/$PRIVATE_DIR/$ADAPTER_NAME\""
if [ "$called" = 1 ]; then echo "The folder structure check has no profile for some source, so it cannot judge the folders."
else echo "Nothing runs the folder structure check, so folders grow past their limit unnoticed."; fi
[ "$called" = 1 ] || echo "Copy the kit's templates/project/structure/ to ${private}scripts/structure/ in the project (see the kit's docs/structure.md)."
for name in ${bare[@]+"${bare[@]}"}; do
  if [ "$name" = - ]; then echo "Add to ${private}$ADAPTER_NAME: \"layout\": {\"profile\": \"<profile>\"}"
  else echo "Add to ${private}$ADAPTER_NAME: \"profile\": \"<profile>\" in parts.$name"; fi
done
[ "$called" = 1 ] || echo "Add to the front of \"check\" in ${private}$ADAPTER_NAME, with the command that is there wrapped in ( ): $call && ( <the command that is there> )"
if [ -z "$private" ]; then echo "Then adopt today's cases and commit the baseline file it writes: $call --update-baseline"
else echo "Then adopt today's cases: $call --update-baseline"; fi
exit "$EXIT_MISSING"
