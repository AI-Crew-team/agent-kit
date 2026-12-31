#!/usr/bin/env bash
# The owner approves once. merge-word (kit/hooks/merge-word/run.sh, grants.sh, asks.pl) against transcripts in the format
# Claude Code writes, with real records of `kit-bin/gates/reviewed`, and `code-host ask` against a fake gh and glab.
# The rows are the acceptance table of the change; each one runs the hook on the merge commands an agent would run.
# The commands are literal text for the hook: nothing is expanded here.
# shellcheck disable=SC2016
source "$(dirname "$0")/../lib/lib.sh"
readonly HOOK="$src/kit/hooks/merge-word/run.sh" PUSH_GUARD="$src/kit/hooks/push-guard/run.sh"
readonly REVIEWED="$src/kit/bin/gates/reviewed" CODE_HOST="$src/kit/bin/host/code-host"
readonly GL_HOST=https://gitlab.example.invalid GH_HOST_URL=https://github.example.invalid
readonly A=1 B=2 C=3 D=4
readonly REAL_ORDER='Merge and run a new thread on sonnet 5.6 to fix problems'
readonly NOW_AND_LATER_ARGS=2 MINUTES=10 OTHER_REQUEST=12 AGENTS=7 TICK_S=0.01 MS_PER_S=1000 CLIENT_VERSION=2 SHORT_SHA=7 REPLAY_MERGES=3
tmp="$(cd "$(mktemp -d)" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME/bin"
export AGENT_KIT_MERGE_WORD_LOG="$tmp/merge-word.jsonl" AGENT_KIT_PUSH_GUARD_LOG="$tmp/push-guard.jsonl" FAKE_HOST="$tmp/host"
unset AGENT_KIT_MERGE_WORD AGENT_KIT_PROJECT AGENT_KIT_SETTINGS T3CODE_HOME CLAUDE_CONFIG_DIR
export T3CODE_HOME="$tmp/no-t3"
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.invalid GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.invalid
export GIT_AUTHOR_DATE=2019-01-01T00:00:00Z GIT_COMMITTER_DATE=2019-01-01T00:00:00Z
nl=$'\n'
SESSION="$tmp/session"; mkdir -p "$SESSION"   # the folder the session runs in: no repository

# --- A fake code host: `gh` and `glab` answer from files and note each merge. --------------------------------------------
mkdir -p "$FAKE_HOST"
cat >"$HOME/bin/glab" <<'EOF'
#!/usr/bin/env bash
if [ "$1 $2" = "mr merge" ]; then echo "$(basename "$PWD") $3" >>"$FAKE_HOST/merged"; exit 0; fi
path="${@: -1}"
case "$path" in
  user) echo '{"username": "me"}' ;;
  */discussions*) echo '[]' ;;
  */repository/commits/*) echo '{"committed_date": "2019-01-01T00:00:00Z"}' ;;
  */merge_requests/*) p="${path#projects/g%2F}"; cat "$FAKE_HOST/${p%%/*}-${p##*/}.json" ;;
  *) echo "404" >&2; exit 1 ;;
esac
EOF
cat >"$HOME/bin/gh" <<'EOF'
#!/usr/bin/env bash
if [ "$1 $2" = "pr merge" ]; then echo "$(basename "$PWD") $3" >>"$FAKE_HOST/merged"; exit 0; fi
for a in "$@"; do case "$a" in number=*) n="${a#number=}" ;; name=*) r="${a#name=}" ;; esac; done
cat "$FAKE_HOST/$r-$n.json"
EOF
chmod +x "$HOME/bin/glab" "$HOME/bin/gh"
export PATH="$HOME/bin:$PATH"

# mk_repo NAME HOSTURL: a clone-like folder whose branch feat/NAME holds one commit.
mk_repo() {
  local dir="$tmp/$1"
  git init -q -b main "$dir"; git -C "$dir" commit -q --allow-empty -m init
  git -C "$dir" remote add origin "$2/g/$1.git"
  git -C "$dir" checkout -q -b "feat/$1"; git -C "$dir" commit -q --allow-empty -m "work of $1"
}
head_of() { git -C "$tmp/$1" rev-parse "feat/$1"; }
gl_link() { printf '%s/g/%s/-/merge_requests/%s' "$GL_HOST" "$1" "$2"; }
# gl_open NAME NUMBER [STATUS]: the merge request of feat/NAME on the fake GitLab.
gl_open() {
  jq -nc --arg u "$(gl_link "$1" "$2")" --arg b "feat/$1" --arg h "$(head_of "$1")" --arg s "${3:-mergeable}" \
    '{web_url: $u, state: "opened", title: ("Change of " + $b), target_branch: "main", source_branch: $b, sha: $h,
      detailed_merge_status: $s, created_at: "2019-01-01T00:00:00Z"}' >"$FAKE_HOST/$1-$2.json"
}
for r in ra rb rc rd; do mk_repo "$r" "$GL_HOST"; done
gl_open ra "$A"; gl_open rb "$B"; gl_open rc "$C"; gl_open rd "$D"
# Each request has its repository and branch; `one_repo` puts A, B and C on three branches of one.
REPO_OF=(- ra rb rc rd) NAME_OF=(- ra rb rc rd)
LA="$(gl_link ra "$A")"; LB="$(gl_link rb "$B")"; LC="$(gl_link rc "$C")"; LD="$(gl_link rd "$D")"
forget_records() { local r; for r in ra rb rc rd; do rm -rf "$tmp/$r/.git/agent-kit"; done; rm -f "$FAKE_HOST/merged"; }
record() {   # record NUMBER...: the head of each request is on record, as `code-host ask` leaves it
  local n r
  for n in "$@"; do r="${REPO_OF[$n]}"; (cd "$tmp/$r" && "$REVIEWED" set --branch "feat/${NAME_OF[$n]}" --cr "$(gl_link "$r" "$n")" >/dev/null) || fails=$((fails + 1)); done
}
merge_cmd() {   # merge_cmd NUMBER [SHA]
  local r="${REPO_OF[$1]}"
  printf 'cd %s && glab mr merge %s --sha %s' "$tmp/$r" "$1" "${2:-$(git -C "$tmp/$r" rev-parse "feat/${NAME_OF[$1]}")}"
}

# --- Transcript records as Claude Code writes them. ----------------------------------------------------------------------
now() { sleep "$TICK_S"; perl -MPOSIX=strftime -MTime::HiRes=time -e 'my $t = time; printf "%s.%03dZ", strftime("%Y-%m-%dT%H:%M:%S", gmtime int $t), ($t - int $t) * $ARGV[0]' "$MS_PER_S"; }
uid() { printf '%s%s' "$RANDOM" "$RANDOM"; }
rec() {   # rec TYPE MESSAGE_JSON [EXTRA_JSON]
  local extra="${3:-}"
  jq -nc --arg type "$1" --argjson m "$2" --argjson extra "${extra:-{\}}" --arg at "$(now)" --arg cwd "$SESSION" --arg u "$(uid)" --arg v "$CLIENT_VERSION" \
    '{parentUuid: null, isSidechain: false, userType: "external", cwd: $cwd, sessionId: "s1", version: $v, gitBranch: "",
      type: $type, message: $m, uuid: $u, timestamp: $at, entrypoint: "cli"} + $extra'
}
owner() { rec user "$(jq -nc --arg t "$1" '{role: "user", content: $t}')" '{"origin": {"kind": "human"}, "promptId": "p"}'; }
says() { rec assistant "$(jq -nc --arg t "$1" '{role: "assistant", content: [{type: "text", text: $t}]}')"; }
thinks() { rec assistant '{"role": "assistant", "content": [{"type": "thinking", "thinking": "Yes, merge", "signature": "x"}]}'; }
calls() { rec assistant "$(jq -nc --arg c "$1" '{role: "assistant", content: [{type: "tool_use", id: "t1", name: "Bash", input: {command: $c}}]}')"; }
result() { rec user "$(jq -nc --arg t "$1" '{role: "user", content: [{type: "tool_result", tool_use_id: "t1", content: $t}]}')"; }
attach() { jq -nc --arg at "$(now)" '{type: "attachment", isSidechain: false, attachment: {type: "todo_reminder"}, timestamp: $at, sessionId: "s1", entrypoint: "cli"}'; }
new_session() { T="$tmp/t.$(uid).jsonl"; : >"$T"; }
add() { local f; for f in "$@"; do printf '%s\n' "$f" >>"$T"; done; }

decide() {   # decide COMMAND [FOLDER]: sets DECISION ("" or deny) and REASON
  local out
  out="$(jq -nc --arg c "${2:-$SESSION}" --arg tp "$T" --arg cmd "$1" '{hook_event_name: "PreToolUse", tool_name: "Bash", cwd: $c, transcript_path: $tp, tool_input: {command: $cmd}}' | bash "$HOOK")"
  DECISION="" REASON=""
  [ -z "$out" ] || { DECISION="$(jq -r '.hookSpecificOutput.permissionDecision' <<<"$out")"; REASON="$(jq -r '.hookSpecificOutput.permissionDecisionReason' <<<"$out")"; }
}
pass() {   # pass ROW NUMBER...
  local row="$1" n; shift
  for n in "$@"; do decide "$(merge_cmd "$n")"; [ -z "$DECISION" ] || { echo "  $row: request $n was refused: $REASON"; fails=$((fails + 1)); }; done
}
held() {   # held ROW NUMBER...
  local row="$1" n; shift
  for n in "$@"; do decide "$(merge_cmd "$n")"; [ "$DECISION" = deny ] || { echo "  $row: request $n was NOT refused"; fails=$((fails + 1)); }; done
}
reason_has() { case "$REASON" in *"$2"*) ;; *) echo "  $1: the deny lacks '$2': $REASON"; fails=$((fails + 1)) ;; esac; }

