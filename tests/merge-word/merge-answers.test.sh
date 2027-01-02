#!/usr/bin/env bash
# An answer that settles more than the merge ("I approve 9cb74e14, second review yes, merge"), through the whole hook: in
# GitLab and GitHub, as the last line of the transcript and with a task notification after it. Also every
# wording the guard itself suggests. More phrases are in phrases/tables.pl, the commit named in merge-named-commit.test.sh.
# The runtime inputs of merge-word (bin/hook-inputs.tsv), since every case here runs the hook whole.
# reads: kit/hooks/merge-word kit/bin/lib.sh kit/bin/gates/reviewed kit/bin/gates/ship-plan kit/bin/gates/spec-approved
# reads: kit/bin/landing/branch-cleanup.sh kit/bin/landing/owner-record.sh kit/bin/landing/removal-setting.sh
# reads: kit/bin/ship/prerequisites kit/bin/ship/prerequisites.sh kit/bin/ship/related-repo kit/bin/stages/feature-docs
# reads: kit/hooks/push-guard/alone.pl kit/hooks/push-guard/guard.sh kit/hooks/push-guard/push-options.pl
# reads: kit/hooks/push-guard/shell-reader.pl kit/hooks/push-guard/tags.sh
# The question and its refusal come from the real code-host.
# reads: kit/bin/host/code-host
source "$(dirname "$0")/../lib/lib.sh"
source "$(dirname "$0")/fixture.sh"
source "$(dirname "$0")/one-request.sh"

readonly TAG=v1.2.3
# The numbers the refusal uses as examples.
readonly EXAMPLE_ONE=6 EXAMPLE_TWO=7

answer_gives() {   # answer_gives WANT TEXT: the answer alone, and with an event after it that is not the owner's
  local after
  for after in '' notice thinks; do
    asked "${QUESTION:-}"; owner "$2"
    [ -z "$after" ] || "$after"
    expect "$REPO, '$2'${after:+, then $after}" "$1" "$MERGE" "$tmp/$REPO"
  done
}

for host in gitlab github; do
  on_host "$host"
  named="${HEAD_SHA:0:NAMED_SHA}"
  for phrase in "I approve $named, second review yes, merge" "I approve $named, merge" 'I approve, second review yes, merge' \
    'second review yes, merge' 'merge, second review yes' 'yes to the second review, merge' "second review for $ITEM: yes, merge" \
    'approve, merge' 'approve and merge' 'I approve it. Merge' "I approve $named, second review for $ITEM: yes, merge"; do
    answer_gives '' "$phrase"
  done
  for phrase in 'I approve, merge later' "approve, but don't merge yet" 'second review no, merge?' 'second review no, merge' \
    'yes to the second review, then merge' 'merge after the second review' 'second review yes' "second review for $OTHER_ITEM: yes, merge" \
    "I approve $named"$'\n'"second review for $OTHER_ITEM: yes, merge" "I approve $OTHER_COMMIT, merge"; do
    answer_gives deny "$phrase"
  done
done

# The message that started this: three questions about one request.
on_host gitlab
QUESTION="1. Do you approve ${HEAD_SHA:0:NAMED_SHA}?${nl}2. Do you want a second review?${nl}3. Can I merge $LINK?"
answer_gives '' "I approve ${HEAD_SHA:0:NAMED_SHA}, second review yes, merge"
answer_gives deny 'second review no, merge'
QUESTION=""

# --- An approval without "merge" answers a merge question, and nothing else. --------------------------------------------
answer_gives '' 'I approve'
answer_gives '' "I approve ${HEAD_SHA:0:NAMED_SHA}"
QUESTION='Shall I continue?'; answer_gives deny "I approve ${HEAD_SHA:0:NAMED_SHA}"; QUESTION=""

# --- The words anywhere but in the owner's typed message. -------------------------------------------------------------
for author in says result relayed subagent headless pasted; do
  asked; "$author" "I approve ${HEAD_SHA:0:NAMED_SHA}, second review yes, merge"
  expect "not the owner ($author)" deny "$MERGE" "$tmp/$REPO"
done

# --- The strict reader of pushes and tags takes none of the new wordings with a commit or a second answer. --------------
for w in "I approve ${HEAD_SHA:0:NAMED_SHA}, merge" 'second review yes, merge' 'merge, second review yes' 'yes to the second review, merge'; do
  new_session; owner "$w"; write_transcript
  # shellcheck source=../../kit/bin/lib.sh
  if (source "$src/kit/bin/lib.sh"; owner_merge_items "$T" >/dev/null); then echo "  the strict reader takes '$w'"; fails=$((fails + 1)); fi
done

# The reader of the landing tools compares no commit, so a message that names one is no approval there.
new_session; owner "I approve ${HEAD_SHA:0:NAMED_SHA}, merge"; write_transcript
if (source "$src/kit/bin/lib.sh"; owner_order_items "$T" >/dev/null); then echo '  the landing tools take a commit they do not compare'; fails=$((fails + 1)); fi

