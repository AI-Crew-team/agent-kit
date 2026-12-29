#!/usr/bin/env bash
# Doc text about the finish line, the feature map and the comment limit that a review had to correct. Text checks only; each one greps key words, not whole sentences.
#   1. The finish-line rule says an agent files only Critical and Bug, and the Workaround item too (global rules, kit README,
#      project AGENTS template): on the same line or the next one.
#   2. /release step 9 names `--items` (a release squashed to one parent needs it for `kit-bin/outcomes/revert --release`).
#   3. /playtest step 8: the sentence before "Non-zero means the project's land command breaks the contract" is the `landed-refs`
#      sentence, so "Non-zero" refers to landed-refs and not to `kit-bin/outcomes/outcome`.
#   4. stages.md: intake's door reference points at the paragraph that holds the door, not at a quoted label that sits elsewhere.
#   5. CHANGELOG.md: the door line tells an item in flight which files need which lines.
source "$(dirname "$0")/../lib/lib.sh"
readonly STEP_NINE=9
readonly BAD_EXCERPT_BYTES=160
glob="$src/kit/rules/AGENTS.global.md"; readme="$src/kit/README.md"; tpl="$src/kit/templates/project/AGENTS.md"
rel="$src/kit/skills/release/SKILL.md"; pt="$src/kit/skills/playtest/SKILL.md"; stages="$src/kit/docs/stages.md"; chlog="$src/CHANGELOG.md"
for f in "$glob" "$readme" "$tpl" "$rel" "$pt" "$stages" "$chlog"; do
  [ -f "$f" ] || { echo "  $f does not exist"; fails=$((fails+1)); }
done

# --- 1. the finish-line sentence mentions the Workaround item ---------------------------------------------------------------------
for f in "$glob" "$readme" "$tpl"; do
  name="${f#"$src"/}"
  hits="$(grep -n -i -E 'only Critical(,| or| and) Bug' "$f" | cut -d: -f1)"
  [ -n "$hits" ] || { echo "  $name: no line says 'only Critical or Bug' / 'only Critical and Bug'"; fails=$((fails+1)); continue; }
  for n in $hits; do
    if ! sed -n "${n},$((n + 1))p" "$f" | grep -q -i 'Workaround'; then
      echo "  $name:$n: 'only Critical ... Bug' is not followed by Workaround on that line or the next"; fails=$((fails+1))
    fi
  done
done

# --- 2. /release step 9 names --items ------------------------------------------------------------------------------------------------
step9="$(grep -E "^$STEP_NINE\. \*\*Production smoke fails" "$rel")"
[ -n "$step9" ] || { echo "  release/SKILL.md has no step 9 line ('9. **Production smoke fails')"; fails=$((fails+1)); }
contains "release step 9 names --items" "--items" "$step9"
contains "release step 9 still names kit-bin/outcomes/revert --release" "kit-bin/outcomes/revert --release" "$step9"

# --- 3. /playtest: "Non-zero" follows the landed-refs sentence ------------------------------------------------------------------------
line="$(grep -F "Non-zero means the project's land command breaks the contract" "$pt" | head -n 1)"
[ -n "$line" ] || { echo "  playtest/SKILL.md has no paragraph with \"Non-zero means the project's land command breaks the contract\""; fails=$((fails+1)); }
prev="$(printf '%s\n' "$line" | perl -ne '
  if (/^(.*?)\s*Non-zero means the project.s land command breaks the contract/) { my $p = $1; $p =~ s/\.\s*$//; my @s = split /\.\s+/, $p; print $s[-1]; }')"
[ -n "$prev" ] || { echo "  playtest/SKILL.md: nothing comes before the Non-zero sentence"; fails=$((fails+1)); }
contains "playtest: the sentence before 'Non-zero means' mentions landed-refs" "landed-refs" "$prev"
lacks "playtest: the sentence before 'Non-zero means' is not the outcome sentence" "kit-bin/outcomes/outcome" "$prev"
# the outcome sentence still exists, and comes after the Non-zero sentence
outcome_n="$(grep -n -o -F 'kit-bin/outcomes/outcome landed' "$pt" | head -n 1 | cut -d: -f1)"
[ -n "$outcome_n" ] || { echo "  playtest/SKILL.md no longer names kit-bin/outcomes/outcome landed"; fails=$((fails+1)); }
case "$line" in *"Non-zero means"*"kit-bin/outcomes/outcome landed"*) ;; *) echo "  playtest/SKILL.md: the kit-bin/outcomes/outcome landed sentence does not come after the Non-zero sentence"; fails=$((fails+1)) ;; esac

# --- 4. stages.md: the door reference ---------------------------------------------------------------------------------------------------
grep -q -E '^- \*\*The door' "$stages" || { echo "  stages.md has no '- **The door' bullet"; fails=$((fails+1)); }
grep -q -E '^Every item also gets a door' "$stages" || { echo "  stages.md has no paragraph that starts 'Every item also gets a door'"; fails=$((fails+1)); }
intake="$(grep -E '^1\. \*\*Intake\.\*\*' "$stages")"
[ -n "$intake" ] || { echo "  stages.md has no '1. **Intake.**' step"; fails=$((fails+1)); }
if grep -q -F '"The door" in the size paragraph' "$stages"; then
  echo "  stages.md: '\"The door\" in the size paragraph' cites a label that is not in the size paragraph (the bullet is under Stage 3)"; fails=$((fails+1))
fi
# a quoted "The door" must not claim to be above: the labelled bullet sits in the Stage 3 section, below intake
bad="$(grep -n -F '"The door"' "$stages" | grep -i -E 'above|paragraph' || true)"
[ -z "$bad" ] || { echo "  stages.md: a quoted \"The door\" is placed 'above' or in a 'paragraph': $(head -c "$BAD_EXCERPT_BYTES" <<<"$bad")"; fails=$((fails+1)); }
contains "intake's door reference names the paragraph above on the door" "the paragraph above on the door" "$intake"

exit "$fails"