# The question of the setup: the three heads recorded, then asked.
ask_abc="The three requests are ready.${nl}${nl}- $LA${nl}- $LB${nl}- $LC${nl}${nl}Can I merge $LA, $LB and $LC?"
setup() {   # setup [QUESTION]
  forget_records; record "$A" "$B" "$C"; new_session
  add "$(owner 'finish the three changes')" "$(calls 'ls')" "$(result ok)" "$(thinks)" "$(says "${1:-$ask_abc}")" "$(attach)"
}
three="1. Should I delete the old notes?${nl}2. Can I merge $LA, $LB and $LC?${nl}3. Should I open an issue for the mute?"

# --- Rows 1 to 7: one answer in normal words approves all three. ---------------------------------------------------------
setup; add "$(owner yes)"; pass row1 "$A" "$B" "$C"
setup "$three"; add "$(owner '1. Yes 2. Yes 3. Yes')"; pass row2 "$A" "$B" "$C"
setup; add "$(owner "1. Yes${nl}2. Yes${nl}3. Yes")"; pass row2-inline "$A" "$B" "$C"
setup "$three"; add "$(owner '1. Yes 2. No 3. Yes')"; held row3 "$A" "$B" "$C"
setup; add "$(owner 'yes to all')"; pass row4 "$A" "$B" "$C"
setup "$three"; add "$(owner 'yes to all')"; pass row4-numbered "$A" "$B" "$C"
setup; add "$(owner merge)"; pass row5 "$A" "$B" "$C"
setup; add "$(owner "$REAL_ORDER")"; pass row6 "$A" "$B" "$C"
for w in 'Merge, then remove the mute' 'ok merge it and continue' 'yes, merge them' 'Yes. Then start a new thread.' 'yes, go ahead' 'sure, merge all'; do
  setup; add "$(owner "$w")"; pass "row7 ($w)" "$A" "$B" "$C"
done

# --- Rows 8, 9: a later question or complaint leaves the approval, and approves nothing by itself. -----------------------
for w in "Why I have to type merge many times, that's annoying, we need to fix this problem" \
  'Give the thread clear instructions on what should be done including this last case, we must fix this while merge flow' \
  'How does the merge work?' 'what is left to do after this?'; do
  for first in yes merge; do
    setup; add "$(owner "$first")" "$(says 'Merging now.')" "$(owner "$w")" "$(says 'Because of the hook.')"
    pass "row8/9 ($first, then $w)" "$A" "$B" "$C"
  done
  setup; add "$(owner "$w")"; held "row8/9 alone ($w)" "$A" "$B" "$C"
done

# --- Row 10: stop, wait, no. ---------------------------------------------------------------------------------------------
for w in stop wait "don't merge yet" no 'No, not these.' 'hold off' 'cancel that' 'actually, wait' 'should we merge them?' 'are you sure?' \
  'merge when CI is green' "I don't want these merged" 'do not'; do
  for first in yes merge; do
    setup; add "$(owner "$first")" "$(says ok)" "$(owner "$w")"; held "row10 ($first, then $w)" "$A" "$B" "$C"
    # A later message about something else does not bring it back.
    add "$(says ok)" "$(owner 'and the docs?')"; held "row10 ($first, $w, then a question)" "$A" "$B" "$C"
  done
done
setup; add "$(owner yes)" "$(says ok)" "$(rec user '{"role": "user", "content": [{"type": "text", "text": "[Request interrupted by user]"}]}')" "$(owner 'what happened?')"
held 'row10 (interrupt)' "$A"
setup; add "$(owner yes)" "$(rec assistant '{"role": "assistant", "content": [{"type": "tool_use", "id": "q1", "name": "AskUserQuestion", "input": {}}]}')" \
  "$(rec user '{"role": "user", "content": [{"type": "tool_result", "tool_use_id": "q1", "content": "User has answered your questions: \"Merge now?\"=\"No, wait\". Continue."}]}')" "$(owner 'and the docs?')"
held 'row10 (picked answer)' "$A"
# A later "no" to a merge question takes out what it names.
setup; add "$(owner yes)" "$(says "1. Can I merge $LB?${nl}2. Can I delete the branch?")" "$(owner '1. no 2. yes')" "$(says ok)" "$(owner 'thanks')"
held 'row10 (numbered no)' "$B"; pass 'row10 (numbered no, the others)' "$A" "$C"

# --- Row 11: a new commit needs a new approval, for that request only. ---------------------------------------------------
setup; add "$(owner merge)" "$(says ok)" "$(owner 'did the tests pass?')"
old_b="$(head_of rb)"; git -C "$tmp/rb" commit -q --allow-empty -m 'more work'
pass row11 "$A" "$C"; held row11 "$B"; reason_has row11 'code-host ask'
record "$B"; held 'row11 recorded again' "$B"
git -C "$tmp/rb" reset -q --hard "$old_b"

# --- Row 12: "merge A" approves A only. ----------------------------------------------------------------------------------
for w in "merge !$A" "merge PR $A" "merge $LA"; do
  setup; add "$(owner "$w")"; pass "row12 ($w)" "$A"; held "row12 ($w)" "$B" "$C"
  add "$(says ok)" "$(owner 'thanks')"; pass "row12 later ($w)" "$A"; held "row12 later ($w)" "$B" "$C"
done

# --- Row 13: "merge" before the record; the commits are older than the word. ---------------------------------------------
forget_records; new_session; add "$(owner 'finish')" "$(says "$ask_abc")" "$(owner merge)"
decide "$(merge_cmd "$A")"; [ "$DECISION" = deny ] || { echo '  row13: not refused without a record'; fails=$((fails + 1)); }
reason_has row13 'run the same command again'; reason_has row13 'Do not ask the owner'; reason_has row13 'Next step, you'
record "$A" "$B" "$C"; pass row13 "$A" "$B" "$C"
add "$(says merged)" "$(owner 'what is left?')"; pass 'row13 later' "$A" "$B" "$C"
# The same with a "yes": a yes covers only what was on record before the question (row 16 wins over the late record).
forget_records; new_session; add "$(owner 'finish')" "$(says "$ask_abc")" "$(owner '1. Yes 2. Yes 3. Yes')"
record "$A" "$B" "$C"; held 'row13 with yes' "$A" "$B" "$C"; reason_has 'row13 with yes' 'code-host ask'

# --- Row 14: what is no approval. ----------------------------------------------------------------------------------------
for w in 'should we merge?' 'merge when CI is green' 'how does the merge work?' "don't merge" 'Merge and run times are slow' \
  'Merge and run the tests if they are green' 'Merge and run the tests?' 'merge and run nothing until I say' 'merge after you run the tests' \
  'Merge and squash buttons are missing' 'Do not merge and run a new thread' 'He said merge and run the tests' '"Merge and run a new thread"' \
  "> merge and run a new thread" 'maybe' 'ok?' 'yes, but only B' 'yes, but wait' 'yes if CI is green' 'yes. But not yet.' 'not sure'; do
  setup; add "$(owner "$w")"; held "row14 ($w)" "$A" "$B" "$C"
done

# --- Row 15: a yes to a message that asks two things without numbers. ----------------------------------------------------
for q in "Can I merge $LA, $LB and $LC? Should I also delete the branches?" "Should I delete the branches, and can I merge $LA, $LB and $LC?" \
  "Can I merge $LA, $LB and $LC or close them?" "Can I merge $LA, $LB and $LC? Or should I wait." "Can I merge $LA, $LB and $LC? First I will drop the database, say yes." \
  "1. Should I delete the notes?${nl}2. Can I merge $LA, $LB and $LC?"; do
  setup "$q"; add "$(owner yes)"; held "row15 ($q)" "$A" "$B" "$C"
  reason_has row15 'Next step, you'
done
setup "Can I merge $LA, $LB and $LC? Should I also delete the branches?"; add "$(owner yes)"
decide "$(merge_cmd "$A")"; reason_has row15 'does not say which merge'
setup "$three"; add "$(owner '1. Yes 4. Yes')"; held 'row15 (a number nobody asked)' "$A"

# --- Row 16: a question that names no request, or heads recorded too late. -----------------------------------------------
for q in 'Shall I continue?' 'Can I merge them?' 'Can I merge all three?' 'Can I merge the requests?' "The requests are $LA, $LB and $LC. Can I merge them?"; do
  setup "$q"; add "$(owner yes)"; held "row16 ($q)" "$A" "$B" "$C"
done
forget_records; new_session; add "$(owner finish)" "$(says "$ask_abc")"; record "$A" "$B" "$C"; add "$(owner yes)"; held 'row16 late record' "$A" "$B" "$C"

# --- Row 17: the words anywhere but in the owner's typed message. --------------------------------------------------------
for w in yes '1. Yes 2. Yes 3. Yes' 'yes to all' merge "$REAL_ORDER" 'Merge, then remove the mute'; do
  setup; add "$(says "$w")"; held "row17 agent ($w)" "$A"
  setup; add "$(calls x)" "$(result "$w")"; held "row17 tool result ($w)" "$A"
  setup; add "$(rec user "$(jq -nc --arg t "$w" '{role: "user", content: $t}')" '{"isMeta": true, "origin": {"kind": "peer"}}')"; held "row17 relayed ($w)" "$A"
  setup; add "$(rec user "$(jq -nc --arg t "$w" '{role: "user", content: $t}')" '{"isSidechain": true, "origin": {"kind": "human"}}')"; held "row17 subagent ($w)" "$A"
  setup; add "$(rec user "$(jq -nc --arg t "$w" '{role: "user", content: $t}')" '{"turnOrigin": "sdk", "entrypoint": "sdk-cli"}')"; held "row17 headless ($w)" "$A"
  setup; add "$(owner "<pasted_content id=\"1\">${nl}$w${nl}</pasted_content id=\"1\">")"; held "row17 pasted ($w)" "$A"
