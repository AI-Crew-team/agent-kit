#!/usr/bin/env bash
# What an answer names beside the merge, through the whole hook: the commit in "I approve 9cb74e14, merge" has to be the one
# that merges, and the item in "second review for KIT-20: yes, merge" the item of that request. The wordings themselves are
# in merge-answers.test.sh.
# The runtime inputs of merge-word (bin/hook-inputs.tsv), since every case here runs the hook whole.
# reads: kit/hooks/merge-word kit/bin/lib.sh kit/bin/gates/reviewed kit/bin/gates/ship-plan kit/bin/gates/spec-approved
# reads: kit/bin/landing/branch-cleanup.sh kit/bin/landing/owner-record.sh kit/bin/landing/removal-setting.sh
# reads: kit/bin/ship/prerequisites kit/bin/ship/prerequisites.sh kit/bin/ship/related-repo kit/bin/stages/feature-docs
# reads: kit/hooks/push-guard/alone.pl kit/hooks/push-guard/guard.sh kit/hooks/push-guard/push-options.pl
# reads: kit/hooks/push-guard/shell-reader.pl kit/hooks/push-guard/tags.sh
source "$(dirname "$0")/../lib/lib.sh"
source "$(dirname "$0")/fixture.sh"
source "$(dirname "$0")/one-request.sh"

readonly AUTO_LAND=kit-bin/landing/auto-land
readonly SHORT_SHA=7 DIGITS_COMMIT=12345678

# --- The commit an answer names is the one that merges. -----------------------------------------------------------------
names_both() {   # names_both ROW COMMIT [HEAD]: the last refusal holds the commit named and the head
  [ "$DECISION" = deny ] || { echo "  $1: not refused"; fails=$((fails + 1)); }
  reason_has "$1" "$2"; reason_has "$1" "${3:-${HEAD_SHA:0:SHORT_SHA}}"
}
for host in gitlab github; do
  on_host "$host"
  for other in "$OTHER_COMMIT" "$DIGITS_COMMIT"; do
    for w in "I approve $other, merge" "I approve commit $other, second review yes, merge" "I approve $other"; do
      asked; owner "$w"; decide "$MERGE" "$tmp/$REPO"; names_both "$REPO, another commit ($w)" "$other"
      says ok; owner thanks; decide "$MERGE" "$tmp/$REPO"; names_both "$REPO, another commit, later ($w)" "$other"
    done
  done
done
on_host gitlab
# An earlier approval of the same request does not stand in for it, and one of another request stays.
for first in merge yes; do
  setup "$ask_ab"; owner "$first"; says "Now, can I merge $LA?"; owner "I approve $OTHER_COMMIT, merge"
  held "another commit after '$first'" "$A"; names_both "another commit after '$first'" "$OTHER_COMMIT"
  pass "another commit after '$first', the other request" "$B"
done
setup "$ask_ab"; owner "I approve ${HEAD_SHA:0:NAMED_SHA}, merge"
pass 'two asked, the one of the commit' "$A"; held 'two asked, the other one' "$B"
says ok; owner thanks; pass 'two asked, the one of the commit, later' "$A"; held 'two asked, the other one, later' "$B"
# An item can be any request: an approval that names one and another commit leaves no earlier word standing in for it.
for w in "I approve $OTHER_COMMIT, merge $ITEM" "I approve $OTHER_COMMIT, second review for $ITEM: yes, merge"; do
  for first in merge yes; do
    setup "Can I merge $LA?"; item_record ra "$LA" "$ITEM"; owner "$first"; says "Can I merge $LB?"; owner "$w"
    held "another commit for an item after '$first' ($w)" "$A"
    expect "another commit for an item after '$first' ($w): landing" deny "$LAND" "$tmp/ra"
    says ok; owner thanks; held "another commit for an item after '$first' ($w), later" "$A"
  done
done
# A commit inside a code block or pasted text is not read, so the approval of it is none.
fence='```'
for w in "I approve${nl}$fence${nl}$OTHER_COMMIT${nl}$fence${nl}merge" "I approve ${fence}$OTHER_COMMIT$fence, merge" "I approve: ${fence}$OTHER_COMMIT$fence" \
  "I approve <pasted_content id=\"1\">$OTHER_COMMIT</pasted_content id=\"1\">, merge" "merge ${fence}$OTHER_COMMIT$fence" \
  "I approve commit${nl}${fence}text${nl}$OTHER_COMMIT fix the login${nl}$fence${nl}merge"; do
  asked; owner "$w"; expect "a commit in a block ($w)" deny "$MERGE" "$tmp/$REPO"
  says ok; owner thanks; expect "a commit in a block ($w), later" deny "$MERGE" "$tmp/$REPO"
