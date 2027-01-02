#!/usr/bin/env bash
# The merge approval against what the repositories hold: a commit made after the word, a record made late or missing, a
# merge that pins no commit, numbers that name two things, and branches that take the typed word every time. One full run of
# the hook or two for each kind of decision (see merge-approval.test.sh for the others).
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

readonly AUTO_LAND=kit-bin/landing/auto-land LAND='kit-bin/landing/catch-up main'
ask_two="1. Can I merge $LA?${nl}2. Can I merge $LB?"

# --- A new commit needs a new approval, for that request only. ---------------------------------------------------------
setup; owner merge; says ok; owner 'did the tests pass?'
new_commit "$B"; pass 'a new commit, the others' "$A"; held 'a new commit' "$B"; reason_has 'a new commit' 'code-host ask'
record "$B"; held 'a new commit, recorded again' "$B"
old_commit "$B"
setup "$ask_ab"; owner yes; says ok; owner wait; new_commit "$A"; record "$A"; says 'Waiting.'; owner merge
held 'a commit after the question, then merge after a stop' "$A"; pass 'a commit after the question, the other' "$B"
old_commit "$A"
for first in merge yes; do
  setup "$ask_ab"; [ "$first" = merge ] || { owner "$first"; says ok; }
  new_commit "$A"; record "$A"; owner merge; held "a commit after the question ($first)" "$A"; pass "the unchanged one ($first)" "$B"
  says ok; owner thanks; held "a commit after the question ($first), later" "$A"
  old_commit "$A"
done
setup "$ask_ab"; owner yes; says ok; owner wait; says 'Waiting.'; owner merge; says ok; new_commit "$A"; record "$A"; owner thanks
held 'merge after a stop, then a new commit' "$A"; pass 'merge after a stop, then a new commit, the unchanged one' "$B"
old_commit "$A"
setup; owner merge; says ok; new_commit "$A"; record "$A"; owner 'how is it going?'
expect 'kept word: auto-land takes no unapproved commit' deny "$AUTO_LAND --now $A" "$tmp/ra"
old_commit "$A"

setup "$ask_ab"; owner yes; says ok; new_commit "$A"; record "$A"; owner thanks
expect 'a recorded commit after the yes: auto-land' deny "$AUTO_LAND --now $A" "$tmp/ra"
expect 'a recorded commit after the yes: auto-land of the other' '' "$AUTO_LAND --now $B" "$tmp/rb"
old_commit "$A"

# --- Several merges on one line: each is judged. ------------------------------------------------------------------------
setup "$ask_ab"; owner merge
expect 'both asked, one line' '' "$(merge_cmd "$A") && $(merge_cmd "$B")"
expect 'the second not asked' deny "$(merge_cmd "$A") && $(merge_cmd "$C")"
new_commit "$B"; record "$B"
expect 'a new commit on the second' deny "$(merge_cmd "$A") && $(merge_cmd "$B")"
old_commit "$B"
# The same, asked about twice: the later yes does not renew the earlier question.
setup "Can I merge $LA?"; owner yes; says ok; new_commit "$A"; record "$A"; says "Can I merge $LB?"; owner yes; says ok; owner thanks
held 'a commit between two questions' "$A"; pass 'the later question' "$B"
old_commit "$A"

# --- A record made late or missing. -------------------------------------------------------------------------------------
forget_records; new_session; owner finish; says "$ask_abc"; owner merge
held 'no record' "$A"
reason_has 'no record' 'run the same command again'; reason_has 'no record' 'Do not ask the owner'; reason_has 'no record' 'Next step, you'
record "$A" "$B" "$C"; pass 'recorded after merge' "$A"; says merged; owner 'what is left?'; pass 'recorded after merge, later' "$B"
forget_records; new_session; owner finish; says "$ask_abc"; owner '1. Yes 2. Yes 3. Yes'; record "$A" "$B" "$C"
held 'recorded after the yes' "$A"; reason_has 'recorded after the yes' 'code-host ask'
forget_records; new_session; owner finish; says "$ask_abc"; record "$A" "$B" "$C"; owner yes
held 'recorded after the question, before the yes' "$A"
forget_records; new_session; SESSION="$tmp/ra"; says 'Done.'; owner "merge !$A"; record "$A"; says ok; owner thanks; SESSION="$tmp/session"
pass 'a named word before the record' "$A"