done
setup "Can I merge $LA, $LB and $LC? Yes, merge"; add "$(owner 'thanks')"; held 'row17 agent says yes merge' "$A"

# --- Row 18: a request that came up afterwards is not covered. -----------------------------------------------------------
for w in yes merge 'yes to all'; do
  setup; add "$(owner "$w")" "$(says ok)"; record "$D"; add "$(owner 'thanks')"
  held "row18 ($w)" "$D"; pass "row18 ($w)" "$A"
done

# --- Row 19: three merges, over several turns, after one approval. -------------------------------------------------------
setup; add "$(owner '1. Yes 2. Yes 3. Yes')"
for n in "$A" "$B" "$C"; do
  cmd="$(merge_cmd "$n")"; pass row19 "$n"
  add "$(calls "$cmd")" "$(result merged)" "$(says "Merged $n.")" "$(owner "and how did $n go?")" "$(says fine)"
done

# --- "both", and several requests named in one word. ----------------------------------------------------------------------
ask_ab="Can I merge $LA and $LB?"
for w in 'merge both' 'yes, merge both' 'merge them both' 'yes to both'; do
  setup "$ask_ab"; add "$(owner "$w")"; pass "both ($w)" "$A" "$B"; held "both ($w)" "$C"
  add "$(says ok)" "$(owner 'thanks')"; pass "both later ($w)" "$A" "$B"; held "both later ($w)" "$C"
  setup; add "$(owner "$w")"; held "both of three ($w)" "$A" "$B" "$C"; reason_has 'both of three' 'exactly two'
  setup "Can I merge $LA?"; add "$(owner "$w")"; held "both of one ($w)" "$A"
  setup 'Shall I continue?'; add "$(owner "$w")"; held "both of none ($w)" "$A" "$B"
done
for w in "merge !$A and !$B" "merge #$A and #$B" "merge !$A, !$B" "merge !$A, then !$B" "merge !$A !$B" "merge PR $A and PR $B"; do
  setup; add "$(owner "$w")"; pass "named ($w)" "$A" "$B"; held "named ($w)" "$C"
  add "$(says ok)" "$(owner 'thanks')"; pass "named later ($w)" "$A" "$B"; held "named later ($w)" "$C"
done
for w in "don't merge both" 'should I merge both?'; do
  setup "$ask_ab"; add "$(owner "$w")"; held "not both ($w)" "$A" "$B" "$C"
done
setup; add "$(owner 'merge the pair')"; held 'unread words' "$A"
reason_has 'unread words' '"merge the pair"'; reason_has 'unread words' 'Wordings it reads'

# --- A later message. A clear stop ends every approval, one that names a request ends that one, everything else keeps it. ---
kept_after() { setup "$ask_ab"; add "$(owner "$1")" "$(says 'Done.')" "$(owner "$2")" "$(says ok)" "$(owner thanks)"; }
for first in yes merge; do
  for w in stop wait 'hold on' 'hold off' 'hang on' 'pause please' 'cancel that' 'abort' 'revert it' 'undo that' no "don't merge" 'not yet' 'not now' \
    'never mind' 'I changed my mind' "let's not" 'merge later' 'merge after CI' 'merge when I say' 'how about we wait?' 'how about we stop here?' \
    'what if we hold these for now?' 'should we merge?' 'are you sure?' 'stop the process' 'стоп' 'не треба' 'зачекай' \
    "let's wait" 'let us wait' 'lets wait' 'better wait' "I'd rather wait" 'can we wait?' 'shall we wait?' "let's hold" "let's stop here" "let's pause" \
    'I want you to stop' 'guys stop' "I'd hold off" 'need to wait' "let's do it later" "let's merge tomorrow" 'please leave them open' 'keep them open' \
    'do nothing for now' 'wait until Monday' 'please wait for CI' 'stop the merge' 'stop all merging' 'stop what you are doing' 'guys, stop and wait' \
    'hold on I need to check something' 'hang on I want to look at it first' 'wait let me look' 'wait something is off' 'stop this is wrong' \
    'stop you are breaking things' "wait $MINUTES minutes" 'wait one hour' 'wait a few minutes' 'wait a while' 'stop…' 'wait…' '**stop**' 'stop 🛑' \
    'wait — something is off' 'stop both' 'hold both' 'hold them back' 'stop doing that' 'stop working on it' 'stop guys' 'hold up' 'stop at once' \
    "let's cancel this" "let's abort" 'I want to cancel this' 'ok, no' 'sorry, no' "don't do it" "don't go ahead" "don't continue" \
    "let's revert it" "let's undo that"; do
    kept_after "$first" "$w"; held "clear stop ($first, $w)" "$A" "$B"
  done
  for w in "#$B later" "close #$B" "reject #$B" "close $B" "reject $B" "not $B" "remove $B" "postpone $B" "redo $B please" "I want to review $B myself" \
    "$B is broken" "there is a bug in $B, fix it" "I found a problem with !$B" "$B fails for me" "let's discuss $B" "we'll do $B tomorrow" "$LB looks odd" \
    "MR$B looks odd" "PR$B is not what I wanted" "$B no" "why don't you close $B?" "merge request $B has a bug" "merge $B broke login" "ship $B fails for me" \
    'feat/rb is not ready' 'drop feat/rb'; do
    kept_after "$first" "$w"; held "names one ($first, $w)" "$B"; pass "names one, the other stays ($first, $w)" "$A"
  done
  for w in "merge only #$A" "just merge #$A" "just #$A" "only $LA"; do
    kept_after "$first" "$w"; held "picks ($first, $w)" "$B"
  done
  for w in 'can you look at this?' 'please fix the failing tests' 'tests are red' 'I found a problem' 'something is off' 'the second one has a bug' \
    'someone else has to approve' 'ok, continue with it' 'open it in the browser' 'check the alerts first' 'just curious, how long did the tests take?' \
    'use gpt-5 for the review' 'start a thread on sonnet-5 to look at the alerts' 'let me check the alerts' 'keep it simple' 'I am not sure what that means' \
    'give me a second opinion on the docs' 'leave it running' 'ignore that warning' \
    "why didn't $B pass?" "isn't $B green yet?" "is $B not green yet?" 'merge feat/rb' 'just merge' 'just merge them' 'just do it' 'I already approved this' \
    "why can't you merge?" 'why are you not merging?' 'close it' "that's wrong" 'later' 'update the readme too' 'skip the old notes' 'and the docs?' \
    "did $B pass?" "why isn't $B merged?" "and how did $B go?" 'how is it going?' 'did feat/rb pass?' "merge #$C"; do
    kept_after "$first" "$w"; pass "kept ($first, $w)" "$A" "$B"
  done
done

# A pick written after the number still leaves the others out.
for first in yes merge; do
  for w in "$A only" "#$A only" "!$A only" "PR $A only" "merge $A only" "just the $A" "only the $A" "$A alone" "just $A alone" "alone $A" "the $A only"; do
    kept_after "$first" "$w"; held "picks ($first, $w)" "$B"
  done
done

# --- After a general stop, an order that says "merge" approves the last question's requests again. --------------------------
for first in yes merge; do
  for stop in wait stop 'hold on'; do
    for again in merge 'ok, merge now' 'go ahead and merge' 'merge them'; do
      setup "$ask_ab"; add "$(owner "$first")" "$(says ok)" "$(owner "$stop")" "$(says 'Stopped.')" "$(owner "$again")"
      pass "again ($first, $stop, $again)" "$A" "$B"; held "again, not asked ($first, $stop, $again)" "$C"
    done
  done
done
for w in yes ok 'go ahead'; do
  setup "$ask_ab"; add "$(owner yes)" "$(says ok)" "$(owner wait)" "$(says 'Waiting.')" "$(owner "$w")"; held "a bare $w after a stop" "$A" "$B"
  add "$(says "Can I merge $LA and $LB?")" "$(owner "$w")"; pass "asked again, $w" "$A" "$B"
done
setup "$ask_ab"; add "$(owner yes)" "$(says ok)" "$(owner "close $B")" "$(says ok)" "$(owner wait)" "$(says 'Waiting.')" "$(owner merge)"
pass 'by name stays out, the other returns' "$A"; held 'by name stays out' "$B"
setup "$ask_ab"; add "$(owner yes)" "$(says ok)" "$(owner "merge only !$A")" "$(says ok)" "$(owner merge)"; held 'a pick is by name' "$B"
setup "$ask_ab"; add "$(owner yes)" "$(says ok)" "$(owner wait)"; old_a="$(head_of ra)"; git -C "$tmp/ra" commit -q --allow-empty -m 'more work'; record "$A"
add "$(says 'Waiting.')" "$(owner merge)"; held 'a commit after the question' "$A"; pass 'a commit after the question, the other' "$B"
git -C "$tmp/ra" reset -q --hard "$old_a"

