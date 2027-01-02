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

if [ "$fails" = 0 ]; then echo "merge-phrases: all tests pass"; else echo "merge-phrases: $fails failed"; fi
exit "$fails"
