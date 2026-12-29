#!/usr/bin/env bash
# The sentences that make the feature map a kit standard are in the docs.
#   kit/docs/feature-map.md       the contract: an index README.md that lists every feature file, `channel:`, `paths:`, the H2s
#                                 (How to get to it (user POV) among them), a `Status:` line, who reads the files; shareable text
#   kit/skills/playtest/SKILL.md  touched-features run in step 3 or 3b, the `Features:` bullet in the stop block, left out when no feature was touched
#   kit/docs/stages.md            the verification-skill bullet names the feature-map doc, and says /playtest reports each touched feature
# Each pin is a case-insensitive regular expression over the file with its line breaks and runs of blanks folded into one blank,
# so a re-wrapped paragraph still matches. The order of sentences is not pinned.
source "$(dirname "$0")/../lib/lib.sh"
readonly GAP_ADJACENT=20
readonly GAP_NEAR=30
readonly GAP_PHRASE=60
readonly GAP_WIDE_PHRASE=80
readonly GAP_WIDE_CLAUSE=150
readonly GAP_SENTENCE=200
readonly GAP_WIDE_SENTENCE=250
readonly STEP_HANDS_ON=3
readonly STEP_MUTATION=4
readonly STEP_STOP_BLOCK=7
readonly STEP_MERGE=8
doc="$src/kit/docs/feature-map.md"
skillmd="$src/kit/skills/playtest/SKILL.md"
stages="$src/kit/docs/stages.md"

flat() { tr '\n' ' ' <"$1" | tr -s ' \t'; }
has() {   # has FILE LABEL EXTENDED-REGEX: the folded text of FILE matches, ignoring case
  [ -f "$1" ] || { echo "  $2: $1 does not exist"; fails=$((fails+1)); return; }
  flat "$1" | /usr/bin/grep -Eiq -- "$3" || { echo "  $2: $(basename "$1") lacks /$3/"; fails=$((fails+1)); }
}
hasnt() {   # hasnt FILE LABEL EXTENDED-REGEX: the file exists and does not match
  [ -f "$1" ] || { echo "  $2: $1 does not exist"; fails=$((fails+1)); return; }
  ! /usr/bin/grep -Eiq -- "$3" "$1" || { echo "  $2: $(basename "$1") has /$3/"; fails=$((fails+1)); }
}

# --- kit/docs/feature-map.md: the contract ----------------------------------------------------------------------------------------------
[ -f "$doc" ] || { echo "  kit/docs/feature-map.md does not exist"; fails=$((fails+1)); }
/usr/bin/grep -Eq '^# [^ ]' "$doc" 2>/dev/null || { echo "  feature-map.md: no H1 line"; fails=$((fails+1)); }
has "$doc" "the index lives in a verification skill's features folder" 'skills/verify-[^/ ]*/features/'
has "$doc" "the index is README.md" 'README\.md'
has "$doc" "one index per verification skill" 'one (index )?`?README\.md`? per verification skill'
has "$doc" "the README lists every feature file" 'lists? every feature file'
has "$doc" "channel: key" '`?channel:`?'
has "$doc" "channel script" '`script`'
has "$doc" "channel browser" '`browser`'
has "$doc" "channel desktop" '`desktop`'
has "$doc" "chrome is read as browser" 'chrome`?[^.]{0,'"$GAP_PHRASE"'}(read|treated|counts?)[^.]{0,'"$GAP_NEAR"'}as `?browser'
has "$doc" "paths: key" '`?paths:`?'
has "$doc" "paths are globs" 'globs?'
has "$doc" "an H1 and one paragraph in each feature file" 'H1[^.]{0,'"$GAP_WIDE_PHRASE"'}one paragraph|one paragraph[^.]{0,'"$GAP_WIDE_PHRASE"'}H1'
has "$doc" "Status: line" '`?Status:`?'
has "$doc" "Status: says whether a run proved the recipe" 'whether a (test )?run (has )?(proved|proven)'
has "$doc" "the four H2s, in this order" 'Sub-features.{1,'"$GAP_SENTENCE"'}How to get to it \(user POV\).{1,'"$GAP_SENTENCE"'}Driving it with.{1,'"$GAP_SENTENCE"'}Gotchas'
has "$doc" "a feature file counts as a test file" 'feature file[^.]{0,'"$GAP_PHRASE"'}(counts?|is)[^.]{0,'"$GAP_NEAR"'}test file'
has "$doc" "test_paths" 'test_paths'
has "$doc" "only a test author changes it" 'only (a|the) test author'
has "$doc" "touched-features reads it" 'touched-features'
has "$doc" "project-checks reads it" 'project-checks'
has "$doc" "doctor --project reads it" 'doctor --project'
# shareable: no home path, no project name, no link into the brain
hasnt "$doc" "no home path" '/Users/|/home/|~/'
# The names come from two private lists: the name denylist bin/check-staged reads and the brain's project names. A machine with neither
# skips this check; a list that is there and holds no name fails it.
listed=0
for names in "${AGENT_KIT_DENYLIST:-$HOME/.config/agent-kit/name-denylist.txt}" \
  "${AGENT_KIT_PROJECT_NAMES:-${BRAIN_DIR:-$HOME/brain}/lint/project-names.txt}"; do
  [ -f "$names" ] || continue
  listed=1
  patterns="$(grep -vE '^[[:space:]]*(#|$)' "$names")"
  [ -n "$patterns" ] || { echo "  no project name: $(basename "$names") is empty"; fails=$((fails+1)); continue; }
  ! /usr/bin/grep -qiF -- "$patterns" "$doc" || { echo "  no project name: feature-map.md holds a name from $(basename "$names")"; fails=$((fails+1)); }