# --- Four rules: a stop word or a picking word cancels, the whole message approves or nothing does, a new "merge" lasts. --
# cancels ROW MESSAGE: after "yes" and after "merge", as the latest message and followed by thanks, nothing stays approved.
cancels() {
  local first
  for first in yes merge; do
    setup "$ask_ab"; add "$(owner "$first")" "$(says 'Done.')" "$(owner "$2")"; held "$1 ($first, $2)" "$A" "$B"
    add "$(says ok)" "$(owner thanks)"; held "$1 ($first, $2, then thanks)" "$A" "$B"
  done
}
# Rule 1: any stop word, whatever it is about.
readonly TICKED='`stop`'
readonly NO_WAIT=$'don\x27t wait for me'
for w in 'stop the merge job' 'is it possible to stop the merge?' 'stop the dev server' 'why did it stop?' "$NO_WAIT" 'the build stopped' \
  'add a stop button' "hold $B" 'what stops it?' 'stopping now' 'wait' 'it waits' 'we waited' 'waiting' 'hold' 'it holds' 'holding' 'held it back' 'pause' \
  'it pauses' 'paused' 'pausing' 'halt' 'it halts' 'halted' 'halting' 'hang on' 'hangs on' 'hanging on' 'hung on' 'cancel' 'it cancels' 'cancelled' 'canceled' \
  'cancelling' 'canceling' 'cancellation' 'abort' 'it aborts' 'aborted' 'aborting' 'revert' 'it reverts' 'reverted' 'reverting' 'undo' 'undoes' 'undid' 'undone' \
  'undoing' 'roll back' 'rolls back' 'rolled back' 'rolling back' 'rollback' 'withdraw' 'withdraws' 'withdrew' 'withdrawn' 'withdrawing' 'revoke' 'revokes' \
  'revoked' 'revoking' 'retract' 'retracts' 'retracted' 'retracting' 'rescind' 'rescinds' 'rescinded' 'rescinding' 'never mind' 'nevermind' 'nvm' 'not yet' \
  'not now' 'scratch that' 'scratched that' 'forget it' 'forgetting it' 'call it off' 'called it off' 'take it back' 'took it back' 'taking that back' \
  'second thoughts' 'on second thought' 'changed my mind' 'changing my mind' 'STOP' '**stop**' '_stop_' '~~stop~~' '(stop)' "$TICKED" 'stop!!!' 'stop…' '🛑stop' 'stop🛑' \
  'stop-the-line' 'the/stop/page'; do
  cancels 'stop word' "$w"
done
for w in 'can you stop the dev server?' 'stop the dev server please' 'cancel the old thread' 'what is on hold?' 'hold the door label' 'how long did it wait?' \
  'Why did the hook stop the merge before?'; do
  cancels 'stop word about something else' "$w"
done
# Rule 2: a picking word beside a number or a link, in any order and with any prefix.
for w in "only PR #$B" "merge just PR #$B" "only $B" "only #$B" "only !$B" "only PR $B" "only MR !$B" "just the $B" "only $LB" "$B only" "#$B alone" \
  "PR #$B and nothing else, just that" "all except $B" "except PR #$B" "everything but not !$B" "merge only #$B" "just merge #$B" \
  "just use $AGENTS agents for it" "I only have $MINUTES minutes, be quick"; do
  cancels 'picks' "$w"
done
# Rule 3: the whole message is read, or it approves nothing.
for c in if unless when once after before until till while whether 'as soon as' 'as long as' provided providing assuming given pending 'subject to' \
  depending 'on condition' 'in case' first later maybe perhaps but except only 'waiting for'; do
  w="merge. Then run the tests $c it is green"
  setup "$ask_ab"; add "$(owner "$w")"; held "condition in the further order ($c)" "$A" "$B"
done
for w in "merge !$A. Then push it to main pending my approval" "merge !$A. Then push it to main provided CI passes" "merge !$A. Then push it to main" \
  "merge. Then push it to main if CI is green" 'merge. Then run the tests and merge the rest' "merge. Then run $AGENTS tests" 'merge. Then release the thing' \
  'merge. Then run the tests. Then start a new thread.' 'merge and run the app shows a blank screen' 'merge the fix for the login' 'merge is broken' \
  'ship it to develop' "$LA merge it for me someday"; do
  setup "$ask_ab"; add "$(owner "$w")"; held "not in the forms ($w)" "$A" "$B"
done
for w in yes 'yes please' 'go ahead' merge 'merge it' 'merge them' 'merge both' 'merge all' 'yes, merge all of them' 'thanks, all green, merge' \
  "merge #$A and #$B" "merge !$A, !$B" "merge $LA and $LB" "Yes. Merge !$A first, then !$B." 'merge. After the merge, run /release.' "$REAL_ORDER" \
  'Merge and run a new thread on sonnet to fix problems' 'merge 👍'; do
  setup "$ask_ab"; add "$(owner "$w")"; pass "in the forms ($w)" "$A" "$B"
done
for w in "merge !$A and !$B. Don't merge !$C" "merge #$A and #$B. Don't merge #$C" "merge #$A and #$B. Do not merge $C"; do
  setup; add "$(owner "$w")"; pass "a plain refusal beside a named order ($w)" "$A" "$B"; held "the refused one ($w)" "$C"
done
setup "$ask_ab"; add "$(owner "merge !$A. Don't merge !$A")"; held 'the order and the refusal name one' "$A" "$B"
# The last rule: "merge" after a stop lasts, like any other approval.
after_stop() { setup "$ask_ab"; add "$(owner yes)" "$(says ok)" "$(owner "$1")" "$(says 'Waiting.')" "$(owner merge)" "$(says ok)"; }
for stop in wait 'stop the dev server' no; do
  after_stop "$stop"; pass "merge after a stop ($stop)" "$A" "$B"
  for w in thanks 'tests are red' "what's the status?" 'fix the docs too' "did $B pass?"; do
    after_stop "$stop"; add "$(owner "$w")"; pass "merge after a stop lasts ($stop, $w)" "$A" "$B"
    add "$(says ok)" "$(owner thanks)"; pass "merge after a stop lasts ($stop, $w, thanks)" "$A" "$B"
  done
  for w in stop "only #$B" "don't merge it"; do
    after_stop "$stop"; add "$(owner "$w")" "$(says ok)" "$(owner thanks)"; held "cancelled again ($stop, $w)" "$A" "$B"
  done
  after_stop "$stop"; add "$(owner "close #$B")" "$(says ok)" "$(owner thanks)"; held "taken back by name ($stop)" "$B"; pass "the other one ($stop)" "$A"
done
setup; add "$(owner yes)" "$(says ok)" "$(owner "close #$B")" "$(says ok)" "$(owner wait)" "$(says ok)" "$(owner merge)" "$(says ok)" "$(owner thanks)"
pass 'merge after a stop covers the question' "$A" "$C"; held 'but not the one taken back, nor one outside it' "$B" "$D"
after_stop wait; git -C "$tmp/ra" commit -q --allow-empty -m 'new work after the question'; record "$A"; add "$(owner thanks)"
held 'a new commit after the question' "$A"; pass 'the unchanged one' "$B"
git -C "$tmp/ra" reset -q --hard 'HEAD~1'

# --- What the owner typed is read whole by every cancel check, and one record holds what is refused. ----------------------
# after_yes MESSAGE [NEXT]: "yes" to the question about A and B, then MESSAGE, then NEXT when given.
after_yes() {
  setup "$ask_ab"; add "$(owner yes)" "$(says 'Done.')" "$(owner "$1")"
  [ -z "${2:-}" ] || add "$(says ok)" "$(owner "$2")"
}
readonly DONT=$'don\x27t'
for w in '> stop' "$DONT **proceed**" 'scratching that' 'No need to proceed' 'merge both tomorrow' 'no problem' '- hold' '8) wait'; do
  cancels 'the whole message' "$w"
  after_yes "$w" merge; pass "and merge takes it again ($w)" "$A" "$B"
done
after_yes "$B. Only this one"; held 'a pick after a number and a stop' "$A" "$B"
after_yes "$B. Only this one" thanks; held 'a pick after a number and a stop, then thanks' "$A" "$B"
after_yes "$B. Only this one" merge; held 'a pick, then merge' "$A" "$B"
for next in '' thanks merge; do
  after_yes "$B. close it" "$next"; held "a leading number names a request ($next)" "$B"; pass "the other one ($next)" "$A"
done
for w in 'merge. run tests on hold' 'merge. run tests on Friday'; do
  setup "$ask_ab"; add "$(owner "$w")"; held "a free word after on ($w)" "$A" "$B"
done
setup "$ask_ab"; add "$(owner "> stop${nl}merge")"; held 'a quoted line beside the order is not left out' "$A" "$B"

# The table: every way to refuse x the next message x what may merge of A, B (asked about) and C (never asked about).
ask_two="1. Can I merge $LA?${nl}2. Can I merge $LB?"
# row REFUSAL NEXT ALLOWED...: ALLOWED merge, the other ones of A, B and C do not.
row() {
  local refusal="$1" next="$2" n; shift 2
  if [ "$refusal" = numbered ]; then setup "$ask_two"; add "$(owner '1. yes 2. no')"
  else setup "$ask_ab"; add "$(owner yes)" "$(says ok)" "$(owner "$refusal")"; fi
  add "$(says ok)" "$(owner "$next")"
  for n in "$A" "$B" "$C"; do
    case " $* " in *" $n "*) pass "table ($refusal, $next)" "$n" ;; *) held "table ($refusal, $next)" "$n" ;; esac
  done
}
# refusal                     merge         yes           merge B       thanks
while IFS='|' read -r refusal on_merge on_yes on_named on_thanks; do
  # shellcheck disable=SC2086  # a list of request numbers
  { row "$refusal" merge $on_merge; row "$refusal" yes $on_yes; row "$refusal" "merge #$B" $on_named; row "$refusal" thanks $on_thanks; }
done <<EOF
$B is broken|$A|$A|$A $B|$A
numbered|$A|$A|$A $B|$A
$DONT merge $B|$A||$B|
close $B|$A|$A|$A $B|$A
merge only $A|||$B|
wait|$A $B||$B|
hold $A and $B|$A $B||$B|
EOF
for w in "merge $A. $DONT merge $B" "stop. $DONT merge $B"; do
  after_yes "$w" merge; held "refused in words, then merge ($w)" "$B" "$C"; pass "the other one ($w)" "$A"
