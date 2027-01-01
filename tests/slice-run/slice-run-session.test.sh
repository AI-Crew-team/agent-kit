#!/usr/bin/env bash
# kit/bin/slices/slice-run with sessions as workers (/build with the autoloop off): --ready, --claim, --merge, the finish
# claim, whose claim it is (T3CODE_THREAD_ID, CLAUDE_CODE_SESSION_ID, CODEX_THREAD_ID) and --take-over. The order comes from
# the real build-order. Stubs from tests/slice-run/slice-run-lib.sh.
source "$(dirname "$0")/../lib/lib.sh"
source "$src/tests/slice-run/slice-run-lib.sh"
sr_missing
sr_setup
cd "$tmp" || exit 1   # a git call with an empty folder name must not reach a real repository
unset CLAUDE_CODE_SESSION_ID CODEX_THREAD_ID AGENT_KIT_SESSION_ID AGENT_KIT_LOOP

readonly T3_ONE=thr-one T3_TWO=thr-two T3_THREE=thr-three T3_GONE=thr-gone
readonly CLAUDE_ONE=claude-session-one CLAUDE_TWO=claude-session-two CLAUDE_THREE=claude-session-three
readonly CODEX_ONE=codex-thread-one CODEX_TWO=codex-thread-two
readonly FINISH_LINE=finish FINISH_FILE=finish.json HANDOFF_FILE=playtest-handoff.md
readonly FLAG_TAKE_OVER=--take-over
readonly STATE_CHECKING=checking STATE_STOPPED=stopped RELEASED_KEY=released UNCOMMITTED_FILE=half.txt