# --- Every wording the guard prints. ------------------------------------------------------------------------------------
# What stands between quotation marks in a refusal or in code-host's text is a wording for the owner, but for the words of
# the owner that the refusal quotes back. A new suggestion is so tested without a change here.
PRINTED=()
wordings() {   # wordings TEXT [OWNER'S WORDS]: adds each new wording of TEXT to PRINTED
  local text="$1" one known w
  [ -z "${2:-}" ] || text="${text//\"$2\"/}"
  while IFS= read -r one; do
    one="${one#\"}"; one="${one%\"}"
    known=""
    for w in ${PRINTED[@]+"${PRINTED[@]}"}; do [ "$w" != "$one" ] || known=1; done
    [ -n "$known" ] || PRINTED+=("$one")
  done < <(grep -o '"[^"]*"' <<<"$text")
}
refused() {   # refused ROW COMMAND OWNER'S WORDS: the hook's refusal as a person reads it, into PRINTED
  decide "$2" "$tmp/$REPO"
  [ "$DECISION" = deny ] || { echo "  $1: not refused"; fails=$((fails + 1)); return; }
  wordings "$(jq -r .hookSpecificOutput.permissionDecisionReason <<<"$OUTPUT")" "$3"
}
for host in gitlab github; do
  on_host "$host"
  for w in 'merge the pair' thanks 'yes, merge both' "I approve $OTHER_COMMIT, merge" "merge !$D" "close #$A"; do
    asked; owner "$w"; refused "refusal of '$w'" "$MERGE" "$w"
  done
  for q in "Can I merge $LINK? Should I delete the branch?" 'Shall I continue?'; do
    asked "$q"; owner yes; refused "refusal of a yes to '$q'" "$MERGE" ''
  done
  asked; owner thanks; refused 'refusal of a landing' "$LAND" thanks
done
on_host gitlab
asked; owner yes; new_commit "$A"; on_host gitlab; refused 'refusal of a new commit' "$MERGE" ''
asked Done.; owner merge; new_commit "$A"; on_host gitlab; refused 'refusal of a commit after the word' "$MERGE" ''

# code-host ask: the question, and what it says of a release.
mkdir -p "$HOME/bin"
cat >"$HOME/bin/glab" <<'FAKE'
#!/usr/bin/env bash
case "${*: -1}" in
  user) echo '{"username": "me"}' ;;
  */discussions*) echo '[]' ;;
  */repository/commits/*) echo '{"committed_date": "2019-01-01T00:00:00Z"}' ;;
  */merge_requests/*) cat "$FAKE_REQUEST" ;;
  *) echo 404 >&2; exit 1 ;;
esac
FAKE
chmod +x "$HOME/bin/glab"
export FAKE_REQUEST="$tmp/request.json"
ask_from() {   # ask_from BRANCH: what `code-host ask` prints when the request comes from BRANCH
  printf '{"web_url":"%s","state":"opened","title":"Change","target_branch":"main","source_branch":"%s","sha":"%s","detailed_merge_status":"mergeable","created_at":"2019-01-01T00:00:00Z"}\n' \
    "$LA" "$1" "$(head_of ra)" >"$FAKE_REQUEST"
  (cd "$tmp/ra" && PATH="$HOME/bin:$PATH" "$src/kit/bin/host/code-host" ask "$A" 2>&1)
}
question="$(ask_from feat/ra)" || { echo "  code-host ask failed: $question"; fails=$((fails + 1)); }
if out="$(ask_from production)"; then echo '  code-host ask passed a release'; fails=$((fails + 1)); fi
wordings "$question"; wordings "$out"
for w in merge yes "merge !$EXAMPLE_ONE"; do
  case " ${PRINTED[*]/#/|} " in *"|$w"*) ;; *) echo "  the guard no longer prints '$w': the wordings were not read"; fails=$((fails + 1)) ;; esac
done

# Each one, as the answer to a question of one request and of two.
for host in gitlab github; do
  on_host "$host"
  for w in "${PRINTED[@]}"; do
    typed="${w//!$EXAMPLE_ONE/!$A}"; typed="${typed//!$EXAMPLE_TWO/!$B}"
    case "$typed" in *both*) asked "Can I merge $LINK and $LB?" ;; *) asked ;; esac
    owner "$typed"; expect "a wording the guard prints, on $host" '' "$MERGE" "$tmp/$REPO"
    notice; expect "a wording the guard prints, on $host, then a notice" '' "$MERGE" "$tmp/$REPO"
  done
done

# A release command names a tag in its wordings, so they are answered for that tag.
git -C "$tmp/rd" checkout -q main; git -C "$tmp/rd" tag "$TAG"; git -C "$tmp/rd" update-ref refs/remotes/origin/main main
REPO=rd PRINTED=()
new_session; owner thanks; refused 'refusal of a release' "glab release create $TAG" thanks
[ "${#PRINTED[@]}" -gt 0 ] || { echo '  the refusal of a release suggests no wording'; fails=$((fails + 1)); }
for w in ${PRINTED[@]+"${PRINTED[@]}"}; do
  new_session; owner "$w"; expect 'a wording for a release' '' "glab release create $TAG" "$tmp/rd"
done

finish merge-answers