done

# --- A negated sentence or a delivery beside a named order is read whole. --------------------------------------------------
for w in "merge !$A. Don't merge it before #$OTHER_REQUEST is in" "merge !$A. Do not merge before $MINUTES am" \
  "merge !$A. Don't ship it until #$OTHER_REQUEST is fixed" "merge !$A and !$B. Don't merge anything before #$OTHER_REQUEST" \
  "merge !$A. Then push it to main when CI is green" "merge !$A. Don't merge !$B until Monday"; do
  setup 'Both are ready.'; add "$(owner "$w")"; held "a condition beside the order ($w)" "$A" "$B"
  setup "$ask_ab"; add "$(owner "$w")"; held "a condition beside the order, asked ($w)" "$A" "$B"
done
for w in "merge !$A. Don't merge !$B" "merge !$A. Do not merge #$B or #$C."; do
  setup 'Both are ready.'; add "$(owner "$w")"; pass "a plain refusal beside the order ($w)" "$A"; held "a plain refusal beside the order ($w)" "$B"
done

# "1. yes" to one question that names two requests could mean the first only.
setup "$ask_ab"; add "$(owner '1. yes')"; held 'one number, two requests' "$A" "$B"

# What one message holds back wins over what the same message approves.
for first in yes merge; do
  for w in "Also close $B" "Then close $B" "Thanks, $B is broken" "also postpone $B" "Then rework $B and tell me" "Also $B has a bug" "Also close #$B"; do
    setup "$ask_ab"; add "$(owner "$first. $w")"; held "same message ($first. $w)" "$B"
    add "$(says ok)" "$(owner thanks)"; held "same message, later ($first. $w)" "$B"
  done
  setup "$ask_ab"; add "$(owner "$first. Also close $B")"; held "same message, the other ($first)" "$A"
  setup "$ask_ab"; add "$(owner "$first. Then tests are red")"; held "same message, none named ($first)" "$A" "$B"
done
# "merge <number>" followed by anything but the end or a further order is no order.
for w in "merge request $B has a bug" "merge $B broke login" "ship $B fails for me"; do
  for first in yes merge; do
    kept_word() { setup "$ask_ab"; add "$(owner "$first")" "$(says 'Done.')" "$(owner "$1")" "$(says ok)" "$(owner thanks)"; }
    kept_word "$w"; held "not an order ($first, $w)" "$B"; pass "not an order, the other ($first, $w)" "$A"
  done
done
# A numbered "wait" to a question that names no request still holds the merge back.
ask_notes="1. Should I tidy the notes?${nl}2. Should I continue with the merges?"
for first in yes merge; do
  for w in "1. $first 2. wait" '1. no 2. no' '1. wait 2. hold' "1. $first 2. no"; do
    setup "$ask_ab"; add "$(owner "$first")" "$(says "$ask_notes")" "$(owner "$w")" "$(says ok)" "$(owner thanks)"
    held "numbered hold ($first, $w)" "$A" "$B"
  done
  setup "$ask_ab"; add "$(owner "$first")" "$(says "$ask_notes")" "$(owner '1. no 2. yes')" "$(says ok)" "$(owner thanks)"
  pass "numbered no to something else ($first)" "$A" "$B"
done
# A question the owner sees only inside a code block is no question.
fence='```'
for first in yes merge; do
  setup "\`$fence${nl}$fence${nl}1. Can I merge $LA?${nl}\`$fence${nl}$fence"; add "$(owner "$first")" "$(says ok)" "$(owner thanks)"
  held "hidden in a fence ($first)" "$A"
done

# --- One reader of what a message approves, for its latest reading and the kept one. ----------------------------------------
now_and_later() {   # now_and_later ROW CHECK NUMBER...: as the latest message, and again after "thanks"
  local row="$1" check="$2"; shift "$NOW_AND_LATER_ARGS"
  "$check" "$row" "$@"; add "$(says ok)" "$(owner thanks)"; "$check" "$row, later" "$@"
}
for w in 'merge. Hang on' 'merge. One sec' 'merge. nvm' 'merge. I changed my mind' "merge. Let's not" 'merge. Revert it' 'merge. Skip the login fix' \
  'merge. Keep the login fix open' 'merge. The login fix is not ready' 'merge. Let me check the login fix' 'merge. But not the login fix' \
  'Merge and run the tests. Hang on' "merge !$A and !$B. Only $A" "merge !$B. Hang on"; do
  setup "$ask_ab"; add "$(owner "$w")"; now_and_later "unread rest ($w)" held "$A" "$B"
done
setup "$ask_ab"; add "$(owner 'merge. Hang on')"; decide "$(merge_cmd "$A")"; reason_has 'unread rest is quoted' 'merge. Hang on'
# No sentence of the approving message takes one request out: it is read as harmless, or the whole message approves nothing.
for first in 'yes.' 'merge.'; do
  for w in "Also close $B" "Then close $B" "$B is broken" "Skip $B" "Wait $MINUTES minutes" 'Wait 5 minutes' 'Wait until 18:00' 'Not before 17:00' 'Give me 5 minutes' \
    "After $OTHER_REQUEST is merged" "Once $OTHER_REQUEST is in" "Hold until PR $OTHER_REQUEST is in" 'Skip the login fix, it has 3 bugs' "Stop, $B is broken" "Hang on, $B is broken" \
    "Don't merge until $B is fixed" 'When it is done, merge it' 'Once it is finished, merge it' 'When it is through, go ahead' 'If it fails, merge it' \
    'Fix the other branch' 'Then fix the other branch' "Don't touch the other branch" 'Close the other item' 'Do the other review' 'Add a hold' 'After the merge, merge it' 'After the merge, go ahead' 'After merging, tell me' 'After the merge, tell me and go ahead' \
    "Then close <$LB>" "<$LB> is broken"; do
    setup "$ask_ab"; add "$(owner "$first $w")"; now_and_later "approves nothing ($first $w)" held "$A" "$B"
  done
done
setup "$ask_ab"; add "$(owner "merge !$A and !$B. $B is broken")"; now_and_later 'approves nothing, named' held "$A" "$B"
setup "$ask_ab"; add "$(owner "yes. Wait $MINUTES minutes")"; decide "$(merge_cmd "$A")"; reason_has 'an unread yes is quoted' "yes. Wait $MINUTES minutes"
# A further order to merge names what it covers.
for w in "Yes. Merge !$A and !$B." "ok. Merge !$A first, then !$B" "yes. Also merge !$B and !$A"; do
  setup "$ask_ab"; add "$(owner "$w")"; now_and_later "a further order ($w)" pass "$A" "$B"
done
for w in "Yes. Merge !$A." "merge. $A"; do
  setup "$ask_ab"; add "$(owner "$w")"; now_and_later "a further order names one ($w)" pass "$A"; held "a further order leaves one ($w)" "$B"
done
setup "$ask_ab"; add "$(owner "Yes. Merge !$A and !$D.")"; held 'a further order beyond the question' "$A" "$B" "$D"
# The same words with no question before them.
for w in "merge !$A and !$B" "merge !$B and !$A"; do
  setup 'Both are ready.'; add "$(owner "$w")"; pass "two named, no question ($w)" "$A" "$B"
done
for w in "merge. <$LB> is broken" "merge. Then close <$LB>"; do
  setup "Ready: $LA and $LB. Can I merge them?"; add "$(owner "$w")"; held "a link in the rest ($w)" "$A" "$B"
done
# A request taken back returns when a question asks for it again or the owner names it; a mention of its link is no question.
for w in "close $B" 'drop feat/rb' "only $A"; do
  setup "$ask_ab"; add "$(owner yes)" "$(says ok)" "$(owner "$w")" "$(says "Done with $LB. The docs change is next.")" "$(owner merge)"
  held "a bare word after '$w'" "$B"
  add "$(says "Can I merge $LB?")" "$(owner yes)"; pass "asked again after '$w'" "$B"
done
for w in 'yes, and continue' 'yes, go' 'merge all of them' 'Merge and then close the old thread' 'merge. Thanks' 'Yes. Merge it.' \
  'yes. Then start a new thread.' 'yes. After the merge, run /release.' 'merge. After the merge, run /release.' 'merge. After the merge run /release' \
  'yes. After the merge, tell me.' 'yes. All green, thanks.' 'merge. All green!'; do
  setup "$ask_ab"; add "$(owner "$w")"; now_and_later "read rest ($w)" pass "$A" "$B"
done

# --- A release whose branch has a project's own name, or is linked in the request record only. -------------------------------
forget_records; mk_repo qa "$GL_HOST"; gl_open qa "$A"; echo '{"environments": {"dev": {"branch": "qa"}}}' >"$tmp/qa/agent-kit.json"
git -C "$tmp/qa" branch -f qa HEAD; (cd "$tmp/qa" && "$REVIEWED" set --branch qa --cr "$(gl_link qa "$A")" >/dev/null); new_session
add "$(says "Can I merge $(gl_link qa "$A")?")" "$(owner yes)"
decide "cd $tmp/qa && glab mr merge $A --sha $(head_of qa)"; [ "$DECISION" = deny ] || { echo '  a yes opened a release of a branch the project names'; fails=$((fails + 1)); }
forget_records; git -C "$tmp/ra" branch -f dev HEAD; (cd "$tmp/ra" && "$REVIEWED" set --branch dev >/dev/null)
mkdir -p "$tmp/ra/.git/agent-kit/requests"; jq -nc --arg c "$LA" '{cr: $c}' >"$tmp/ra/.git/agent-kit/requests/dev.json"; new_session
add "$(says "Can I merge $LA?")" "$(owner yes)"; held 'a release linked in the request record only' "$A"
git -C "$tmp/ra" branch -D -q dev