# item NAME [ID:BLOCKERS]...: a scene whose order is a build order in planning-handoff.md, with no brief.md yet (the
# session writes it after the claim). The T3 threads of the scene exist, all but T3_GONE.
item() {
  local s id blockers
  scene "$@"
  shift
  [ "$#" -gt 0 ] || set -- ${SL_A}:-
  sr_own "$H"
  rm -f "$H"/*/brief.md
  { printf 'Spec: approved\n\n## Build order\n\n'
    for s in "$@"; do
      id="${s%%:*}" blockers="${s#*:}"
      if [ "$blockers" = - ]; then printf -- '- %s %s slice %s\n' "$id" "$TITLE_MARK" "$id"
      else printf -- '- %s %s slice %s | after %s (needs it)\n' "$id" "$TITLE_MARK" "$id" "$blockers"; fi
    done
  } >"$H/planning-handoff.md"
  mkdir -p "$S/threads"
  for s in "$T3_ONE" "$T3_TWO" "$T3_THREE"; do
    jq -n --arg i "$s" '{threadId: $i, title: $i, status: "running", waitingForInput: false}' >"$S/threads/$s.json"
  done
}
# who T3 CLAUDE CODEX: the ids of the session that makes the next calls; - for none.
who() {
  unset T3CODE_THREAD_ID CLAUDE_CODE_SESSION_ID CODEX_THREAD_ID
  [ "$1" = - ] || export T3CODE_THREAD_ID="$1"
  [ "$2" = - ] || export CLAUDE_CODE_SESSION_ID="$2"
  [ "$3" = - ] || export CODEX_THREAD_ID="$3"
}
one() { who "$T3_ONE" "$CLAUDE_ONE" -; }
two() { who "$T3_TWO" "$CLAUDE_TWO" -; }
three() { who "$T3_THREE" "$CLAUDE_THREE" -; }
claim() { sr "$ITEM" --claim "$@" --mode build --parent "$PARENT" --worktree "$pwt"; }   # claim [ID] [--take-over]
merge() { sr "$ITEM" --merge "$1"; }
ready() { sr "$ITEM" --ready; }
give_back() { sr "$ITEM" --release "$1"; }   # (release is the stub workers' signal in slice-run-lib.sh)
one_line() { [ "$(printf '%s\n%s\n' "$out" "$err" | grep -c .)" = 1 ] || say "want one line, got: $(printf '%s | %s' "$out" "$err" | tr '\n' ';')"; }
# release_refused ID: exit 1 with one line, and the record is as it was.
release_refused() {
  local before after
  before="$(cat "$H/slice-run/$1.json" 2>/dev/null)"
  give_back "$1"; want_rc "$EXIT_FAIL"; one_line
  after="$(cat "$H/slice-run/$1.json" 2>/dev/null)"
  [ "$before" = "$after" ] || say "a refused --release changed the record of $1"
}
set_state() { jq -c --arg s "$2" '.state = $s' "$H/slice-run/$1.json" >"$S/rec" && cp "$S/rec" "$H/slice-run/$1.json"; }   # set_state ID STATE
said() { jq -r ".$1 // empty" <<<"$out" 2>/dev/null; }   # said KEY: a key of the JSON the call printed
has_value() { jq -e --arg v "$2" '[.. | strings] | index($v) != null' "$1" >/dev/null 2>&1; }   # has_value FILE VALUE
want_value() { has_value "$1" "$2" || say "${1##*/} does not hold '$2': $(tr '\n' ' ' <"$1" 2>/dev/null)"; }
want_no_value() { ! has_value "$1" "$2" || say "${1##*/} still holds '$2'"; }
want_line() { grep -qxF -- "$1" <<<"$out" || say "want the line '$1' in: $(printf '%s' "$out" | tr '\n' ';')"; }
want_no_line() { ! grep -q -- "$1" <<<"$out" || say "no line may match '$1' in: $(printf '%s' "$out" | tr '\n' ';')"; }
ready_line() { printf '%s\t%s slice %s' "$1" "$TITLE_MARK" "$1"; }
waits_line() { printf 'waits\t%s\t%s' "$1" "$2"; }
no_record() { [ ! -e "$H/slice-run/$1.json" ] || [ "$(rec "$1" state)" != running ] || say "slice $1 has a running record after a refusal"; }
# commit_in ID FILE CONTENT: a commit in the slice's claimed worktree. CWT holds the worktree of the last claim by take.
commit_in() { sr_own "$CWT"; echo "$3" >"$CWT/$2"; git -C "$CWT" add "$2"; git -C "$CWT" commit -qm "slice $1: $2"; }
# verdict ID VERDICT: what the session leaves in the slice folder after a round: brief, the next review and the result.
verdict() {
  sr_own "$H"
  local d="$H/$1" k=1
  mkdir -p "$d"; printf 'brief of %s\n' "$1" >"$d/brief.md"
  while [ -e "$d/review-$k.md" ]; do k=$((k + 1)); done
  printf 'Review\n\nHead: %s\n\n%s\n' "$(git -C "$CWT" rev-parse HEAD)" "$2" >"$d/review-$k.md"
  printf 'Result: done\nAttempt: %s\nHead: %s\nQuestion: \n' "$(rec "$1" attempt_id)" "$(git -C "$CWT" rev-parse HEAD)" >"$d/result.md"
}
# take ID: claim it and keep its worktree; a claim that gave none ends the scene here.
take() { claim "$1"; CWT="$(said worktree)"; sr_own "$CWT"; want_rc "$EXIT_OK"; }
built() { take "$1"; commit_in "$1" "slice-$1.txt" work; verdict "$1" 'Verdict: merge'; }
parent_tip() { git -C "$repo" rev-parse "$PARENT"; }
parent_clean() { [ -z "$(git -C "$pwt" status --porcelain)" ] || say "the parent worktree is not clean: $(git -C "$pwt" status --porcelain | tr '\n' ' ')"; }
no_launch() { [ "$(starts)" = 0 ] && ! grep -q '^t3 send ' "$S/calls.log" || say "a session's call launched or sent something: $(tr '\n' ';' <"$S/calls.log")"; }
# not_merged ID TIP: the merge was refused and the parent is as it was.
not_merged() {
  [ "$rc" != "$EXIT_OK" ] || say "--merge $1 ended 0"
  never_merged "$1"
  [ "$(parent_tip)" = "$2" ] || say "the parent branch moved"
  parent_clean; no_launch
}