done
[ "$listed" = 1 ] || echo "  skipped: no list of names, so names are not checked"
hasnt "$doc" "no link into the brain" 'brain/'

# --- kit/skills/playtest/SKILL.md: touched features in step 3 and in the stop block -----------------------------------------------------
has "$skillmd" "runs touched-features with a base" 'touched-features --base'
has "$skillmd" "touched-features is run from the integration branch's worktree" 'touched-features --base[^.]{0,'"$GAP_SENTENCE"'}worktree|worktree[^.]{0,'"$GAP_SENTENCE"'}touched-features --base'
has "$skillmd" "a script feature's result is pass or fail" '`?pass`? or `?fail`?'
has "$skillmd" "not run is only for a real block" 'not run \(<reason>\)`? is only for a real block'
has "$skillmd" "script features: the result comes from the check record" 'script features?[^.]{0,'"$GAP_WIDE_SENTENCE"'}check record'
has "$skillmd" "browser features: the manual tester's result" 'browser features?[^.]{0,'"$GAP_WIDE_SENTENCE"'}manual[- ]tester'
has "$skillmd" "desktop features go to the release" 'desktop features?[^.]{0,'"$GAP_WIDE_CLAUSE"'}left for the release'
has "$skillmd" "a Features: bullet with the feature file and the channel" 'Features: <feature file> \(<channel>\):'
has "$skillmd" "one bullet per touched feature" 'one per touched feature'
has "$skillmd" "no touched feature: the bullet is left out" 'Leave out every bullet[^.]*no touched features'
# the bullet sits under **Checks** in the stop block, before **Left for the release**
bullet="$(awk '/^[ \t]*\*\*Checks\*\*/ { on = 1; next } /^[ \t]*\*\*Left for the release\*\*/ { on = 0 } on && /^[ \t]*- Features:/ { print; exit }' "$skillmd" 2>/dev/null)"
[ -n "$bullet" ] || { echo "  playtest SKILL.md: the stop block has no '- Features:' bullet between **Checks** and **Left for the release**"; fails=$((fails+1)); }
# the step numbers other files cite stay as they are
for step in "$STEP_HANDS_ON"'\. \*\*Hands-on check\*\*' "$STEP_MUTATION"'\. \*\*Mutation gate and exclusions\.\*\*' "$STEP_STOP_BLOCK"'\. \*\*Stop block\*\*' "$STEP_MERGE"'\. \*\*Merge on the owner'; do
  /usr/bin/grep -Eq "^$step" "$skillmd" || { echo "  playtest SKILL.md: step '${step//\\/}' moved or was renamed"; fails=$((fails+1)); }
done

# --- kit/docs/stages.md: the verification-skill bullet ----------------------------------------------------------------------------------
line="$(/usr/bin/grep -F 'kit-bin/gates/touched-features' "$stages" 2>/dev/null | /usr/bin/grep -F '.claude/skills/verify-' | head -n 1)"
[ -n "$line" ] || { echo "  stages.md: no bullet that names kit-bin/gates/touched-features and the verification skill"; fails=$((fails+1)); }
/usr/bin/grep -Eiq 'feature-map\.md' <<<"$line" || { echo "  stages.md: the verification-skill bullet does not name feature-map.md as the contract"; fails=$((fails+1)); }
/usr/bin/grep -Eiq '/playtest`? reports each touched feature with its result' <<<"$line" || { echo "  stages.md: the bullet lacks the sentence that /playtest reports each touched feature with its result"; fails=$((fails+1)); }
/usr/bin/grep -Eiq 'reports each touched feature with its result[^.]{0,'"$GAP_ADJACENT"'}stop block' <<<"$line" || { echo "  stages.md: the bullet does not say where /playtest reports it (its stop block)"; fails=$((fails+1)); }
# the existing words of the bullet stay
for w in 'each touched script feature driven with the verify skill' 'Left for the release|left for the release' 'chrome'; do
  /usr/bin/grep -Eq -- "$w" <<<"$line" || { echo "  stages.md: the verification-skill bullet lost '$w'"; fails=$((fails+1)); }
done

exit "$fails"