# --- Later messages that name the request or hold everything back. ----------------------------------------------------------
for w in "MR$B looks odd" "PR$B is not what I wanted" "$B no" "why don't you close $B?"; do
  kept_after yes "$w"; add "$(says ok)" "$(owner thanks)"; held "names it ($w)" "$B"
done
first_item=1 second_item="$((first_item + 1))"
for w in "$first_item) yes $second_item) no" "$first_item yes $second_item no" "$first_item - yes, $second_item - later"; do
  setup "$ask_ab"; add "$(owner yes)" "$(says "$first_item) the login fix${nl}$second_item) the docs")" "$(owner "$w")" "$(says ok)" "$(owner thanks)"; held "a numbered no ($w)" "$A" "$B"
done
for w in 'how about we wait?' 'how about we stop here?' 'what if we hold these for now?' 'stop the process'; do
  kept_after yes "$w"; add "$(says ok)" "$(owner thanks)"; held "holds all ($w)" "$A" "$B"
done
for w in 'just merge' 'just merge them' 'just do it' 'I already approved this' "why can't you merge?" 'why are you not merging?'; do
  setup "$ask_ab"; add "$(owner merge)" "$(says 'The hook refused.')" "$(owner "$w")" "$(says ok)" "$(owner 'and the docs?')"; pass "repeats it ($w)" "$A" "$B"
done

# --- A bare word after a message the hook cannot read as a question. --------------------------------------------------------
for q in "Can I merge these two: $LA and $LB?" "Can I merge the login fix ($LA) and the docs ($LB)?" "Can I merge [!$A]($LA) and [!$B]($LB)?" \
  "Ready: $LA and $LB. Can I merge them?"; do
  setup "$q"; add "$(owner merge)"; held "unnamed by an odd question ($q)" "$C"; pass "named by it ($q)" "$A" "$B"
done

# --- Only the record is at fault. -------------------------------------------------------------------------------------------
forget_records; new_session; SESSION="$tmp/ra"; add "$(says 'Done.')" "$(owner "merge !$A")"; record "$A"; add "$(says ok)" "$(owner thanks)"; SESSION="$tmp/session"; pass 'a named word before the record' "$A"

# --- One number in two repositories. ----------------------------------------------------------------------------------------
forget_records; mk_repo one "$GL_HOST"; mk_repo two "$GL_HOST"; gl_open one "$D"; gl_open two "$D"
both_repos() { for r in one two; do (cd "$tmp/$r" && "$REVIEWED" set --branch "feat/$r" --cr "$(gl_link "$r" "$D")" >/dev/null); done; new_session; }
of_repo() {   # of_repo REPO WANT ROW
  decide "cd $tmp/$1 && glab mr merge $D --sha $(head_of "$1")"
  [ "$DECISION" = "$2" ] || { echo "  $3: repository $1 gave '$DECISION', want '$2'"; fails=$((fails + 1)); }
}
both_repos; SESSION="$tmp/one"; add "$(says "Can I merge !$D?")" "$(owner merge)"; SESSION="$tmp/session"; of_repo one '' 'number asked in one'; of_repo two deny 'number asked in one'
both_repos; add "$(says "Can I merge $(gl_link one "$D")?")" "$(owner "merge !$D")"; of_repo one '' 'number of a linked question'; of_repo two deny 'number of a linked question'
both_repos; add "$(says "Can I merge $(gl_link one "$D") and $(gl_link two "$D")?")" "$(owner yes)" "$(says ok)" "$(owner "$(gl_link one "$D") is broken")"
of_repo one deny 'one link held back'; of_repo two '' 'one link held back'
# A question with two numbers, answered "merge" from a folder of neither repository.
forget_records; record "$A"; new_session; SESSION="$tmp/ra"; add "$(says "Can I merge !$A and !$B?")" "$(owner merge)"; SESSION="$tmp/session"; pass 'two numbers' "$A"

# --- An indented fence does not close a code block. -------------------------------------------------------------------------
setup "$fence${nl}    $fence${nl}1. Can I merge $LA?${nl}    $fence${nl}$fence"; add "$(owner yes)"; held 'an indented fence' "$A"

# The expectations are what the reader of commit 1ed0da0, before the wider order reader, gives for the same messages.
strict() {   # strict MESSAGE: what the reader of pushes and tags makes of it
  local file="$tmp/strict.jsonl"
  owner "$1" >"$file"; (source "$src/kit/bin/lib.sh"; owner_merge_items "$file" >/dev/null 2>&1) && echo yes || echo no
}
for w in "merge of this" 'merge all of them' "merge $A $B" "merge #$A and #$B"; do
  [ "$(strict "$w")" = no ] || { echo "  the strict reader takes '$w'"; fails=$((fails + 1)); }
done
for w in merge 'merge it now' "merge #$A" 'merge. After the merge, run /release.' 'yes, merge them' 'merge. Hang on tight'; do
  [ "$(strict "$w")" = yes ] || { echo "  the strict reader refuses '$w'"; fails=$((fails + 1)); }
done

# --- What the owner reads must be what the hook reads. -------------------------------------------------------------------
for q in "Shall I tidy up, yes or no. <!-- ${nl}Can I merge $LA?" "Say yes to tidy up.${nl}<!-- x -->${nl}Can I merge $LA?" \
  "Can I merge [!$A]($LB)?" "Can I merge [!$A](https://other.example.invalid/x)?" "[tidy up](https://x.invalid \"Can I merge $LA?\")" \
  "Can I merge the login fix $LA, [ ]($LD) and $LB?" "Can I merge $LA, []($LD) and $LB?" "Can I merge [$LA]($LD)?" "Can I merge [$A]($LD)?" \
  "Can I merge [merge request $A]($LD)?" "Can I merge [!$D]($LD)?" "Can I merge [the login fix]($LD)?" \
  "Can I merge ~~$LA~~ $LB?" "> Can I merge $LA?" "\`Can I merge $LA?\`" "\`\`\`${nl}Can I merge $LA?${nl}\`\`\`" \
  "[x]: https://x.invalid \"y\"${nl}Can I merge $LA?" "Can I merge $LA? Then I delete everything."; do
  setup "$q"; add "$(owner yes)"; held "attack ($q)" "$A" "$B" "$D"
done
setup "Can I merge [$LA]($LA)?"; add "$(owner yes)"; pass 'a link that shows its address' "$A"; held 'a link that shows its address' "$B"
# The owner typed before the question was there (a queued message).
forget_records; record "$A"; new_session; early="$(owner yes)"; add "$(says "Can I merge $LA?")" "$early"; held 'typed before the question' "$A"
# Something stood between the question and the answer.
for between in "$(result x)" "$(calls ls)" "$(rec user '{"role": "user", "content": "a child finished"}' '{"isMeta": true, "origin": {"kind": "peer"}}')" \
  "$(owner 'one moment, what changed')" '{"type": "attachment", "attachment": {"type": "queued_command", "prompt": "x"}, "entrypoint": "cli"}'; do
  setup; add "$between" "$(owner yes)"; held "between ($between)" "$A"
done
# A number names a request of the repository the question was asked in, not of another one.
forget_records; record "$A" "$B"; new_session; SESSION="$tmp/rb" ; add "$(says "Can I merge !$A?")" "$(owner yes)" "$(says ok)" "$(owner hm)"; SESSION="$tmp/session"
held 'a number of another repository' "$A"
forget_records; record "$A"; new_session; SESSION="$tmp/ra"; add "$(says "Can I merge !$A?")" "$(owner yes)"; SESSION="$tmp/session"; pass 'a number in its repository' "$A"
# An unpinned merge keeps the approval: the deny gives the command, and asks for no new word.
setup; add "$(owner yes)" "$(says ok)" "$(owner thanks)"
decide "cd $tmp/ra && glab mr merge $A"; reason_has unpinned "--sha $(head_of ra)"; reason_has unpinned 'Do not ask the owner'
# The merge line may hold more, as long as each merge is one the owner approved.
decide "$(merge_cmd "$A") && $(merge_cmd "$D")"; [ "$DECISION" = deny ] || { echo '  an unapproved second merge got through'; fails=$((fails + 1)); }

# A list markdown counts differently from its source.
setup "1. Should I delete the notes?${nl}3. Can I merge $LA, $LB and $LC?${nl}2. Should I open an issue?"; add "$(owner '1. No 2. No 3. Yes')"; held 'renumbered list' "$A" "$B" "$C"
for w in 'hang on' "Actually, don't." "hmm, don't" "Let's not." 'I changed my mind'; do
  setup; add "$(owner merge)" "$(says ok)" "$(owner "$w")" "$(says ok)" "$(owner thanks)"; held "revoked ($w)" "$A" "$B" "$C"
done
for w in "Why haven't you merged yet?" "why didn't the merge run?" ; do
  setup; add "$(owner merge)" "$(says ok)" "$(owner "$w")"; pass "kept ($w)" "$A" "$B" "$C"
done
for w in 'Merge and push the button twice, it crashes' 'Merge and close the dialog: both lose my text' 'merge and run the app shows a blank screen' \
  'Merge and fix it are the two buttons I want'; do
  setup; add "$(owner "$w")"; held "description ($w)" "$A"
done
for w in 'Yes. Skip rb.' 'Yes. Leave B out.' 'yes! Keep the login fix open though.' 'yes. Then leave B out'; do
  setup; add "$(owner "$w")"; held "partial yes ($w)" "$B"
done
# A request the question did not name, while the bare word is still the latest message.
for w in merge 'yes, merge them'; do
  setup; add "$(owner "$w")"; record "$D"; held "beyond the question ($w)" "$D"; pass "beyond the question ($w)" "$A"