# --- what could start --------------------------------------------------------------------------------------------------------
scene_ready() {
  item ready ${SL_A}:- ${SL_B}:${SL_A} ${SL_C}:-
  one
  ready; want_rc "$EXIT_OK"
  want_line "$(ready_line ${SL_A})"; want_line "$(ready_line ${SL_C})"; want_line "$(waits_line ${SL_B} ${SL_A})"
  want_no_line "^${SL_B}"
  built ${SL_A}
  ready; want_rc "$EXIT_OK"
  want_no_line "^${SL_A}"; want_line "$(ready_line ${SL_C})"; want_line "$(waits_line ${SL_B} ${SL_A})"
  merge ${SL_A}; want_rc "$EXIT_OK"
  ready; want_rc "$EXIT_OK"
  want_line "$(ready_line ${SL_B})"; want_no_line "^waits"; want_no_line "^${SL_A}"
}

# --- the claim ---------------------------------------------------------------------------------------------------------------
scene_first_claim() {
  item first ${SL_A}:- ${SL_B}:${SL_A} ${SL_C}:-
  local tip; tip="$(parent_tip)"
  one
  claim; want_rc "$EXIT_OK"
  jq -e . <<<"$out" >/dev/null 2>&1 || say "--claim printed no JSON: $out"
  [ "$(said slice)" = ${SL_A} ] || say "--claim took '$(said slice)', want the first ready slice ${SL_A}"
  [ "$(said branch)" = "$PARENT--${SL_A}" ] || say "branch '$(said branch)'"
  CWT="$(said worktree)"
  [ -d "$CWT" ] && [ "$(git -C "$CWT" branch --show-current)" = "$PARENT--${SL_A}" ] || say "no worktree on the slice branch"
  [ "$(git -C "$repo" rev-parse --verify --quiet "$(said base)^{commit}")" = "$tip" ] || say "base '$(said base)' is not the parent tip"
  want_state ${SL_A} running; [ "$(rec ${SL_A} runner)" = session ] || say "runner '$(rec ${SL_A} runner)'"
  want_value "$H/slice-run/${SL_A}.json" "$T3_ONE"; want_value "$H/slice-run/${SL_A}.json" "$CLAUDE_ONE"
  want_value "$H/slice-run/run.json" "$PARENT"; want_value "$H/slice-run/run.json" "$pwt"
  two
  claim; want_rc "$EXIT_OK"
  [ "$(said slice)" = ${SL_C} ] || say "the next claim took '$(said slice)', want ${SL_C} (${SL_A} is claimed, ${SL_B} waits)"
  no_launch
}
scene_refused() {
  item refused ${SL_A}:- ${SL_B}:${SL_A} ${SL_C}:- ${SL_D}:- ${SL_E}:-
  one; take ${SL_A}
  two
  claim ${SL_A}; want_rc "$EXIT_FAIL"
  claim ${SL_B}; want_rc "$EXIT_FAIL"; want_in "a waiting slice" ${SL_A} "$out$err"; no_record ${SL_B}
  claim ${SL_C}; want_rc "$EXIT_OK"
  claim ${SL_D}; want_rc "$EXIT_OK"
  claim ${SL_E}; want_rc "$EXIT_FAIL"; no_record ${SL_E}
  [ -n "$out$err" ] || say "the refusal of a fourth slice says nothing"
  [ -z "$(git -C "$repo" branch --list "$PARENT--${SL_E}" "$PARENT--${SL_B}")" ] || say "a refused claim made a branch"
  claim; want_rc "$EXIT_FAIL"; no_record ${SL_E}
  no_launch
}

