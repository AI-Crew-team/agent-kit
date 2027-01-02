#!/usr/bin/env bash
# Which words approve a merge, and of which requests: every phrase read in one Perl process by the readers the hook loads
# (kit/hooks/merge-word/rest.pl and asks.pl), with the hook's rule for a request (phrases/rule.pl). The cases are in
# phrases/tables.pl. A full run of the hook costs far more than a phrase is worth: the kinds of decision it makes are
# run in merge-approval.test.sh, merge-commits.test.sh and merge-ask.test.sh.
# reads: tests/merge-word/phrases
source "$(dirname "$0")/../lib/lib.sh"
readonly MERGE_WORD="$src/kit/hooks/merge-word"
readonly A=1 B=2

# rest.pl takes request.sh's pattern of a link from the environment.
LP="$(bash -c 'source "$1" && printf %s "$LINK_PERL"' _ "$MERGE_WORD/request.sh")" || fails=$((fails + 1))
LP="$LP" MA_HOOK="$MERGE_WORD" perl "$(dirname "$0")/phrases/phrases.pl" || fails=$((fails + 1))

# --- The strict reader of pushes and tags: the expectations are what the reader before the wider order reader gave. ----
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
strict() {   # strict MESSAGE: what the reader of pushes and tags makes of it
  local file="$tmp/strict.jsonl"
  jq -nc --arg t "$1" '{type: "user", origin: {kind: "human"}, message: {role: "user", content: $t}}' >"$file"
  (source "$src/kit/bin/lib.sh"; owner_merge_items "$file" >/dev/null 2>&1) && echo yes || echo no
}
for w in "merge of this" 'merge all of them' "merge $A $B" "merge #$A and #$B"; do
  [ "$(strict "$w")" = no ] || { echo "  the strict reader takes '$w'"; fails=$((fails + 1)); }
done
for w in merge 'merge it now' "merge #$A" 'merge. After the merge, run /release.' 'yes, merge them' 'merge. Hang on tight'; do
  [ "$(strict "$w")" = yes ] || { echo "  the strict reader refuses '$w'"; fails=$((fails + 1)); }
done

# --- The bare "release", which push-guard takes for one version tag: the whole message is the word, or it is none. ------
released() {   # released MESSAGE
  local file="$tmp/released.jsonl"
  jq -nc --arg t "$1" '{type: "user", origin: {kind: "human"}, message: {role: "user", content: $t}}' >"$file"
  (source "$src/kit/bin/lib.sh"; owner_said_release "$file" 2>/dev/null) && echo yes || echo no
}
for w in release Release 'RELEASE!' 'yes, release' 'Yes. Release.' 'ok release it' 'release please' 'please release it now' 'go ahead and release' \
  $'let\xe2\x80\x99s release' 'looks good, release' 'looks good release' 'yes - release' 'perfect, release' 'yes — release' $'release\nthanks'; do
  [ "$(released "$w")" = yes ] || { echo "  the bare release is refused: '$w'"; fails=$((fails + 1)); }
  # It approves no merge and no push of a branch.
  [ "$(strict "$w")" = no ] || { echo "  '$w' approves a merge"; fails=$((fails + 1)); }
done
for w in 'release?' 'should I release' 'can you release' "don't release" 'do not release' $'do not\nrelease' 'never release' 'release. no' 'no. release' \
  'wait, release' 'not yet, release' "release. Don't" 'release if CI passes' 'release later' 'maybe release' 'release when green' '"release"' \
  '“release”' "'release'" '`release`' '> release' 'you said release' '<pasted_content id="1">release</pasted_content>' \
  $'<pasted_content id="1">log</pasted_content>\nrelease' $'```\nrelease\n```' 'release notes' 'the release' 'a release' 'good release' 'Great release, thanks' \
  'release v0.2.0' 'release 0.2.0' "release #$A" "release $A" 'release ENG-42' '/release' '$release' '#release' 'release/1.2' 'pre-release' 'release-please' '--release' 'good-release' 'released' \
  'releases' 'release the docs' 'release to staging' 'release не сейчас' 'release ❌' 'I read the notes. Release.' 'release. Then fix the typo.' \
  "don't wait, release" merge yes ok ''; do
  [ "$(released "$w")" = no ] || { echo "  '$w' counts as a bare release"; fails=$((fails + 1)); }
done

if [ "$fails" = 0 ]; then echo "merge-phrases: all tests pass"; else echo "merge-phrases: $fails failed"; fi
exit "$fails"