done
# A commit made after a kept word, recorded: neither the tool nor the host's command takes it.
setup; add "$(owner merge)" "$(says ok)"; old_a="$(head_of ra)"
GIT_COMMITTER_DATE="$(date -u -v+1d +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || date -u -d '+1 day' +%Y-%m-%dT%H:%M:%SZ)" git -C "$tmp/ra" commit -q --allow-empty -m unapproved
record "$A"; add "$(owner 'how is it going?')"
decide "kit-bin/landing/auto-land --now $A" "$tmp/ra"; [ "$DECISION" = deny ] || { echo '  kept word: auto-land took an unapproved commit'; fails=$((fails + 1)); }
git -C "$tmp/ra" reset -q --hard "$old_a"
# A release request comes from a long-lived branch: no kept approval and no "yes" opens it.
forget_records; git -C "$tmp/ra" branch -f dev HEAD; (cd "$tmp/ra" && "$REVIEWED" set --branch dev --cr "$LA" >/dev/null); new_session
add "$(says "Can I merge $LA?")" "$(owner yes)"; held 'a yes for a release' "$A"
git -C "$tmp/ra" branch -D -q dev

# A later word that leaves one out takes the approval back.
for w in "skip $LB for now" "not $LB" 'leave feat/rb out' 'drop feat/rb' "feat/rb isn't ready yet" 'feat/rb needs more work' 'stop the agent' 'stop this thread'; do
  setup; add "$(owner merge)" "$(says ok)" "$(owner "$w")"; held "left out ($w)" "$B"
done
# Descriptions that start like an order.
for w in 'Merge and run the app gives a white screen' 'Merge and open the page, nothing loads' 'Merge and close the dialog do the same thing'; do
  setup 'Done.'; add "$(owner "$w")"; held "description ($w)" "$A"
done
# A merge the hook cannot tie to a request is beyond what the question named.
setup; add "$(owner merge)"; record "$D"; h="$(head_of rd)"
for cmd in "cd $tmp/rd && n=$D; glab mr merge \$n --sha $h" "cd $tmp/rd && glab mr merge \$(echo $D) --sha $h"; do
  decide "$cmd"; [ "$DECISION" = deny ] || { echo "  beyond, unnamed: $cmd got through"; fails=$((fails + 1)); }
done
forget_records; record "$A" "$B" "$C"; (cd "$tmp/rd" && "$REVIEWED" set --branch feat/rd >/dev/null)
decide "cd $tmp/rd && glab mr merge --sha $h"; [ "$DECISION" = deny ] || { echo '  beyond: a merge with no linked record got through'; fails=$((fails + 1)); }
# A release from any of the release branches takes the typed word.
for branch in staging production release/1; do
  forget_records; git -C "$tmp/ra" branch -f "$branch" HEAD; (cd "$tmp/ra" && "$REVIEWED" set --branch "$branch" --cr "$LA" >/dev/null); new_session
  add "$(says "Can I merge $LA?")" "$(owner yes)"; held "a yes for a release ($branch)" "$A"
  git -C "$tmp/ra" branch -D -q "$branch"
done

# --- The latest agent message that names requests bounds a bare "merge". ------------------------------------------------
notice() { rec user '{"role": "user", "content": "<task-notification>done</task-notification>"}' '{"origin": {"kind": "task-notification"}}'; }
# said_merge ROW FIRST MESSAGE...: the owner's messages after the agent's FIRST, with and without an agent "ok" between
# them. Only A merges, as the latest message and again after "thanks".
said_merge() {
  local row="$1" first="$2" between w; shift "$NOW_AND_LATER_ARGS"
  for between in ok ''; do
    setup "$first"
    for w in "$@"; do add "$(owner "$w")"; [ -z "$between" ] || [ "$w" = merge ] || add "$(says "$between")"; done
    pass "$row ($between)" "$A"; held "$row ($between)" "$B" "$C"
    add "$(says ok)" "$(owner thanks)"; pass "$row ($between), later" "$A"; held "$row ($between), later" "$B" "$C"
  done
}
# owner_said FIRST MESSAGE...: the same messages in one session, with an agent "ok" between them when BETWEEN is set.
owner_said() {
  local first="$1" w n=0; shift
  setup "$first"
  for w in "$@"; do [ "$n" = 0 ] || [ -z "$BETWEEN" ] || add "$(says "$BETWEEN")"; add "$(owner "$w")"; n=1; done
}
# new_commit NUMBER: a commit after the question, on record.
new_commit() {
  local dir="$tmp/${REPO_OF[$1]}"
  git -C "$dir" checkout -q "feat/${NAME_OF[$1]}"; old_head="$(git -C "$dir" rev-parse HEAD)"
  GIT_COMMITTER_DATE="$(now)" git -C "$dir" commit -q --allow-empty -m 'after the question'
  record "$1"
}
old_commit() { git -C "$tmp/${REPO_OF[$1]}" reset -q --hard "$old_head"; }

bound_rows() {
  local later w first
  said_merge 'asked in other words' "Can I merge these two: $LA and $LB?" "$DONT merge $B" merge
  said_merge 'told what to type' "Playtest passed for $LA and $LB. Type \"merge #$A\" or \"merge #$B\"." "close $B" merge
  for later in "$(notice)${nl}$(says 'The background check passed.')" "$(says 'Nothing else changed.')"; do
    setup "$ask_ab"; add "$later" "$(owner merge)"; now_and_later 'names none, look further back' pass "$A" "$B"; held 'not the unasked one' "$C"
  done
  setup "Both are ready: $LA and $LB."; add "$(owner merge)"; now_and_later 'named without a question' pass "$A" "$B"; held 'named without a question, unasked' "$C"
  setup 'Done.'; add "$(owner merge)"; pass 'no message names a request' "$A" "$B" "$C"
  setup "Playtest passed for $LA."; add "$(owner yes)"; held 'a yes without a question' "$A"
  setup "Look at issue $OTHER_REQUEST and item $MINUTES."; add "$(owner merge)"; pass 'an issue number is no request' "$A" "$B" "$C"

  # A turned-down answer that is not read whole cancels, and a bare "merge" restores nothing.
  for BETWEEN in ok ''; do
    for w in '1. yes 2. no, it is broken' '1. yes 2. close it' "Yes to $A, no to $B"; do
      owner_said "$ask_two" "$w" merge; now_and_later "half read ($w, $BETWEEN)" held "$A" "$B"
    done
    owner_said "Which of these are ready?${nl}$ask_two" '1. yes 2. no' merge; now_and_later "a list under a question ($BETWEEN)" held "$B"
    owner_said "$ask_two" '1. yes 2. no, it is broken' "merge #$B"; pass "named afterwards ($BETWEEN)" "$B"
  done
  setup "$ask_two"; add "$(owner '1. yes 2. no, it is broken')" "$(says "$ask_ab")" "$(owner merge)"; now_and_later 'asked again' pass "$A" "$B"

  # "merge" covers what the naming message asked about, at the commits of its time.
  for first in merge yes; do
    setup "$ask_ab"; [ "$first" = merge ] || add "$(owner "$first")" "$(says ok)"
    new_commit "$A"; add "$(owner merge)"; now_and_later "a commit after the question ($first)" held "$A"; pass "the unchanged one ($first)" "$B"
    old_commit "$A"
  done

  # A named order lasts like any other approval.
  for BETWEEN in ok ''; do
    owner_said "$ask_ab" yes "close #$B" "merge #$B"; add "$(says ok)" "$(owner thanks)"; pass "a named order lasts ($BETWEEN)" "$A" "$B"
    owner_said "$ask_two" '1. yes 2. no, it is broken' "merge #$A and #$B"
    now_and_later "a named order after a half read answer ($BETWEEN)" pass "$A" "$B"; held "nothing unasked ($BETWEEN)" "$C"
  done
}

# set_links: the links and questions of the setup that is in force.
set_links() {
  LA="$(gl_link "${REPO_OF[$A]}" "$A")"; LB="$(gl_link "${REPO_OF[$B]}" "$B")"; LC="$(gl_link "${REPO_OF[$C]}" "$C")"
  ask_abc="The three requests are ready.${nl}${nl}- $LA${nl}- $LB${nl}- $LC${nl}${nl}Can I merge $LA, $LB and $LC?"
  ask_ab="Can I merge $LA and $LB?"
  ask_two="1. Can I merge $LA?${nl}2. Can I merge $LB?"
}
bound_rows

# The same rows with A, B and C as three branches of one repository.
mk_repo rm "$GL_HOST"
for n in "$A" "$B" "$C"; do
  REPO_OF[n]=rm NAME_OF[n]="m$n"
  git -C "$tmp/rm" checkout -q -b "feat/m$n" main; git -C "$tmp/rm" commit -q --allow-empty -m "work of m$n"
  jq -nc --arg u "$(gl_link rm "$n")" --arg b "feat/m$n" --arg h "$(git -C "$tmp/rm" rev-parse HEAD)" \
    '{web_url: $u, state: "opened", title: ("Change of " + $b), target_branch: "main", source_branch: $b, sha: $h,
      detailed_merge_status: "mergeable", created_at: "2019-01-01T00:00:00Z"}' >"$FAKE_HOST/rm-$n.json"
done
set_links; bound_rows
REPO_OF=(- ra rb rc rd) NAME_OF=(- ra rb rc rd)
set_links