# --- The merge line. ---------------------------------------------------------------------------------------------------
setup; owner yes; says ok; owner thanks
decide "cd $tmp/ra && glab mr merge $A"; reason_has 'an unpinned merge' "--sha $(head_of ra)"; reason_has 'an unpinned merge' 'Do not ask the owner'
expect 'an unpinned merge' deny "cd $tmp/ra && glab mr merge $A"
expect 'two merges on one line, one not approved' deny "$(merge_cmd "$A") && $(merge_cmd "$D")"
setup; owner merge; record "$D"
expect 'a variable for the number' deny "cd $tmp/rd && n=$D; glab mr merge \$n --sha $(head_of rd)"
expect 'a substitution for the number' deny "cd $tmp/rd && glab mr merge \$(echo $D) --sha $(head_of rd)"
forget_records; record "$A" "$B" "$C"; record_line "$tmp/rd" feat/rd "$(head_of rd)" ""
expect 'a merge with no linked record' deny "cd $tmp/rd && glab mr merge --sha $(head_of rd)"

# --- A request the question did not name. ------------------------------------------------------------------------------
setup; owner merge; says ok; record "$D"; owner thanks; held 'recorded later' "$D"; pass 'recorded later, an asked one' "$A"
setup; owner merge; record "$D"; held 'beyond the question, latest' "$D"; pass 'beyond the question, an asked one' "$A"

# --- One number in two repositories. ------------------------------------------------------------------------------------
mk_repo one; mk_repo two
both_repos() {
  local r
  forget_records
  for r in one two; do record_line "$tmp/$r" "feat/$r" "$(head_of "$r")" "$(gl_link "$r" "$D")"; done
  new_session
}
of_repo() { expect "$3: repository $1" "$2" "cd $tmp/$1 && glab mr merge $D --sha $(head_of "$1")"; }
both_repos; SESSION="$tmp/one"; says "Can I merge !$D?"; owner merge; SESSION="$tmp/session"
of_repo one '' 'a number asked in one'; of_repo two deny 'a number asked in one'
both_repos; says "Can I merge $(gl_link one "$D")?"; owner "merge !$D"
of_repo one '' 'a number of a linked question'; of_repo two deny 'a number of a linked question'
both_repos; says "Can I merge $(gl_link one "$D") and $(gl_link two "$D")?"; owner yes; says ok; owner "$(gl_link one "$D") is broken"
of_repo one deny 'one link held back'; of_repo two '' 'one link held back'
# The folder the command runs in says which repository, also with the latest "merge".
both_repos; SESSION="$tmp/one"; says "Can I merge !$D?"; owner merge; SESSION="$tmp/session"
expect 'a number merged from its folder' '' "glab mr merge $D --sha $(head_of one)" "$tmp/one"
expect 'a number merged from another folder' deny "glab mr merge $D --sha $(head_of two)" "$tmp/two"
# A number alone means the repository it was asked in.
forget_records; record "$A"; new_session; SESSION="$tmp/rb"; says "Can I merge !$A?"; owner yes; says ok; owner hm; SESSION="$tmp/session"
held 'a number of another repository' "$A"
forget_records; record "$A"; new_session; SESSION="$tmp/ra"; says "Can I merge !$A?"; owner yes; SESSION="$tmp/session"
pass 'a number in its repository' "$A"

