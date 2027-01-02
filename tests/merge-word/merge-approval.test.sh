#!/usr/bin/env bash
# The owner approves once. merge-word (kit/hooks/merge-word/run.sh, grants.sh, asks.pl) against transcripts in the format
# Claude Code writes: one full run of the hook or two for each kind of decision the transcript makes. Which words approve is
# proven in one process (merge-phrases.test.sh); commits, records and repositories in merge-commits.test.sh; the question
# itself and the land commands in merge-ask.test.sh.
# The runtime inputs of merge-word (bin/hook-inputs.tsv), since every case here runs the hook whole.
# reads: kit/hooks/merge-word kit/bin/lib.sh kit/bin/gates/reviewed kit/bin/gates/ship-plan kit/bin/gates/spec-approved
# reads: kit/bin/landing/branch-cleanup.sh kit/bin/landing/owner-record.sh kit/bin/landing/removal-setting.sh
# reads: kit/bin/ship/prerequisites kit/bin/ship/prerequisites.sh kit/bin/ship/related-repo kit/bin/stages/feature-docs
# reads: kit/hooks/push-guard/alone.pl kit/hooks/push-guard/guard.sh kit/hooks/push-guard/push-options.pl
# reads: kit/hooks/push-guard/shell-reader.pl kit/hooks/push-guard/tags.sh
# The commands are literal text for the hook: nothing is expanded here.
# shellcheck disable=SC2016
source "$(dirname "$0")/../lib/lib.sh"
source "$(dirname "$0")/fixture.sh"

readonly REAL_ORDER='Merge and run a new thread on sonnet 5.6 to fix problems'
readonly OTHER_NUMBER=2 MINUTES=10
three="1. Should I delete the old notes?${nl}2. Can I merge $LA, $LB and $LC?${nl}3. Should I open an issue for the mute?"

# --- What approves: a yes, numbered yeses, and what stands beside them. ------------------------------------------------
setup; record "$D"; owner yes; pass 'yes' "$A" "$C"; held 'a request the question did not ask about' "$D"
setup "$three"; owner '1. Yes 2. Yes 3. Yes'; pass 'numbered yes' "$A" "$B"
setup "$three"; owner '1. Yes 2. No 3. Yes'; held 'numbered yes with a no' "$A"

# --- A bare and a named merge, as the latest message and kept past a later one. ---------------------------------------
setup; owner "$REAL_ORDER"; pass 'a bare merge, latest' "$A"; says ok; owner 'what is left to do after this?'; pass 'a bare merge, kept' "$B"
setup; owner "merge !$A"; pass 'a named merge, latest' "$A"; held 'a named merge, latest, the others' "$B"
says ok; owner thanks; pass 'a named merge, kept' "$A"; held 'a named merge, kept, the others' "$B"

# --- A question without links asks about nothing: the latest message's names are all it approves. -----------------------
setup 'Both are ready.'; owner "merge !$A"; pass 'no links, the named one' "$A"; held 'no links, another one' "$B"
expect 'no links, both on one line' deny "$(merge_cmd "$A") && $(merge_cmd "$B")"

# --- What ends an approval. --------------------------------------------------------------------------------------------
setup; owner yes; says ok; owner stop; held 'a stop' "$A"; says ok; owner 'and the docs?'; held 'a stop, then a question' "$B"
setup "$ask_ab"; owner merge; says ok; owner "close #$OTHER_NUMBER"; says ok; owner thanks
held 'one taken back by name' "$B"; pass 'one taken back by name, the other' "$A"
setup "$ask_ab"; owner yes; says ok; owner 'drop feat/rb'; says ok; owner merge
held 'a branch taken back, then a bare merge' "$B"; pass 'a branch taken back, then a bare merge, the other' "$A"
setup 'Done.'; owner "merge !$A"; says ok; owner "close #$A"; says ok; owner merge; held 'named, taken back, then a bare merge' "$A"
setup 'Done.'; owner "merge !$A"; says ok; owner "close #$OTHER_NUMBER"; says ok; owner merge
pass 'named, another taken back, then a bare merge' "$A"
setup "$ask_ab"; owner yes; says ok; owner "only !$A"; held 'a pick' "$B"
setup "$ask_ab"; owner yes; says ok; owner wait; says 'Waiting.'; owner merge; pass 'merge after a stop' "$A" "$B"

# --- A message that is not read is quoted, and a yes that approves nothing says why. -----------------------------------
setup "$ask_ab"; owner 'merge the pair'; held 'unread words' "$A"
reason_has 'unread words' '"merge the pair"'; reason_has 'unread words' 'Wordings it reads'
setup "$ask_ab"; owner 'merge. Hang on'; held 'unread rest' "$A"; reason_has 'unread rest is quoted' 'merge. Hang on'
setup "$ask_ab"; owner "yes. Wait $MINUTES minutes"; held 'an unread yes' "$A"; reason_has 'an unread yes is quoted' "yes. Wait $MINUTES minutes"
setup; owner 'yes, merge both'; held 'both of three' "$A"; reason_has 'both of three' 'exactly two'
setup "Can I merge $LA, $LB and $LC? Should I also delete the branches?"; owner yes; held 'a yes to an unclear question' "$A"
reason_has 'unclear question' 'does not say which merge'; reason_has 'unclear question' 'Next step, you'
setup 'Shall I continue?'; owner yes; held 'a yes to an unnamed question' "$A"; reason_has 'unnamed question' 'named no request the hook can read'
SESSION="$tmp/session"; setup "Can I merge !$A?"; owner yes; held 'a number asked outside a repository' "$A"
reason_has 'outside a repository' 'with the request'

# --- The words anywhere but in the owner's typed message. -------------------------------------------------------------
for author in says result relayed subagent headless pasted; do
  setup; "$author" 'merge'; held "not the owner ($author)" "$A"
done
setup; says yes; held 'not the owner (the agent says yes)' "$A"

# --- An interrupt and a picked answer. ---------------------------------------------------------------------------------
setup; owner yes; says ok; interrupted; owner 'what happened?'; held 'an interrupt' "$A"
setup; owner yes; asks_pick; picked 'No, wait'; owner 'and the docs?'; held 'a picked answer' "$A"

# --- Something stood between the question and the answer, or the answer was typed before the question. ----------------
for between in result calls relayed queued owner; do
  setup
  if [ "$between" = owner ]; then owner 'one moment, what changed'; else "$between" x; fi
  owner yes; held "between the question and the answer ($between)" "$A"
done
forget_records; record "$A"; new_session; tick; early="$AT"; says "Can I merge $LA?"; owner_at "$early" yes; held 'typed before the question' "$A"
setup; notice; owner yes; held 'a task notice between' "$A"

# --- Three merges, over several turns, after one approval. ------------------------------------------------------------
setup; owner '1. Yes 2. Yes 3. Yes'
for n in "$A" "$B" "$C"; do
  pass 'three merges' "$n"
  calls "$(merge_cmd "$n")"; result merged; says "Merged $n."; owner "and how did $n go?"; says fine
done

finish merge-approval