# --- whose claim it is -------------------------------------------------------------------------------------------------------
# whose NAME want HOLDER(t3 claude codex) CALLER(t3 claude codex): same = the caller gets its claim printed again.
whose() {
  local name="$1" want="$2" wt
  item "$name"
  who "$3" "$4" "$5"; take ${SL_A}; wt="$CWT"
  [ "$3" = - ] || want_value "$H/slice-run/${SL_A}.json" "$3"
  [ "$4" = - ] || want_value "$H/slice-run/${SL_A}.json" "$4"
  [ "$5" = - ] || want_value "$H/slice-run/${SL_A}.json" "$5"
  who "$6" "$7" "$8"; claim ${SL_A}
  if [ "$want" = same ]; then
    want_rc "$EXIT_OK"
    [ "$(said worktree)" = "$wt" ] && [ "$(said branch)" = "$PARENT--${SL_A}" ] || say "its own claim is not printed again: $out"
  else
    want_rc "$EXIT_FAIL"
  fi
}
scene_same_claude() { whose sameclaude same "$T3_ONE" "$CLAUDE_ONE" - "$T3_TWO" "$CLAUDE_ONE" -; }
scene_same_t3() { whose samet3 same "$T3_ONE" "$CLAUDE_ONE" - "$T3_ONE" "$CLAUDE_TWO" -; }
scene_same_codex() { whose samecodex same "$T3_ONE" - "$CODEX_ONE" "$T3_TWO" - "$CODEX_ONE"; }
scene_same_terminal() { whose sameterm same - "$CLAUDE_ONE" - - "$CLAUDE_ONE" -; }
scene_other_terminal() { whose otherterm other - "$CLAUDE_ONE" - - "$CLAUDE_TWO" -; }
scene_other_both() { whose otherboth other "$T3_ONE" "$CLAUDE_ONE" - "$T3_TWO" "$CLAUDE_TWO" -; }
scene_other_codex() { whose othercodex other "$T3_ONE" - "$CODEX_ONE" "$T3_TWO" - "$CODEX_TWO"; }
scene_other_field() { whose otherfield other - - "$CODEX_ONE" - "$CODEX_ONE" -; }
scene_take_over() {
  item takeover
  who "$T3_GONE" "$CLAUDE_ONE" -; take ${SL_A}
  commit_in ${SL_A} half.txt half
  local made; made="$(git -C "$CWT" rev-parse HEAD)"
  two
  claim ${SL_A}; want_rc "$EXIT_FAIL"; want_in "a claim whose session is gone" "$FLAG_TAKE_OVER" "$out$err"
  want_value "$H/slice-run/${SL_A}.json" "$CLAUDE_ONE"
  claim ${SL_A} "$FLAG_TAKE_OVER"; want_rc "$EXIT_OK"
  git -C "$repo" merge-base --is-ancestor "$made" "$(said branch)" 2>/dev/null || say "the taken over branch lost the commit: $out"
  [ -d "$(said worktree)" ] || say "no worktree after the take over"
  want_value "$H/slice-run/${SL_A}.json" "$CLAUDE_TWO"; want_value "$H/slice-run/${SL_A}.json" "$T3_TWO"
  want_no_value "$H/slice-run/${SL_A}.json" "$CLAUDE_ONE"
  who "$T3_THREE" "$CLAUDE_ONE" -
  claim ${SL_A}; want_rc "$EXIT_FAIL"
  no_launch
}