# --- A request from a long-lived branch is a release: it takes the typed word. -----------------------------------------
release_of() {   # release_of BRANCH: A's request comes from that branch of ra, asked about
  forget_records; git -C "$tmp/ra" branch -f "$1" HEAD; record_line "$tmp/ra" "$1" "$(head_of ra)" "$LA"; new_session
  says "Can I merge $LA?"
}
for branch in dev staging production release/1; do
  release_of "$branch"; owner yes; held "a yes for a release ($branch)" "$A"
  git -C "$tmp/ra" branch -D -q "$branch"
done
release_of production; owner merge; pass 'a release, the latest merge' "$A"
says ok; owner thanks; held 'a release, a later message' "$A"
release_of production; owner stop; says ok; owner merge; pass 'a release, merge after a stop' "$A"
# A number alone in the question means the repository it was asked in, for a release too.
release_of production; new_session; SESSION="$tmp/ra"; says "Can I merge !$A?"; owner merge; SESSION="$tmp/session"
pass 'a release asked by its number' "$A"
git -C "$tmp/ra" branch -D -q production
forget_records; git -C "$tmp/ra" branch -f dev HEAD; record_line "$tmp/ra" dev "$(head_of ra)" ""; request_record "$tmp/ra" dev "$LA"; new_session
says "Can I merge $LA?"; owner yes; held 'a release linked in the request record only' "$A"
git -C "$tmp/ra" branch -D -q dev
# Landing such a branch is the release too.
land_of_production() {   # land_of_production ROW WANT: the land command, run on the branch itself
  git -C "$tmp/ra" checkout -q production; expect "$1" "$2" "$LAND" "$tmp/ra"; git -C "$tmp/ra" checkout -q feat/ra
}
release_of production; owner yes; says ok; owner thanks; land_of_production 'landing a release, a later message' deny
release_of production; owner merge; land_of_production 'landing a release, the latest merge' ''
git -C "$tmp/ra" branch -D -q production
# A long-lived branch the project names itself.
forget_records; mk_repo qa; git -C "$tmp/qa" branch -f qa HEAD
echo '{"environments": {"dev": {"branch": "qa"}}}' >"$tmp/qa/agent-kit.json"
record_line "$tmp/qa" qa "$(head_of qa)" "$(gl_link qa "$A")"; new_session
says "Can I merge $(gl_link qa "$A")?"; owner yes
expect 'a yes for a release of a branch the project names' deny "cd $tmp/qa && glab mr merge $A --sha $(head_of qa)"

# --- The three requests as three branches of one repository. -----------------------------------------------------------
mk_repo rm
for n in "$A" "$B" "$C"; do
  REPO_OF[n]=rm NAME_OF[n]="m$n"
  git -C "$tmp/rm" checkout -q -b "feat/m$n" main; git -C "$tmp/rm" commit -q --allow-empty -m "work of m$n"
  read_head "m$n" "$tmp/rm" HEAD
done
LA="$(gl_link rm "$A")" LB="$(gl_link rm "$B")" LC="$(gl_link rm "$C")"
ask_abc="Can I merge $LA, $LB and $LC?" ask_ab="Can I merge $LA and $LB?" ask_two="1. Can I merge $LA?${nl}2. Can I merge $LB?"
setup; owner yes; pass 'one repository, yes' "$A" "$B"
setup "$ask_ab"; owner yes; says ok; owner "close #$B"; says ok; owner thanks; held 'one repository, taken back' "$B"; pass 'one repository, the other' "$A"
setup "$ask_ab"; owner merge; says ok; owner 'drop feat/m2'; held 'one repository, a branch taken back' "$B"; pass 'one repository, its sibling' "$A"
setup "$ask_two"; owner '1. yes 2. no'; held 'one repository, a numbered no' "$B"; pass 'one repository, a numbered yes' "$A"
setup "$ask_ab"; owner merge; says ok; new_commit "$A"; record "$A"; owner 'did the tests pass?'; held 'one repository, a new commit' "$A"; pass 'one repository, a new commit, the other' "$B"

finish merge-commits