done
asked; owner "merge${nl}${fence}${nl}a log without a commit${nl}$fence"; expect 'a log beside the merge' '' "$MERGE" "$tmp/$REPO"
# A commit in the link of the request, with no question before it.
for host in gitlab github; do
  on_host "$host"
  for w in "merge $LINK/commits/$OTHER_COMMIT" "I approve. Merge $LINK/commits/$OTHER_COMMIT" "second review for $LINK/commits/$OTHER_COMMIT: yes, merge"; do
    asked Done.; owner "$w"; expect "a commit in the link, no question ($w)" deny "$MERGE" "$tmp/$REPO"
  done
  asked Done.; owner "merge $LINK/commits"; expect 'a link to the commits' '' "$MERGE" "$tmp/$REPO"
done
on_host gitlab
# A running /auto-ship merges without asking, but not past an approval of another commit.
SHIP="<command-name>/auto-ship</command-name><command-args>$ITEM</command-args>"
FRONT="kit-bin/host/code-host merge $A --method squash --outside-workflow --expected-head $HEAD_SHA"
for w in "I approve $OTHER_COMMIT" "I approve ${fence}$OTHER_COMMIT$fence"; do
  asked Done.; owner "$SHIP"; expect 'a run merges its request' '' "$FRONT" "$tmp/$REPO"
  says "Can I merge $LINK?"; owner "$w"; expect "a run, and another commit ($w)" deny "$FRONT" "$tmp/$REPO"
done
asked Done.; owner "$SHIP"; says "Can I merge $LINK?"; owner "I approve ${HEAD_SHA:0:NAMED_SHA}"
expect 'a run, and its commit' '' "$FRONT" "$tmp/$REPO"
# So does one that names the request by its number or link, beside the merge or beside another answer.
for w in "second review for !$A: yes, merge" "second review for $LA: yes, merge" "merge !$A" "!$A"; do
  setup "Can I merge $LA?"; owner merge; says "Can I merge $LB?"; owner "I approve $OTHER_COMMIT. $w"
  held "another commit for a request ($w)" "$A"
  says ok; owner thanks; held "another commit for a request ($w), later" "$A"
  expect "another commit for a request ($w): landing" deny "$LAND" "$tmp/ra"
done
# A commit the reader does not take in approves nothing, whatever stands around it, and ends the older word and a run.
logged="$fence${nl}$OTHER_COMMIT fix the login${nl}$fence"
for w in "I approve - $logged, merge" "I approve \xe2\x80\x94 $logged${nl}merge" "I approve! $logged${nl}merge" "I approve, merge${nl}$logged" \
  "I approve \xf0\x9f\x91\x8d <pasted_content id=\"1\">$OTHER_COMMIT fix the login</pasted_content id=\"1\">, merge" \
  "I approve $fence$OTHER_COMMIT$fence, merge" "Approved: $OTHER_COMMIT" "I approve: $OTHER_COMMIT" "I approve **$OTHER_COMMIT**, merge" \
  "I approve ($OTHER_COMMIT)" "I approve $OTHER_COMMIT please" "I approve $OTHER_COMMIT for $ITEM, merge" "I approve the commit $OTHER_COMMIT" \
  "merge $OTHER_COMMIT" "yes, $OTHER_COMMIT" "ok for $OTHER_COMMIT" "go ahead with $OTHER_COMMIT" "$OTHER_COMMIT: yes, merge" \
  "$OTHER_COMMIT looks good, merge" "yes, merge the head commit $OTHER_COMMIT" "merge now: $OTHER_COMMIT" "yes please, $OTHER_COMMIT" \
  "ok, take $OTHER_COMMIT" "merge now: $DIGITS_COMMIT" "merge v1.2-3-g$OTHER_COMMIT" "merge${nl}$logged" "yes${nl}$logged" \
  "merge${nl}${fence}text${nl}$OTHER_COMMIT${nl}$fence" "lgtm, merge <pasted_content id=\"1\">commit $OTHER_COMMIT</pasted_content id=\"1\">" \
  "merge $LINK/commits/$OTHER_COMMIT" "I approve $LINK/commits/$OTHER_COMMIT, merge" "merge $LINK/diffs?commit_id=$OTHER_COMMIT" \
  "second review for $LINK/commits/$OTHER_COMMIT: yes, merge"; do
  w="$(printf '%b' "$w")"
  asked; owner merge; says "Can I merge $LINK?"; owner "$w"; expect "an unread commit ($w)" deny "$MERGE" "$tmp/$REPO"
  says ok; owner thanks; expect "an unread commit ($w), later" deny "$MERGE" "$tmp/$REPO"
  asked Done.; owner "$SHIP"; says "Can I merge $LINK?"; owner "$w"; expect "a run, and an unread commit ($w)" deny "$FRONT" "$tmp/$REPO"