# --- --release: the session that holds a claim gives it back ---------------------------------------------------------------
scene_release() {
  item released ${SL_A}:- ${SL_B}:-
  one; take ${SL_A}
  local claimed wt base made
  claimed="$(jq -S . <<<"$out" 2>/dev/null)" wt="$CWT" base="$(rec ${SL_A} base)"
  commit_in ${SL_A} a.txt work; made="$(git -C "$CWT" rev-parse HEAD)"
  give_back ${SL_A}; want_rc "$EXIT_OK"
  [ "$out" = "released ${SL_A}" ] || say "want 'released ${SL_A}', got: $out$err"
  want_state ${SL_A} ready
  [ "$(rec ${SL_A} branch)" = "$PARENT--${SL_A}" ] && [ "$(rec ${SL_A} base)" = "$base" ] || say "the record lost its branch or base"
  jq -e --arg k "$RELEASED_KEY" 'to_entries | any((.key | contains($k)) and (.value | tostring) != "")' "$H/slice-run/${SL_A}.json" >/dev/null 2>&1 ||
    say "the record has no released mark"
  want_no_value "$H/slice-run/${SL_A}.json" "$T3_ONE"; want_no_value "$H/slice-run/${SL_A}.json" "$CLAUDE_ONE"
  [ -d "$wt" ] && [ "$(git -C "$wt" rev-parse HEAD)" = "$made" ] || say "the worktree or its commit is gone"
  ready; want_line "$(ready_line ${SL_A})"
  two
  claim ${SL_A}; want_rc "$EXIT_OK"
  [ "$(jq -S . <<<"$out" 2>/dev/null)" = "$claimed" ] || say "the next claim prints '$out', want the same as the first: $claimed"
  [ "$(git -C "$repo" rev-parse --verify --quiet "$PARENT--${SL_A}")" = "$made" ] || say "the branch lost the commit"
  want_state ${SL_A} running
  want_value "$H/slice-run/${SL_A}.json" "$T3_TWO"; want_value "$H/slice-run/${SL_A}.json" "$CLAUDE_TWO"
  one
  claim ${SL_A}; want_rc "$EXIT_FAIL"
  no_launch
}
scene_release_frees() {   # a released slice is ready: it frees its place among the three, and a --claim without an id takes it
  item frees ${SL_A}:- ${SL_B}:- ${SL_C}:- ${SL_D}:-
  one; take ${SL_A}
  two; take ${SL_B}; take ${SL_C}
  claim ${SL_D}; want_rc "$EXIT_FAIL"
  one; give_back ${SL_A}; want_rc "$EXIT_OK"
  two; claim ${SL_D}; want_rc "$EXIT_OK"
  give_back ${SL_D}; want_rc "$EXIT_OK"
  three; claim; want_rc "$EXIT_OK"
  [ "$(said slice)" = ${SL_A} ] || say "--claim took '$(said slice)', want the released ${SL_A}"
}
scene_release_refused() {
  item norelease ${SL_A}:- ${SL_B}:${SL_A} ${SL_C}:-
  one; built ${SL_A}
  two
  release_refused ${SL_A}                                   # another session holds it
  one
  release_refused ${SL_C}                                   # not claimed
  release_refused ${SL_B}                                   # not claimed, and waiting
  set_state ${SL_A} "$STATE_CHECKING"; release_refused ${SL_A}
  set_state ${SL_A} "$STATE_STOPPED"; release_refused ${SL_A}
  set_state ${SL_A} running
  merge ${SL_A}; want_rc "$EXIT_OK"
  release_refused ${SL_A}                                   # merged
  take ${SL_C}; give_back ${SL_C}; want_rc "$EXIT_OK"
  release_refused ${SL_C}                                   # released already
}
scene_release_uncommitted() {
  item uncommitted
  one; take ${SL_A}; commit_in ${SL_A} a.txt work
  sr_own "$CWT"
  echo more >>"$CWT/a.txt"
  release_refused ${SL_A}; want_in "a changed file" "$CWT" "$out$err"
  git -C "$CWT" checkout -q -- a.txt
  echo half >"$CWT/$UNCOMMITTED_FILE"
  release_refused ${SL_A}; want_in "a new file" "$CWT" "$out$err"
  [ -f "$CWT/$UNCOMMITTED_FILE" ] || say "a refused --release removed the file"
  rm -f "${CWT:?}/$UNCOMMITTED_FILE"
  give_back ${SL_A}; want_rc "$EXIT_OK"
  want_state ${SL_A} ready
}

# --- --merge -----------------------------------------------------------------------------------------------------------------
scene_merge() {
  item merge ${SL_A}:- ${SL_B}:-
  one; built ${SL_A}
  merge ${SL_A}; want_rc "$EXIT_OK"
  merged_really ${SL_A}; parent_kept; parent_clean; no_launch
  [ "$(git -C "$repo" log -1 --format=%s "$(rec ${SL_A} merge)")" = "merge: slice ${SL_A}" ] || say "merge message"
  [ "$(last_line)" != "$FINISH_LINE" ] || say "a merge that leaves slice ${SL_B} ends with '$FINISH_LINE'"
  [ ! -e "$H/slice-run/$FINISH_FILE" ] || say "$FINISH_FILE before the last slice merged"
  claim ${SL_A}; want_rc "$EXIT_FAIL"
}
scene_merge_refused_review() {
  item review
  one; take ${SL_A}; commit_in ${SL_A} a.txt work; verdict ${SL_A} 'Verdict: fix first'
  local tip; tip="$(parent_tip)"
  merge ${SL_A}; not_merged ${SL_A} "$tip"
  verdict ${SL_A} 'Verdict: merge'
  merge ${SL_A}; want_rc "$EXIT_OK"; merged_really ${SL_A}
}
scene_merge_failed_check() {
  item check
  one; take ${SL_A}; commit_in ${SL_A} broken.txt x; verdict ${SL_A} 'Verdict: merge'
  local tip; tip="$(parent_tip)"
  merge ${SL_A}; not_merged ${SL_A} "$tip"
  [ -n "$out$err" ] || say "the failed check is not reported"
  git -C "$CWT" rm -q broken.txt; git -C "$CWT" commit -qm repair; verdict ${SL_A} 'Verdict: merge'
  merge ${SL_A}; want_rc "$EXIT_OK"; merged_really ${SL_A}; parent_kept
}
scene_merge_conflict() {
  item conflict ${SL_A}:- ${SL_B}:-
  local first second tip
  one; take ${SL_A}; first="$CWT"; commit_in ${SL_A} shared.txt first; verdict ${SL_A} 'Verdict: merge'
  two; take ${SL_B}; second="$CWT"; commit_in ${SL_B} shared.txt second; verdict ${SL_B} 'Verdict: merge'
  CWT="$first"; merge ${SL_A}; want_rc "$EXIT_OK"
  tip="$(parent_tip)"
  merge ${SL_B}; not_merged ${SL_B} "$tip"
  # the session brings the parent into its slice branch, repairs, has it reviewed again and calls --merge again
  CWT="$second"
  git -C "$CWT" merge -q --no-edit "$PARENT" >/dev/null 2>&1
  sr_own "$CWT"
  echo both >"$CWT/shared.txt"; git -C "$CWT" add shared.txt; git -C "$CWT" commit -qm repair
  verdict ${SL_B} 'Verdict: merge'
  merge ${SL_B}; want_rc "$EXIT_OK"; merged_really ${SL_B}; merged_really ${SL_A}; parent_kept; no_launch
}