# --- A landing whose line moves to another branch or folder is refused. -------------------------------------------------
git -C "$tmp/rb" branch -q feat/other
setup "$ask_ab"; add "$(owner merge)"
decide 'kit-bin/landing/catch-up main' "$tmp/rb"; [ -z "$DECISION" ] || { echo "  landing the approved branch: $REASON"; fails=$((fails + 1)); }
decide 'git checkout -q feat/other && kit-bin/landing/catch-up main' "$tmp/rb"
[ "$DECISION" = deny ] || { echo '  a branch change in the landing line got through'; fails=$((fails + 1)); }
git -C "$tmp/rb" branch -q -D feat/other

# --- More stop forms. ----------------------------------------------------------------------------------------------------
for w in 'roll it back' 'roll that back' 'take them back' 'call them off' 'scratch it' 'forget that' 'changed our minds' withhold \
  suspend freeze withdrawal retraction cancelation 'not just yet' 'not right now' 'not today' 'hang tight' 'let us not' \
  'skip the merge' 'But no' 'thanks, no'; do
  cancels 'split stop forms' "$w"
done

# --- A number counts in the repository it was asked in. ------------------------------------------------------------------
SESSION="$tmp/ra"
setup "Can I merge !$A?"; add "$(owner yes)"; now_and_later 'asked in its repository' pass "$A"
setup "Can I merge !$B?"; add "$(owner yes)"; now_and_later 'the number of another repository' held "$B"
SESSION="$tmp/session"
for w in yes merge; do
  setup "Can I merge !$A?"; add "$(owner "$w")"; now_and_later "asked outside a repository ($w)" held "$A"; reason_has 'outside a repository' 'with the request'
done

# --- A report of a finished step may stand before an approval. -----------------------------------------------------------
for w in "merged !$D, go ahead, merge" 'merged, merge' 'done, merge' "I merged !$D. merge" 'I merged it, yes' \
  "merged #$D and #$OTHER_REQUEST. go ahead" $'I\x27ve already deployed them and merge'; do
  setup; add "$(owner "$w")"; now_and_later "a report first ($w)" pass "$A" "$B" "$C"
done
# A request in the report is finished: this message does not approve it.
for w in "merged !$B, merge" "merged !$B, yes" "I merged !$B. merge"; do
  setup; add "$(owner "$w")"; now_and_later "the reported one ($w)" held "$B"; pass "the others ($w)" "$A" "$C"
done
for w in "merged !$D" 'done' 'will merge' $'I\x27ll merge it, go ahead' 'merged?' 'not merged, merge' "merged !$D but it broke, merge" \
  'almost done, merge' 'merged the login fix, merge' 'done, done, merge'; do
  setup; add "$(owner "$w")"; now_and_later "no approval ($w)" held "$A" "$B" "$C"
done
setup; add "$(owner yes)" "$(says ok)" "$(owner "merged !$B")" "$(says ok)" "$(owner thanks)"; held 'a report alone takes its own' "$B"; pass 'a report alone, the others' "$A" "$C"

# --- A release still takes the latest "merge" after a stop. --------------------------------------------------------------
forget_records; git -C "$tmp/ra" branch -f production HEAD; (cd "$tmp/ra" && "$REVIEWED" set --branch production --cr "$LA" >/dev/null)
new_session; add "$(says "Can I merge $LA?")" "$(owner merge)"; pass 'a release, the latest merge' "$A"
new_session; add "$(says "Can I merge $LA?")" "$(owner stop)" "$(says ok)" "$(owner merge)"; pass 'a release, merge after a stop' "$A"
add "$(says ok)" "$(owner thanks)"; held 'a release, a later message' "$A"
git -C "$tmp/ra" branch -D -q production

# --- `code-host ask`: records, checks and prints the question; the hook reads its own output. ----------------------------
ask_all() { (cd "$SESSION" && "$CODE_HOST" ask --dir "$tmp/ra" "$A" --dir "$tmp/rb" "$B" --dir "$tmp/rc" "$C" 2>&1); }
forget_records
question="$(ask_all)" || { echo "  code-host ask failed: $question"; fails=$((fails + 1)); }
for part in "Can I merge $LA, $LB and $LC?" "$LA at $(head_of ra | cut -c1-"$SHORT_SHA"): Change of feat/ra"; do contains 'ask output' "$part" "$question"; done
[ "$(tail -n 1 <<<"$question")" = "Can I merge $LA, $LB and $LC?" ] || { echo "  the question is not the last line: $question"; fails=$((fails + 1)); }
# The real sequence: one question, three yeses, a second record, a question from the owner, then the merges.
new_session; add "$(owner finish)" "$(says "$question")" "$(owner '1. Yes 2. Yes 3. Yes')"; record "$A" "$B" "$C"
add "$(says 'Recorded.')" "$(owner 'Why did the hook ask me so often before?')" "$(says 'It read only the word merge.')"
for n in "$A" "$B" "$C"; do
  cmd="$(merge_cmd "$n")"; decide "$cmd"
  if [ -z "$DECISION" ]; then bash -c "$cmd"; else echo "  replay: refused: $REASON"; fails=$((fails + 1)); fi
  add "$(calls "$cmd")" "$(result merged)" "$(says "Merged $n.")"
done
[ "$(wc -l <"$FAKE_HOST/merged" | tr -d ' ')" = "$REPLAY_MERGES" ] || { echo '  replay: not three merges on the fake host'; fails=$((fails + 1)); }
[ "$(grep -c 'Can I merge' "$T")" = 1 ] || { echo '  replay: the owner was asked more than once'; fails=$((fails + 1)); }
# It refuses what it cannot ask about, records nothing and prints no question.
forget_records; gl_open rb "$B" conflict
if out="$(ask_all)"; then echo "  ask passed a conflicting request"; fails=$((fails + 1)); fi
contains 'ask conflict' 'Next step' "$out"; lacks 'ask conflict' 'Can I merge' "$out"
[ ! -e "$tmp/ra/.git/agent-kit" ] || { echo '  ask recorded a head although one request failed'; fails=$((fails + 1)); }
gl_open rb "$B"
git -C "$tmp/rb" commit -q --allow-empty -m unpushed
if out="$(ask_all)"; then echo "  ask passed an unpushed branch"; fails=$((fails + 1)); fi
contains 'ask unpushed' 'push them' "$out"
git -C "$tmp/rb" reset -q --hard HEAD^

# --- GitHub, in a project with an agent-kit.json: the merge, the front door and the land command. ------------------------
mk_repo gh "$GH_HOST_URL"; gh="$tmp/gh"
echo '{"land": "just ship --to dev"}' >"$gh/agent-kit.json"
link="$GH_HOST_URL/g/gh/pull/$A"; H="$(head_of gh)"
jq -nc --arg u "$link" --arg h "$H" '{data: {viewer: {login: "me"}, repository: {pullRequest: {url: $u, state: "OPEN", title: "Login fix? <b>", body: "", isDraft: false,
  baseRefName: "main", headRefName: "feat/gh", mergeStateStatus: "CLEAN", headRefOid: $h, commits: {nodes: []}, comments: {nodes: []}, reviews: {nodes: []}, reviewThreads: {nodes: []}}}}}' >"$FAKE_HOST/gh-$A.json"
question="$(cd "$gh" && "$CODE_HOST" ask "$A" 2>&1)" || { echo "  code-host ask on GitHub failed: $question"; fails=$((fails + 1)); }
contains 'ask github' "- $link at ${H:0:SHORT_SHA}: Login fix b" "$question"
[ "$(grep -o '?' <<<"$question" | wc -l | tr -d ' ')" = 1 ] || { echo "  a title added a second question: $question"; fails=$((fails + 1)); }
new_session; SESSION="$gh"; add "$(owner finish)" "$(says "$question")" "$(owner yes)" "$(says ok)" "$(owner 'what else?')"; SESSION="$tmp/session"
for cmd in "gh pr merge $A --match-head-commit $H" "kit-bin/host/code-host merge $A --method squash --outside-workflow --expected-head $H" \
  "kit-bin/landing/auto-land --now $A" './land.sh' 'just ship --to dev' 'kit-bin/landing/catch-up main'; do
  decide "$cmd" "$gh"; [ -z "$DECISION" ] || { echo "  github: refused $cmd: $REASON"; fails=$((fails + 1)); }
done
# The land command stands alone, and what it lands is the approved commit.
decide 'git commit -q --allow-empty -m x && ./land.sh' "$gh"; [ "$DECISION" = deny ] || { echo '  github: a land with a commit before it got through'; fails=$((fails + 1)); }
git -C "$gh" commit -q --allow-empty -m 'after the word'
for cmd in './land.sh' 'kit-bin/landing/catch-up main' "gh pr merge $A --match-head-commit $(head_of gh)"; do
  decide "$cmd" "$gh"; [ "$DECISION" = deny ] || { echo "  github: $cmd got through for a new commit"; fails=$((fails + 1)); }
done

# --- Pushes stay as strict: neither a yes nor an order in a longer message opens one. ------------------------------------
pushes="$tmp/pushes"; git init -q -b develop "$pushes"; git -C "$pushes" commit -q --allow-empty -m init; git -C "$pushes" remote add origin "$GL_HOST/g/pushes.git"
for w in yes 'Merge and run the tests' 'merge, then continue'; do
  new_session; add "$(says 'Can I merge !1?')" "$(owner "$w")"
  out="$(jq -nc --arg c "$pushes" --arg tp "$T" '{tool_name: "Bash", cwd: $c, transcript_path: $tp, tool_input: {command: "git push origin develop"}}' | bash "$PUSH_GUARD")"
  case "$out" in *'"deny"'*) ;; *) echo "  push-guard: '$w' opened a push of develop"; fails=$((fails + 1)) ;; esac
done

if [ "$fails" = 0 ]; then echo "merge-approval: all tests pass"; else echo "merge-approval: $fails failed"; fi
exit "$fails"