done
# A commit in a message that approves nothing keeps the word, and so does a log beside other words.
asked; owner merge; says ok; owner "the tests are red$nl$logged"; expect 'a log beside other words' '' "$MERGE" "$tmp/$REPO"
asked; owner merge; says ok; owner "what changed in $OTHER_COMMIT?"; expect 'a question about a commit' '' "$MERGE" "$tmp/$REPO"
# The same where no agent message names a request.
asked Done.; owner "I approve $OTHER_COMMIT, merge"; decide "$MERGE" "$tmp/$REPO"; names_both 'another commit, no question' "$OTHER_COMMIT"
asked Done.; owner "I approve ${HEAD_SHA:0:NAMED_SHA}, merge"; expect 'the commit, no question' '' "$MERGE" "$tmp/$REPO"
# The landing commands, which pin no commit on their line.
for c in "$LAND" "$AUTO_LAND --now $A"; do
  asked; owner "I approve ${HEAD_SHA:0:NAMED_SHA}, merge"; expect "landing the commit ($c)" '' "$c" "$tmp/$REPO"
  asked; owner "I approve $OTHER_COMMIT, merge"; decide "$c" "$tmp/$REPO"; names_both "landing another commit ($c)" "$OTHER_COMMIT"
done
asked; owner "I approve ${HEAD_SHA:0:NAMED_SHA}, merge"
# shellcheck disable=SC2016  # literal text for the hook
expect 'a landing in a folder the hook cannot tell' deny 'cd "$SOMEWHERE" && '"$LAND" "$tmp/$REPO"

# --- A branch linked to another request after the word: what the answer names is held against the link of then. ---------
# The lines are written by hand, in the shape the tool gives them: the fixture's clock runs ahead of the real one.
late() {   # late QUESTION_LINK ANSWER: the answer, then a record that links the branch of rb to number 1
  setup "Can I merge $1?"; owner "$2"; record_line "$tmp/rb" feat/rb "$(head_of rb)" "$(gl_link rb "$A")"
}
rb_commit="$(head_of rb)"; rb_commit="${rb_commit:0:NAMED_SHA}"
for w in "I approve $rb_commit" "I approve $rb_commit, second review for !$B: yes, merge"; do
  late "$LB" "$w"; expect "the commit and the request of then ($w)" '' "$LAND" "$tmp/rb"
done
for w in "I approve $OTHER_COMMIT" "I approve $OTHER_COMMIT, second review for !$B: yes, merge" "I approve $rb_commit, second review for !$A: yes, merge"; do
  late "$LB" "$w"; expect "another commit or request than then ($w)" deny "$LAND" "$tmp/rb"
done
late "$(gl_link rb "$A")" "I approve $rb_commit"; expect 'the commit, for a request linked later' deny "$LAND" "$tmp/rb"

# --- The item beside another answer narrows the merge to it, and never reaches past the question. -----------------------
two_items() {   # two_items QUESTION: request 1 is of KIT-20 and request 2 of KIT-21
  forget_records; record "$A" "$B"; item_record ra "$LA" "$ITEM"; item_record rb "$LB" "$OTHER_ITEM"; new_session; says "$1"
}
two_items "$ask_ab"; owner "second review for $ITEM: yes, merge"
pass 'two items, the named one' "$A"; held 'two items, the other one' "$B"
says ok; owner thanks; pass 'two items, the named one, later' "$A"; held 'two items, the other one, later' "$B"
for lead in '' 'I approve, '; do
  two_items "Can I merge $LA?"; owner "${lead}second review for $OTHER_ITEM: yes, merge"
  held "the item of a request nobody asked about ($lead)" "$A" "$B"
  says ok; owner thanks; held "the item of a request nobody asked about ($lead), later" "$A" "$B"
done
two_items "$ask_ab"; new_commit "$A"; record "$A"; owner "second review for $ITEM: yes, merge"
held 'an item, and a commit after the question' "$A"; old_commit "$A"
two_items "$ask_ab"; owner "second review for $ITEM: yes, merge"
expect 'landing the named item' '' "$LAND" "$tmp/ra"; expect 'landing the other item' deny "$LAND" "$tmp/rb"
says ok; owner thanks
expect 'landing the named item, later' '' "$LAND" "$tmp/ra"; expect 'landing the other item, later' deny "$LAND" "$tmp/rb"

finish merge-named-commit