# --- the finish claim --------------------------------------------------------------------------------------------------------
# finished NAME: two slices, session one merges the first, session two the last.
finished() {
  item "$1" ${SL_A}:- ${SL_B}:-
  one; built ${SL_A}; merge ${SL_A}; want_rc "$EXIT_OK"
  two; built ${SL_B}; merge ${SL_B}; want_rc "$EXIT_OK"
}
want_finish_claim() {   # the call printed the finish claim
  want_rc "$EXIT_OK"
  jq -e '.finish == true' <<<"$out" >/dev/null 2>&1 || say "no finish claim in: $out"
  [ "$(said branch)" = "$PARENT" ] || say "the finish claim's branch '$(said branch)'"
  [ "$(said worktree)" = "$pwt" ] || say "the finish claim's worktree '$(said worktree)'"
}
scene_finish_by_merge() {
  finished bymerge
  local f="$H/slice-run/$FINISH_FILE"
  [ "$(last_line)" = "$FINISH_LINE" ] || say "the last merge ends with '$(last_line)', want '$FINISH_LINE'"
  [ -f "$f" ] || { say "no $FINISH_FILE"; return; }
  want_value "$f" "$T3_TWO"; want_value "$f" "$CLAUDE_TWO"; want_no_value "$f" "$CLAUDE_ONE"
  claim; want_finish_claim
  one
  claim; want_rc "$EXIT_FAIL"
  want_value "$f" "$CLAUDE_TWO"
  claim "$FLAG_TAKE_OVER"; want_finish_claim
  want_value "$f" "$CLAUDE_ONE"; want_no_value "$f" "$CLAUDE_TWO"
  two
  claim; want_rc "$EXIT_FAIL"
}
scene_finish_by_claim() {   # every slice merged and nobody holds the finish (the loop merged them): --claim takes it
  finished byclaim
  rm -f "$H/slice-run/$FINISH_FILE"
  who "$T3_THREE" - "$CODEX_ONE"
  claim; want_finish_claim
  want_value "$H/slice-run/$FINISH_FILE" "$CODEX_ONE"; want_value "$H/slice-run/$FINISH_FILE" "$T3_THREE"
  one
  claim; want_rc "$EXIT_FAIL"
  [ ! -e "$H/$HANDOFF_FILE" ] || say "slice-run wrote $HANDOFF_FILE"
}

scenes ready first_claim refused same_claude same_t3 same_codex same_terminal other_terminal other_both other_codex \
  other_field take_over release release_frees release_refused release_uncommitted merge merge_refused_review merge_failed_check merge_conflict finish_by_merge finish_by_claim

[ "$fails" = 0 ] && echo "slice-run-session: all tests pass"
[ "$fails" -eq 0 ] || exit 1
exit 0
