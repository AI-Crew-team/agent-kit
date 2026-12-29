#!/usr/bin/env bash
# The thread handoff check of the next-step hook: with "thread_handoff": true in the machine settings, a T3CODE_THREAD_ID and no
# AGENT_KIT_LOOP=1, a turn that ends a stage must have opened the next thread (or tried to), or the hook sends it back once.
# Feeds Stop JSON to kit/hooks/next-step/run.sh, as the hook suite beside the hook does. Exit code = number of failures.
source "$(dirname "$0")/../lib/lib.sh"
here="$src/kit/hooks/next-step"
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
export AGENT_KIT_NEXT_STEP_LOG="$tmp/state/next-step.jsonl"
unset AGENT_KIT_NEXT_STEP AGENT_KIT_PROJECT CLAUDE_CONFIG_DIR T3CODE_THREAD_ID AGENT_KIT_LOOP AGENT_KIT_SETTINGS
readonly LOAD_PROOF_BUDGET_S=600   # prose checks start after this many seconds at the latest: a loaded machine must not skip one
export AGENT_KIT_NEXT_STEP_START_BUDGET_S="$LOAD_PROOF_BUDGET_S"
readonly ITEM_READY=7
readonly ITEM_LONE=12
readonly READY_BRANCH=feature/7-ready
readonly READY_DIR=7-ready
readonly UNBUILT_DIR=8-unbuilt
readonly DRAFT_DIR=9-draft
readonly LONE_DIR=12-lone
readonly STEP_HANDOFF=5
readonly ITEM_UNBUILT=8
readonly ITEM_DRAFT=9
readonly TAIL_LINES=20
fails=0

repo="$tmp/repo"
g() { git -C "$repo" "$@"; }
git init -q -b develop "$repo"
g config user.email t@example.com; g config user.name t; g config commit.gpgsign false
printf '{"environments": {"dev": {"branch": "develop"}}}\n' >"$repo/agent-kit.json"
echo one >"$repo/f"; g add -A; g commit -q -m first
g branch "$READY_BRANCH"
feat="$repo/private/features"; mkdir -p "$feat/$READY_DIR" "$feat/$UNBUILT_DIR" "$feat/$DRAFT_DIR"
printf 'Integration branch: feature/7-ready\nManual check: none (docs)\nHead: %s\n' "$(g rev-parse "$READY_BRANCH")" >"$feat/$READY_DIR/playtest-handoff.md"
printf 'Spec: in progress\n' >"$feat/$DRAFT_DIR/planning-handoff.md"

# run MESSAGE [STOP_HOOK_ACTIVE] [CWD]: prints the hook's stdout.
run() {
  local input out rc
  input="$(jq -nc --arg m "$1" --argjson a "${2:-false}" --arg c "${3:-$repo}" --arg t "${TRANSCRIPT:-}" --arg s "${SESSION:-}" \
    '{hook_event_name: "Stop", cwd: $c, stop_hook_active: $a, last_assistant_message: $m, transcript_path: $t}
     + (if $s == "" then {} else {session_id: $s} end)')"
  out="$(printf '%s' "$input" | bash "$here/run.sh")"; rc=$?
  [ "$rc" = 0 ] || { echo "  exit $rc for: $1"; fails=$((fails + 1)); }
  printf '%s' "$out"
}
stop_block() {   # stop_block COMMAND: a stop block in the kit's format
  printf '## planning done: #635 Release fixes\nSize and route: XL, full\nWhat I did\n- planned\nRun next\n1. /clear\n2. %s\n' "$1"
}
readonly MUTE_AFTER=2
mkdir -p "$feat/$LONE_DIR"; echo "# Brief" >"$feat/$LONE_DIR/brief.md"; printf 'Verdict: merge\n' >"$feat/$LONE_DIR/review-1.md"
said() {   # said FILE "COMMAND ARGS"...: a transcript in which the owner typed these commands, in order
  local f="$1" c; shift; : >"$f"
  for c in "$@"; do
    jq -nc --arg c "<command-name>/${c%% *}</command-name>"$'\n'"<command-args>${c#* }</command-args>" \
      '{type: "user", message: {role: "user", content: $c}}' >>"$f"
  done
}
cfg="$tmp/cfg"; mkdir -p "$cfg/skills/go" "$cfg/skills/ship" "$cfg/skills/plan"
printf -- '---\nname: go\n---\n<!-- agent-kit alias-of: build -->\n' >"$cfg/skills/go/SKILL.md"
printf -- '---\nname: ship\n---\n<!-- agent-kit alias-of: playtest -->\n' >"$cfg/skills/ship/SKILL.md"
printf -- '---\nname: plan\n---\n<!-- agent-kit alias-of: planning -->\n' >"$cfg/skills/plan/SKILL.md"
bg() {   # bg FILE ID: a background Bash command started
  jq -nc --arg id "$2" '{type: "user", message: {role: "user", content: [{type: "tool_result", tool_use_id: "x", content: "running"}]},
    toolUseResult: {stdout: "", backgroundTaskId: $id}}' >>"$1"
}
agent() {   # agent FILE ID: a background agent started
  jq -nc --arg id "$2" '{type: "user", message: {role: "user", content: [{type: "tool_result", tool_use_id: "x", content: "launched"}]},
    toolUseResult: {isAsync: true, status: "async_launched", agentId: $id}}' >>"$1"
}
note() {   # note FILE TEXT: a message the harness delivers as a user line
  jq -nc --arg c "$2" '{type: "user", message: {role: "user", content: $c}}' >>"$1"
}
# --- the thread handoff (T3 Code) ----------------------------------------------------------------------------------------------
# With "thread_handoff": true in the machine settings, a T3CODE_THREAD_ID and no AGENT_KIT_LOOP=1, a turn that ends a stage
# must have opened the next thread (or tried to). The hook sends it back once when it did not.
# The cases here turn it on and then switch single factors off again, each next to a case that blocks.
readonly T3_THREAD=t3-thread-old
readonly LAUNCH_TOOL=mcp__t3-code__t3_thread_launch
readonly THREADS_TOOL=mcp__t3-code__create_threads
readonly SEND_TOOL=mcp__t3-code__t3_thread_send
readonly ITEM_AUTOLOOP=10
readonly AUTOLOOP_DIR=10-auto
readonly HANDOFF_FILE=t3-handoff.md
readonly MODE_OWNER_RW=600
readonly LONG_MESSAGE_LINES=25   # more than the hook's tail
readonly TOOL_ONE=toolu_1
readonly SETTING_ON="$tmp/thread-handoff-on.json"
readonly SETTING_OFF="$tmp/thread-handoff-off.json"
readonly SETTING_STRING="$tmp/thread-handoff-string.json"
printf '{"thread_handoff": true}\n' >"$SETTING_ON"
printf '{"thread_handoff": false}\n' >"$SETTING_OFF"
printf '{"thread_handoff": "true"}\n' >"$SETTING_STRING"
mkdir -p "$feat/$AUTOLOOP_DIR"; printf 'Title: Auto\nAutoloop: on (owner, /planning, 2026-12-13)\n' >"$feat/$AUTOLOOP_DIR/item.md"
export AGENT_KIT_SETTINGS="$SETTING_ON" T3CODE_THREAD_ID="$T3_THREAD"
SESSION=
mkdir -p "$(dirname "$AGENT_KIT_NEXT_STEP_LOG")"; : >"$AGENT_KIT_NEXT_STEP_LOG"

# Transcript lines, as Claude Code writes them.
tr_launch() {   # tr_launch FILE TOOL TOOL-USE-ID PROMPT [SIDECHAIN]
  local input
  case "$2" in
    *create_threads) input="$(jq -nc --arg p "$4" '{threads: [{title: "t", prompt: "unrelated first thread"}, {title: "t2", prompt: $p}]}')" ;;
    *) input="$(jq -nc --arg p "$4" '{title: "t", message: $p}')" ;;
  esac
  jq -nc --arg id "$3" --arg n "$2" --argjson i "$input" --argjson s "${5:-false}" \
    '{type: "assistant", isSidechain: $s, message: {role: "assistant", content: [{type: "tool_use", id: $id, name: $n, input: $i}]}}' >>"$1"
}
tr_ok() {   # tr_ok FILE TOOL-USE-ID
  jq -nc --arg id "$2" '{type: "user", message: {role: "user", content: [{type: "tool_result", tool_use_id: $id,
    content: "{\"threadId\":\"mcp:launch:abc\",\"link\":\"[playtest #7](t3-thread://v2/x/mcp:launch:abc)\"}"}]}}' >>"$1"
}
tr_err() {   # tr_err FILE TOOL-USE-ID
  jq -nc --arg id "$2" '{type: "user", message: {role: "user", content: [{type: "tool_result", tool_use_id: $id, is_error: true,
    content: "launch failed: no such project"}]}}' >>"$1"
}
tr_asst() { jq -nc --arg t "${2:-ok}" '{type: "assistant", isSidechain: false, message: {role: "assistant", content: [{type: "text", text: $t}]}}' >>"$1"; }
tr_meta() {   # tr_meta FILE TEXT: what Claude Code records when a Stop hook blocks
  jq -nc --arg c "$2" '{type: "user", isMeta: true, message: {role: "user", content: $c}}' >>"$1"
}
tr_chat() { note "$1" "$2"; }   # a line a person typed (string content, no command)
tr_begin() {   # tr_begin FILE "COMMAND ARGS"...: the owner typed these stage commands; the agent answered
  local f="$1"; shift; said "$f" "$@"; tr_asst "$f" working
}

HO_RUN_MSG="$(stop_block '/playtest '"$ITEM_READY")"
ho_msg() {   # ho_msg STAGE ITEM [EXTRA]: a stage end without a Run next section
  printf '## %s done: #%s Some title\nSize and route: S, quick\nWhat I did\n- did the work\n%s\n' "$1" "$2" "${3:-}"
}

# ho_block LABEL WANT MESSAGE [ACTIVE]: the hook sends the turn back: a block that starts `next-step: `, names WANT and points to the doc.
ho_block() {
  local got dec reason; got="$(run "$3" "${4:-false}")"
  dec="$(jq -r '.decision // ""' <<<"$got" 2>/dev/null)"; reason="$(jq -r '.reason // ""' <<<"$got" 2>/dev/null)"
  [ "$dec" = block ] || { echo "  $1: want a block, got '$got'"; fails=$((fails + 1)); return; }
  case "$reason" in "next-step: "*) ;; *) echo "  $1: the reason must start with 'next-step: ', got '$reason'"; fails=$((fails + 1)) ;; esac
  case "$reason" in *"$2"*) ;; *) echo "  $1: want the block to name '$2', got '$reason'"; fails=$((fails + 1)) ;; esac
  case "$reason" in *"$HANDOFF_FILE"*) ;; *) echo "  $1: want the block to point to $HANDOFF_FILE, got '$reason'"; fails=$((fails + 1)) ;; esac
}
# ho_silent LABEL MESSAGE [ACTIVE]: no output at all
ho_silent() {
  local got; got="$(run "$2" "${3:-false}")"
  [ -z "$got" ] || { echo "  $1: want no output, got '$got'"; fails=$((fails + 1)); }
}
# ho_today LABEL WANT MESSAGE: today's block (WANT named), and none of the handoff's text
ho_today() {
  local reason; reason="$(run "$3" | jq -r 'select(.decision == "block") | .reason' 2>/dev/null)"
  case "$reason" in *"$2"*) ;; *) echo "  $1: want today's block naming '$2', got '$reason'"; fails=$((fails + 1)); return ;; esac
  case "$reason" in *"$HANDOFF_FILE"*) echo "  $1: the handoff text must not join this block, got '$reason'" ; fails=$((fails + 1)) ;; esac
}

# ---- H1a: a Run next section with one stage command -------------------------------------------------------------------------
base="$tmp/ho-base.jsonl"; tr_begin "$base" "build $ITEM_READY"
TRANSCRIPT="$base" ho_block "H1a: Run next with /clear and a command that passes" "/playtest ${ITEM_READY}" "$HO_RUN_MSG"
TRANSCRIPT="$base" ho_block "H1a: the block says what to do on a failed launch or a missing base" "Review before continuing" "$HO_RUN_MSG"
TRANSCRIPT="$base" ho_block "H1a: the block keeps the Run next block" "Run next" "$HO_RUN_MSG"
reason="$(TRANSCRIPT="$base" run "$HO_RUN_MSG" | jq -r '.reason // ""')"
case "$reason" in *[Oo]pen\ question*) ;; *) echo "  H3: the block must say an open question is no reason to wait, got '$reason'"; fails=$((fails + 1)) ;; esac
TRANSCRIPT="$base" ho_block "H1a: only a new session, no /clear" "/playtest ${ITEM_READY}" $'Run next\n1. new session\n2. `/playtest '"$ITEM_READY"$'`'
TRANSCRIPT="$base" ho_block "H1a: /build with an id" "/build ${ITEM_UNBUILT}" "$(stop_block '/build '"$ITEM_UNBUILT")"
TRANSCRIPT="$base" ho_block "H1a: /planning with an id" "/planning ${ITEM_UNBUILT}" "$(stop_block '/planning '"$ITEM_UNBUILT")"
TRANSCRIPT="$base" ho_block "H1a: an open question in the message does not hold it back" "/build ${ITEM_UNBUILT}" \
  $'## planning done: #'"$ITEM_UNBUILT"$' Title\nReview before continuing\n- Open question: should the list be paged? The answer may change the code.\nRun next\n1. /clear\n2. /build '"$ITEM_UNBUILT"$''
TRANSCRIPT="$base" ho_silent "H1a: in this session" $'Run next\n1. In this session: /playtest '"$ITEM_READY"$'\n2. Say "merge" here'
TRANSCRIPT="$base" ho_silent "H1a: in this session, with /clear before" $'Run next\n1. /clear\n2. /build '"$ITEM_UNBUILT"$' in this session'
TRANSCRIPT="$base" ho_silent "H1a: /release is never started by itself" $'Run next\n1. /clear\n2. /release'
TRANSCRIPT="$base" ho_silent "H1a: no stage command in Run next (merge #N)" $'## playtest done: #'"$ITEM_READY"$' Title\nVerdict: ready\nRun next\n- `merge #'"$ITEM_READY"$'` to merge now\n- `hold` to keep it open'
TRANSCRIPT="$base" ho_silent "H1a: a command with no id" $'Run next: /playtest once a handoff exists'
TRANSCRIPT="$base" ho_today "R3: next-step refuses the Run next command: today's block" "/build ${ITEM_UNBUILT}" "$(stop_block '/playtest '"$ITEM_UNBUILT")"
TRANSCRIPT="$base" ho_today "a chain: today's block" "2 stage commands" "$(stop_block '/build '"$ITEM_UNBUILT"', then /playtest '"$ITEM_UNBUILT")"
TRANSCRIPT="$base" ho_block "H1a wins over the heading when a Run next section is there" "/playtest ${ITEM_READY}" "$HO_RUN_MSG"

# ---- H1b: no Run next section, a heading `## STAGE done: #N` ---------------------------------------------------------------------
TRANSCRIPT="$base" ho_block "H1b: planning done -> /build" "/build ${ITEM_UNBUILT}" "$(ho_msg planning "$ITEM_UNBUILT")"
reason="$(TRANSCRIPT="$base" run "$(ho_msg planning "$ITEM_UNBUILT")" | jq -r '.reason // ""')"
case "$reason" in *XL*) ;; *) echo "  H3: a planning block must name the first child's /planning for an XL, got '$reason'"; fails=$((fails + 1)) ;; esac
case "$reason" in *"/planning"*) ;; *) echo "  H3: a planning block must name /planning (the first child of an XL), got '$reason'"; fails=$((fails + 1)) ;; esac
TRANSCRIPT="$base" ho_block "H1b: build done -> /playtest" "/playtest ${ITEM_READY}" "$(ho_msg build "$ITEM_READY")"
TRANSCRIPT="$base" ho_block "H1b: playtest done, not ready -> /build" "/build ${ITEM_UNBUILT}" "$(ho_msg playtest "$ITEM_UNBUILT" 'Verdict: not ready')"
TRANSCRIPT="$base" ho_block "H1b: not ready in capitals" "/build ${ITEM_UNBUILT}" "$(ho_msg playtest "$ITEM_UNBUILT" 'Verdict: NOT READY')"
TRANSCRIPT="$base" ho_block "H1b: not ready in mixed case" "/build ${ITEM_UNBUILT}" "$(ho_msg playtest "$ITEM_UNBUILT" 'Verdict: Not Ready')"
TRANSCRIPT="$base" ho_silent "H1b: playtest done, ready" "$(ho_msg playtest "$ITEM_UNBUILT" 'Verdict: ready')"
TRANSCRIPT="$base" ho_silent "H1b: playtest done, ready, no verdict line" "$(ho_msg playtest "$ITEM_READY")"
TRANSCRIPT="$base" ho_block "H1b: any heading level (one hash)" "/playtest ${ITEM_READY}" $'# build done: #'"$ITEM_READY"$' Title\nWhat I did\n- x'
TRANSCRIPT="$base" ho_block "H1b: any heading level (four hashes)" "/playtest ${ITEM_READY}" $'#### build done: #'"$ITEM_READY"$' Title\nWhat I did\n- x'
TRANSCRIPT="$base" ho_block "H1b: no # before the id" "/playtest ${ITEM_READY}" $'## build done: '"$ITEM_READY"$' Title\nWhat I did\n- x'
TRANSCRIPT="$base" ho_block "H1b: the heading is far above the tail" "/playtest ${ITEM_READY}" "$(ho_msg build "$ITEM_READY"; for i in $(seq "$LONG_MESSAGE_LINES"); do echo "- line $i"; done)"
TRANSCRIPT="$base" ho_silent "H1b: planning done, next-step refuses /build (spec in progress)" "$(ho_msg planning "$ITEM_DRAFT")"
TRANSCRIPT="$base" ho_silent "H1b: build done, next-step refuses /playtest (no handoff)" "$(ho_msg build "$ITEM_UNBUILT")"
TRANSCRIPT="$base" ho_silent "H1b: not ready, next-step refuses /build (spec in progress)" "$(ho_msg playtest "$ITEM_DRAFT" 'Verdict: not ready')"
TRANSCRIPT="$base" ho_silent "H1b: planning done with the autoloop on starts the loop" "$(ho_msg planning "$ITEM_AUTOLOOP")"
TRANSCRIPT="$base" ho_silent "H1b: no heading mark, only prose" $'build done: #'"$ITEM_READY"$'\nThe next stage is /playtest '"$ITEM_READY"' whenever you like.'
TRANSCRIPT="$base" ho_silent "H1b: prose with neither sign" $'All done. The work is finished and tested.'
TRANSCRIPT="$base" ho_silent "H1b: a release heading is no stage end" $'## release done: v1\nWhat I did\n- shipped'
TRANSCRIPT="$base" ho_silent "H1b: a heading with a Run next section that has no stage command" "$(ho_msg build "$ITEM_READY" $'Run next\n- nothing: this session continues')"
TRANSCRIPT="$base" ho_silent "a playtest block that waits for merge #N (placeholder id)" $'## playtest done: #N Title\n\nChange request: none (no host)\n\n**Run next**\n\n- `merge #N` to merge now\n- `hold` to keep it open'

# ---- H2: handed over, so say nothing ---------------------------------------------------------------------------------------------
LAUNCH_PROMPT=$'/playtest '"$ITEM_READY"$'\n\nUndecided: whether to page the list. Do not merge until that is answered. Old thread: t3-thread-old'
f="$tmp/ho-this.jsonl"; tr_begin "$f" "build $ITEM_READY"; tr_launch "$f" "$LAUNCH_TOOL" "$TOOL_ONE" "$LAUNCH_PROMPT"; tr_ok "$f" "$TOOL_ONE"; tr_asst "$f"
TRANSCRIPT="$f" ho_silent "H2: a launch in this turn" "$HO_RUN_MSG"
TRANSCRIPT="$f" ho_silent "H2: the correct handoff message (a sentence with the link, no Run next)" $'## build done: #'"$ITEM_READY"$' Title\nWhat I did\n- x\nI opened the next thread: [playtest #'"$ITEM_READY"$'](t3-thread://v2/x/mcp:launch:abc)'
f="$tmp/ho-this-failed.jsonl"; tr_begin "$f" "build $ITEM_READY"; tr_launch "$f" "$LAUNCH_TOOL" "$TOOL_ONE" "$LAUNCH_PROMPT"; tr_err "$f" "$TOOL_ONE"; tr_asst "$f"
TRANSCRIPT="$f" ho_silent "H2: a launch that failed in this turn is a valid reason (normal Run next)" "$HO_RUN_MSG"
f="$tmp/ho-this-noresult.jsonl"; tr_begin "$f" "build $ITEM_READY"; tr_launch "$f" "$LAUNCH_TOOL" "$TOOL_ONE" "$LAUNCH_PROMPT"
TRANSCRIPT="$f" ho_silent "H2: a launch in this turn with no result yet" "$HO_RUN_MSG"
f="$tmp/ho-earlier-ok.jsonl"; tr_begin "$f" "build $ITEM_READY"; tr_launch "$f" "$LAUNCH_TOOL" "$TOOL_ONE" "$LAUNCH_PROMPT"; tr_ok "$f" "$TOOL_ONE"; tr_asst "$f"
tr_chat "$f" "thanks, one more thing"; tr_asst "$f" "sure"
TRANSCRIPT="$f" ho_silent "H2: an earlier turn's launch that succeeded after the last typed stage command" "$HO_RUN_MSG"
f="$tmp/ho-earlier-failed.jsonl"; tr_begin "$f" "build $ITEM_READY"; tr_launch "$f" "$LAUNCH_TOOL" "$TOOL_ONE" "$LAUNCH_PROMPT"; tr_err "$f" "$TOOL_ONE"; tr_asst "$f"
tr_chat "$f" "try again"; tr_asst "$f" "sure"
TRANSCRIPT="$f" ho_block "H2: an earlier turn's launch that failed does not count" "/playtest ${ITEM_READY}" "$HO_RUN_MSG"
f="$tmp/ho-before-typed.jsonl"; tr_begin "$f" "build $ITEM_READY"; tr_launch "$f" "$LAUNCH_TOOL" "$TOOL_ONE" "$LAUNCH_PROMPT"; tr_ok "$f" "$TOOL_ONE"; tr_asst "$f"
tr_begin "$f" "playtest $ITEM_READY"
TRANSCRIPT="$f" ho_block "H2: a launch from before the last typed stage command does not count" "/build ${ITEM_UNBUILT}" "$(stop_block '/build '"$ITEM_UNBUILT")"
f="$tmp/ho-sidechain.jsonl"; tr_begin "$f" "build $ITEM_READY"; tr_launch "$f" "$LAUNCH_TOOL" "$TOOL_ONE" "$LAUNCH_PROMPT" true; tr_ok "$f" "$TOOL_ONE"; tr_asst "$f"
TRANSCRIPT="$f" ho_block "H2: a launch in a sidechain does not count" "/playtest ${ITEM_READY}" "$HO_RUN_MSG"
f="$tmp/ho-else.jsonl"; tr_begin "$f" "build $ITEM_READY"; tr_launch "$f" "$LAUNCH_TOOL" "$TOOL_ONE" "Look at the logs of the last run and report what you find."; tr_ok "$f" "$TOOL_ONE"; tr_asst "$f"
TRANSCRIPT="$f" ho_block "H2: a launch for something else does not count" "/playtest ${ITEM_READY}" "$HO_RUN_MSG"
f="$tmp/ho-noid.jsonl"; tr_begin "$f" "build $ITEM_READY"; tr_launch "$f" "$LAUNCH_TOOL" "$TOOL_ONE" "/playtest soon, when the owner says so"; tr_ok "$f" "$TOOL_ONE"; tr_asst "$f"
TRANSCRIPT="$f" ho_block "H2: a stage command with no id in the prompt does not count" "/playtest ${ITEM_READY}" "$HO_RUN_MSG"
f="$tmp/ho-send.jsonl"; tr_begin "$f" "build $ITEM_READY"; tr_launch "$f" "$SEND_TOOL" "$TOOL_ONE" "$LAUNCH_PROMPT"; tr_ok "$f" "$TOOL_ONE"; tr_asst "$f"
TRANSCRIPT="$f" ho_block "H2: t3_thread_send is no launch" "/playtest ${ITEM_READY}" "$HO_RUN_MSG"
f="$tmp/ho-dollar.jsonl"; tr_begin "$f" "build $ITEM_READY"; tr_launch "$f" "$LAUNCH_TOOL" "$TOOL_ONE" $'$playtest '"$ITEM_READY"$'\n\nUndecided: x'; tr_ok "$f" "$TOOL_ONE"; tr_asst "$f"
TRANSCRIPT="$f" ho_silent "H2: the \$playtest form" "$HO_RUN_MSG"
f="$tmp/ho-anywhere.jsonl"; tr_begin "$f" "build $ITEM_READY"; tr_launch "$f" "$LAUNCH_TOOL" "$TOOL_ONE" $'Context first.\nPlease start /playtest '"$ITEM_READY"$' now.'; tr_ok "$f" "$TOOL_ONE"; tr_asst "$f"
TRANSCRIPT="$f" ho_silent "H2: the command anywhere in the prompt" "$HO_RUN_MSG"
f="$tmp/ho-threads.jsonl"; tr_begin "$f" "build $ITEM_READY"; tr_launch "$f" "$THREADS_TOOL" "$TOOL_ONE" "/playtest 7"; tr_ok "$f" "$TOOL_ONE"; tr_asst "$f"
TRANSCRIPT="$f" ho_silent "H2: create_threads, a later thread's prompt names the command" "$HO_RUN_MSG"
f="$tmp/ho-alias.jsonl"; tr_begin "$f" "build $ITEM_READY"; tr_launch "$f" "$LAUNCH_TOOL" "$TOOL_ONE" "/ship 7"; tr_ok "$f" "$TOOL_ONE"; tr_asst "$f"
CLAUDE_CONFIG_DIR="$cfg" TRANSCRIPT="$f" ho_silent "H2: a typed alias of /playtest (ship)" "$HO_RUN_MSG"
TRANSCRIPT="$f" ho_block "H2: without the alias skill, /ship is no stage" "/playtest ${ITEM_READY}" "$HO_RUN_MSG"
# a thread started with a typed command: the command is the last typed stage command, a launch after it counts
f="$tmp/ho-newthread.jsonl"; tr_begin "$f" "build $ITEM_READY"$'\n\nContext from the old thread'
tr_launch "$f" "$LAUNCH_TOOL" "$TOOL_ONE" "/playtest 7"; tr_ok "$f" "$TOOL_ONE"; tr_asst "$f"
TRANSCRIPT="$f" ho_silent "H2: a thread that began with a typed command, launch after it" "$HO_RUN_MSG"
# a task notification or an agent message after the launch does not start a new turn
f="$tmp/ho-notify.jsonl"; tr_begin "$f" "build $ITEM_READY"; tr_launch "$f" "$LAUNCH_TOOL" "$TOOL_ONE" "$LAUNCH_PROMPT"; tr_err "$f" "$TOOL_ONE"; tr_asst "$f"
note "$f" $'<task-notification>\n<task-id>bdone1</task-id>\n<status>completed</status>\n</task-notification>'; tr_asst "$f" "noted"
TRANSCRIPT="$f" ho_silent "H2: a task notification after a failed launch is not a new turn" "$HO_RUN_MSG"
f="$tmp/ho-agentmsg.jsonl"; tr_begin "$f" "build $ITEM_READY"; tr_launch "$f" "$LAUNCH_TOOL" "$TOOL_ONE" "$LAUNCH_PROMPT"; tr_err "$f" "$TOOL_ONE"; tr_asst "$f"
note "$f" $'Another Claude session sent a message:\n<agent-message from="other">\nok\n</agent-message>'; tr_asst "$f" "noted"
TRANSCRIPT="$f" ho_silent "H2: an agent message after a failed launch is not a new turn" "$HO_RUN_MSG"
f="$tmp/ho-meta.jsonl"; tr_begin "$f" "build $ITEM_READY"; tr_launch "$f" "$LAUNCH_TOOL" "$TOOL_ONE" "$LAUNCH_PROMPT"; tr_err "$f" "$TOOL_ONE"; tr_asst "$f"
tr_meta "$f" "some hook line"
TRANSCRIPT="$f" ho_silent "H2: an isMeta line after a failed launch is not a new turn" "$HO_RUN_MSG"

# ---- H4: once per turn, also with stop_hook_active ------------------------------------------------------------------------------
f="$tmp/ho-own.jsonl"; tr_begin "$f" "build $ITEM_READY"
own="$(TRANSCRIPT="$f" run "$HO_RUN_MSG" | jq -r '.reason // ""')"
[ -n "$own" ] || { echo "  H4: no block to record in the transcript"; fails=$((fails + 1)); }
tr_meta "$f" $'Stop hook feedback:\n'"$own"; tr_asst "$f" "ok, fixed"
SESSION=ho-s1 TRANSCRIPT="$f" ho_silent "H4: this hook's block is already in this turn" "$HO_RUN_MSG"
SESSION=ho-s2 TRANSCRIPT="$f" ho_silent "H4: already in this turn, as a second try" "$HO_RUN_MSG" true
SESSION=ho-s3 TRANSCRIPT="$f" ho_silent "H4: already in this turn, another command: the phrase is fixed" "$(ho_msg build "$ITEM_READY")"
SESSION=ho-s3b TRANSCRIPT="$f" ho_silent "H4: already in this turn, another command, second try" "$(ho_msg build "$ITEM_READY")" true
tr_chat "$f" "go on"; tr_asst "$f" "done"
SESSION=ho-s4 TRANSCRIPT="$f" ho_block "H4: a new turn is shown again" "/playtest ${ITEM_READY}" "$HO_RUN_MSG"
f="$tmp/ho-other.jsonl"; tr_begin "$f" "build $ITEM_READY"
other="$(TRANSCRIPT="$f" run "$(stop_block '/playtest '"$ITEM_UNBUILT")" | jq -r '.reason // ""')"
[ -n "$other" ] || { echo "  H4: no other block to record in the transcript"; fails=$((fails + 1)); }
tr_meta "$f" $'Stop hook feedback:\n'"$other"; tr_asst "$f" "fixed the command"
SESSION=ho-s5 TRANSCRIPT="$f" ho_block "H4: another reason's block in this turn does not swallow this one" "/playtest ${ITEM_READY}" "$HO_RUN_MSG"
SESSION=ho-s6 TRANSCRIPT="$f" ho_block "H4: ... also as a second try (stop_hook_active)" "/playtest ${ITEM_READY}" "$HO_RUN_MSG" true
SESSION=ho-s7 TRANSCRIPT="$base" ho_block "H4: stop_hook_active with no earlier block in this turn" "/playtest ${ITEM_READY}" "$HO_RUN_MSG" true
TRANSCRIPT="$base" ho_silent "H4: no session id and stop_hook_active: it could loop" "$HO_RUN_MSG" true
TRANSCRIPT="$f" ho_silent "H4: no session id and stop_hook_active, after another block" "$HO_RUN_MSG" true
TRANSCRIPT="$base" ho_block "H4: no session id, not a second try" "/playtest ${ITEM_READY}" "$HO_RUN_MSG"

# ---- the limit of two showings per text and session; muted is logged -------------------------------------------------------------
mkdir -p "$(dirname "$AGENT_KIT_NEXT_STEP_LOG")"; : >"$AGENT_KIT_NEXT_STEP_LOG"
SESSION=ho-sess-mute
TRANSCRIPT="$base" ho_block "mute: first showing" "/playtest ${ITEM_READY}" "$HO_RUN_MSG"
TRANSCRIPT="$base" ho_block "mute: second showing" "/playtest ${ITEM_READY}" "$HO_RUN_MSG"
TRANSCRIPT="$base" ho_silent "mute: the third showing is silent" "$HO_RUN_MSG"
TRANSCRIPT="$base" ho_silent "mute: the fourth showing is silent" "$HO_RUN_MSG"
shown_n="$(jq -s '[.[] | select(.result == "shown")] | length' "$AGENT_KIT_NEXT_STEP_LOG" 2>/dev/null)"
muted_total="$(jq -s '[.[] | select(.result == "muted")] | length' "$AGENT_KIT_NEXT_STEP_LOG" 2>/dev/null)"
[ "$shown_n" = "$MUTE_AFTER" ] || { echo "  mute: want $MUTE_AFTER logged showings, got '$shown_n'"; fails=$((fails + 1)); }
[ "$muted_total" = "$MUTE_AFTER" ] || { echo "  mute: want $MUTE_AFTER logged muted lines, got '$muted_total'"; fails=$((fails + 1)); }
SESSION=ho-sess-mute-two
TRANSCRIPT="$base" ho_block "mute: another session starts fresh" "/playtest ${ITEM_READY}" "$HO_RUN_MSG"
SESSION=

# ---- H5: fail open, and the pending-background rule -----------------------------------------------------------------------------
TRANSCRIPT="$tmp/ho-missing.jsonl" ho_silent "H5: no transcript file" "$HO_RUN_MSG"
ho_silent "H5: no transcript path" "$HO_RUN_MSG"
cp "$base" "$tmp/ho-unreadable.jsonl"; chmod 000 "$tmp/ho-unreadable.jsonl"
TRANSCRIPT="$tmp/ho-unreadable.jsonl" ho_silent "H5: an unreadable transcript" "$HO_RUN_MSG"
chmod "$MODE_OWNER_RW" "$tmp/ho-unreadable.jsonl"
f="$tmp/ho-bg.jsonl"; tr_begin "$f" "build $ITEM_READY"; bg "$f" bg-ho-1
TRANSCRIPT="$f" ho_silent "H5: background work still running" "$HO_RUN_MSG"
note "$f" $'<task-notification>\n<task-id>bg-ho-1</task-id>\n<status>completed</status>\n</task-notification>'
TRANSCRIPT="$f" ho_block "H5: the background work finished" "/playtest ${ITEM_READY}" "$HO_RUN_MSG"
f="$tmp/ho-agent.jsonl"; tr_begin "$f" "build $ITEM_READY"; agent "$f" ho-agent-1
TRANSCRIPT="$f" ho_silent "H5: a background agent still running" "$HO_RUN_MSG"

# ---- the setting, the thread and the loop switch the check off ------------------------------------------------------------------
AGENT_KIT_SETTINGS="$SETTING_OFF" TRANSCRIPT="$base" ho_silent "setting false" "$HO_RUN_MSG"
AGENT_KIT_SETTINGS="$SETTING_OFF" TRANSCRIPT="$base" ho_silent "setting false, heading only" "$(ho_msg build "$ITEM_READY")"
AGENT_KIT_SETTINGS="$SETTING_STRING" TRANSCRIPT="$base" ho_silent "setting the string \"true\"" "$HO_RUN_MSG"
AGENT_KIT_SETTINGS="$tmp/no-such-settings.json" TRANSCRIPT="$base" ho_silent "no settings file" "$HO_RUN_MSG"
printf '{}\n' >"$tmp/thread-handoff-empty.json"
AGENT_KIT_SETTINGS="$tmp/thread-handoff-empty.json" TRANSCRIPT="$base" ho_silent "settings without the key" "$HO_RUN_MSG"
printf 'not json\n' >"$tmp/thread-handoff-bad.json"
AGENT_KIT_SETTINGS="$tmp/thread-handoff-bad.json" TRANSCRIPT="$base" ho_silent "settings that are no JSON" "$HO_RUN_MSG"
T3CODE_THREAD_ID="" TRANSCRIPT="$base" ho_silent "an empty T3CODE_THREAD_ID" "$HO_RUN_MSG"
unset T3CODE_THREAD_ID
TRANSCRIPT="$base" ho_silent "no T3CODE_THREAD_ID" "$HO_RUN_MSG"
TRANSCRIPT="$base" ho_silent "no T3CODE_THREAD_ID, heading only" "$(ho_msg build "$ITEM_READY")"
TRANSCRIPT="$base" ho_today "no T3CODE_THREAD_ID: today's block as before" "/build ${ITEM_UNBUILT}" "$(stop_block '/playtest '"$ITEM_UNBUILT")"
export T3CODE_THREAD_ID="$T3_THREAD"
AGENT_KIT_LOOP=1 TRANSCRIPT="$base" ho_silent "AGENT_KIT_LOOP=1" "$HO_RUN_MSG"
AGENT_KIT_LOOP=1 TRANSCRIPT="$base" ho_silent "AGENT_KIT_LOOP=1, heading only" "$(ho_msg build "$ITEM_READY")"
# with everything on, today's refusals read as before
TRANSCRIPT="$base" ho_today "setting on: a refused Run next command is today's block" "/build ${ITEM_UNBUILT}" "$(stop_block '/playtest '"$ITEM_UNBUILT")"
TRANSCRIPT="$base" ho_today "setting on: prose naming a refused stage is today's block" "/build ${ITEM_UNBUILT}" $'You can run /playtest '"$ITEM_UNBUILT"$' next.'
TRANSCRIPT="$base" ho_silent "setting on: the passes of before stay silent (a stage named only above the tail)" "$(printf '/playtest '"$ITEM_UNBUILT"' failed earlier.\n'; for i in $(seq "$TAIL_LINES"); do echo "line $i"; done)"

# ---- build-ended's block comes first and alone -----------------------------------------------------------------------------------
f="$tmp/ho-buildended.jsonl"; tr_begin "$f" "build $ITEM_LONE"
TRANSCRIPT="$f" ho_today "build-ended blocks alone (heading, no launch)" "step ${STEP_HANDOFF}" "$(ho_msg build "$ITEM_READY")"
TRANSCRIPT="$f" ho_today "build-ended blocks alone (Run next, no launch)" "step ${STEP_HANDOFF}" "$HO_RUN_MSG"
AGENT_KIT_SETTINGS="$SETTING_OFF" TRANSCRIPT="$f" ho_today "build-ended with the setting off, for comparison" "step ${STEP_HANDOFF}" "$HO_RUN_MSG"

# ---- /release and merge endings are never sent back --------------------------------------------------------------------------------
TRANSCRIPT="$base" ho_silent "/release ending" $'## playtest done: #'"$ITEM_READY"$' Title\nVerdict: ready\nRun next\n1. After the merge, run /release'
TRANSCRIPT="$base" ho_silent "merge #N ending" $'## playtest done: #'"$ITEM_READY"$' Title\nVerdict: ready\nChange request: https://example.com/pull/5\nRun next\n- `merge #'"$ITEM_READY"$'` to merge now'

# ==== the fix round (F1 to F6) =====================================================================================================
readonly ITEM_AUTORUN=11
readonly AUTORUN_DIR=11-autorun
mkdir -p "$feat/$AUTORUN_DIR"; printf 'Title: Auto run\nAutoloop: on (owner, /planning, 2026-12-13)\n' >"$feat/$AUTORUN_DIR/item.md"
tr_user_flag() {   # tr_user_flag FILE KEY TEXT: a user line carrying KEY: true (isSidechain or isCompactSummary)
  jq -nc --arg k "$2" --arg c "$3" '{type: "user", message: {role: "user", content: $c}} + {($k): true}' >>"$1"
}

# ---- F2: a sidechain or compact-summary user line is no turn start and no typing by the owner ------------------------------------
readonly CMD_TYPED_LINE=$'<command-name>/playtest</command-name>\n<command-args>7</command-args>'
for flag in isSidechain isCompactSummary; do
  f="$tmp/f2-turn-$flag.jsonl"; tr_begin "$f" "build $ITEM_READY"; tr_launch "$f" "$LAUNCH_TOOL" "$TOOL_ONE" "$LAUNCH_PROMPT"; tr_err "$f" "$TOOL_ONE"; tr_asst "$f"
  tr_user_flag "$f" "$flag" "A line that is not the owner's: it must not start a new turn"; tr_asst "$f" "carrying on"
  TRANSCRIPT="$f" ho_silent "F2: a $flag user line after a failed launch is no turn start" "$HO_RUN_MSG"
  f="$tmp/f2-typed-$flag.jsonl"; tr_begin "$f" "build $ITEM_READY"; tr_launch "$f" "$LAUNCH_TOOL" "$TOOL_ONE" "$LAUNCH_PROMPT"; tr_ok "$f" "$TOOL_ONE"; tr_asst "$f"
  tr_chat "$f" "thanks, one more thing"; tr_asst "$f" "sure"
  tr_user_flag "$f" "$flag" "$CMD_TYPED_LINE"; tr_asst "$f" "carrying on"
  TRANSCRIPT="$f" ho_silent "F2: a $flag user line with a stage command is not typed by the owner" "$HO_RUN_MSG"
done

# ---- F3: the autoloop on for the heading's item: silent in both forms -------------------------------------------------------------
TRANSCRIPT="$base" ho_silent "F3: planning done heading only, autoloop on for the item" "$(ho_msg planning "$ITEM_AUTORUN")"
TRANSCRIPT="$base" ho_silent "F3: planning done heading with a Run next section, autoloop on" \
  $'## planning done: #'"$ITEM_AUTORUN"$' Title\nWhat I did\n- planned\nRun next\n1. /clear\n2. /build '"$ITEM_AUTORUN"
TRANSCRIPT="$base" ho_block "F3: a Run next without that heading is unaffected by the autoloop" "/build ${ITEM_AUTORUN}" \
  $'Run next\n1. /clear\n2. /build '"$ITEM_AUTORUN"
TRANSCRIPT="$base" ho_block "F3: the heading of an item with the autoloop off still blocks, with a Run next section" "/build ${ITEM_UNBUILT}" \
  $'## planning done: #'"$ITEM_UNBUILT"$' Title\nRun next\n1. /clear\n2. /build '"$ITEM_UNBUILT"

# An XL starts no loop, so its planning ends with the first child's /planning, with the autoloop on too.
TRANSCRIPT="$base" ho_block "F3: planning done of an XL with the autoloop on hands over to its first child" "/planning ${ITEM_AUTORUN}.1" \
  $'## planning done: #'"$ITEM_AUTORUN"$' Title\nRun next\n1. /clear\n2. /planning '"$ITEM_AUTORUN.1"

# ---- F4: a stop block inside a fenced code block is a quotation -------------------------------------------------------------------
readonly FENCE='```'
TRANSCRIPT="$base" ho_silent "F4: a heading inside a fence (no Run next)" \
  $'The stop block looks like this:\n'"$FENCE"$'\n## build done: #'"$ITEM_READY"$' Title\nWhat I did\n- x\n'"$FENCE"$'\nThat is all.'
TRANSCRIPT="$base" ho_silent "F4: a Run next section inside a fence" \
  $'Example of a stop block:\n'"$FENCE"$'\nRun next\n1. /clear\n2. /playtest '"$ITEM_READY"$'\n'"$FENCE"$'\nThat is the format.'
TRANSCRIPT="$base" ho_silent "F4: a fence with a language tag" \
  $'Example:\n'"$FENCE"$'markdown\n## build done: #'"$ITEM_READY"$' Title\n'"$FENCE"$'\nDone.'
TRANSCRIPT="$base" ho_block "F4: a real heading after a closed fence still blocks" "/playtest ${ITEM_READY}" \
  $'An example first:\n'"$FENCE"$'\nsome code\n'"$FENCE"$'\n## build done: #'"$ITEM_READY"$' Title\nWhat I did\n- x'
TRANSCRIPT="$base" ho_block "F4: a real Run next section after a closed fence still blocks" "/playtest ${ITEM_READY}" \
  $'An example first:\n'"$FENCE"$'\nsome code\n'"$FENCE"$'\nRun next\n1. /clear\n2. /playtest '"$ITEM_READY"
TRANSCRIPT="$base" ho_today "F4: a fenced Run next with a refused command is read by the older check as before" "/build ${ITEM_UNBUILT}" \
  $'Example:\n'"$FENCE"$'\nRun next\n1. /clear\n2. /playtest '"$ITEM_UNBUILT"$'\n'"$FENCE"

# ---- F5: not ready counts only on the verdict line --------------------------------------------------------------------------------
TRANSCRIPT="$base" ho_block "F5: the verdict line in the skill's form (bold)" "/build ${ITEM_UNBUILT}" \
  "$(ho_msg playtest "$ITEM_UNBUILT" 'Verdict: **not ready** for the merge')"
TRANSCRIPT="$base" ho_block "F5: the verdict line without bold" "/build ${ITEM_UNBUILT}" \
  "$(ho_msg playtest "$ITEM_UNBUILT" 'Verdict: not ready for the merge')"
TRANSCRIPT="$base" ho_silent "F5: not ready in prose, the verdict is ready" \
  "$(ho_msg playtest "$ITEM_UNBUILT" $'- the first draft of the page was not ready for review\nVerdict: **ready** for the merge')"
TRANSCRIPT="$base" ho_silent "F5: not ready in prose, no verdict line" \
  "$(ho_msg playtest "$ITEM_UNBUILT" $'- the old build was not ready, so I reran it')"
TRANSCRIPT="$base" ho_silent "F5: a quoted not ready on a line that is no verdict line" \
  "$(ho_msg playtest "$ITEM_UNBUILT" $'Note: a verdict of not ready would send this back.\nVerdict: ready')"

# ---- F6: /release 1.4.0 alone is never sent back ----------------------------------------------------------------------------------
TRANSCRIPT="$base" ho_silent "F6: /release with a version alone under Run next" $'Run next\n1. /clear\n2. /release 1.4.0'
TRANSCRIPT="$base" ho_silent "F6: /release with a version after a done heading, Run next" \
  $'## playtest done: #'"$ITEM_READY"$' Title\nVerdict: ready\nRun next\n1. /clear\n2. /release 1.4.0'

# ---- F1 and F6: the passes over the transcript, counted through a wrapper jq; the start budget guards ---------------------------
readonly BIG_LINES=200
readonly BIG_LINE_BYTES=100000
readonly SLEEP_PAST_BUDGET_S=2
readonly BUDGET_ONE_S=1
readonly ONE_PASS=1
readonly MODE_PRIVATE=600
wrap="$tmp/wrap"; mkdir -p "$wrap" "$tmp/slimtmp"
real_jq="$(command -v jq)"
cat >"$wrap/jq" <<WRAP
#!/bin/bash
hit=0
skip=0
for a in "\$@"; do
  if [ "\$skip" -gt 0 ]; then skip=\$((skip - 1)); continue; fi
  case "\$a" in --arg|--argjson) skip=2; continue ;; esac
  [ -n "\${JQ_WATCH:-}" ] && [ "\$a" = "\$JQ_WATCH" ] && hit=1
done
if [ "\$hit" = 0 ] && [ -n "\${JQ_WATCH:-}" ] && [ ! -t 0 ]; then
  [ "\$(perl -e 'print((stat(STDIN))[1])' 2>/dev/null)" = "\$(perl -e 'print((stat(\$ARGV[0]))[1])' "\$JQ_WATCH")" ] && hit=1
fi
if [ "\$hit" = 1 ]; then
  echo open >>"\$JQ_LOG"
  for t in "\${JQ_TMPDIR:-/nonexistent}"/*; do
    [ -f "\$t" ] && echo "mode \$(perl -e 'printf "%o", (stat(\$ARGV[0]))[2] & 07777' "\$t")" >>"\$JQ_LOG"
  done
  [ -z "\${JQ_SLEEP_S:-}" ] || sleep "\$JQ_SLEEP_S"
fi
exec "$real_jq" "\$@"
WRAP
chmod +x "$wrap/jq"
bulk="$tmp/big-bulk.jsonl"
perl -e '
  my $body = "x" x $ARGV[1];
  for (1 .. $ARGV[0]) { print "{\"type\":\"user\",\"message\":{\"role\":\"user\",\"content\":[{\"type\":\"tool_result\",\"tool_use_id\":\"toolu_big\",\"content\":\"$body\"}]}}\n" }
' "$BIG_LINES" "$BIG_LINE_BYTES" >"$bulk"

opens() { grep -c '^open$' "$JQ_LOG" 2>/dev/null; }   # the jq calls that opened the transcript
wrapped() {   # wrapped TRANSCRIPT-FILE: run the hook with the wrapper first on PATH; sets JQ_LOG, JQ_WATCH, JQ_TMPDIR
  : >"$tmp/jq.log"; rm -rf "$tmp/slimtmp"; mkdir -p "$tmp/slimtmp"
  export JQ_LOG="$tmp/jq.log" JQ_WATCH="$1" JQ_TMPDIR="$tmp/slimtmp"
}
unwrapped() { unset JQ_LOG JQ_WATCH JQ_TMPDIR JQ_SLEEP_S; }
check_slim_traces() {   # check_slim_traces LABEL: no slim copy left behind, and every one seen was private to the owner
  local left m; left="$(/bin/ls -A "$tmp/slimtmp" | wc -l | tr -d ' ')"
  [ "$left" = 0 ] || { echo "  $1: $left file(s) left in the temp folder"; fails=$((fails + 1)); }
  for m in $(grep '^mode ' "$JQ_LOG" | cut -d' ' -f2 | sort -u); do
    [ "$m" = "$MODE_PRIVATE" ] || { echo "  $1: a slim copy had mode $m, want $MODE_PRIVATE"; fails=$((fails + 1)); }
  done
}

big="$tmp/big-ho.jsonl"; said "$big" "build $ITEM_READY"; cat "$bulk" >>"$big"; tr_asst "$big"
wrapped "$big"
TRANSCRIPT="$big" PATH="$wrap:$PATH" ho_block "F1: a 20 MB transcript, the handoff block is still correct" "/playtest ${ITEM_READY}" "$HO_RUN_MSG"
n_open="$(opens)"
[ "${n_open:-0}" = "$ONE_PASS" ] || { echo "  F1: want the transcript opened by $ONE_PASS jq call, got '${n_open:-0}'"; fails=$((fails + 1)); }
check_slim_traces "F1: after a block"
wrapped "$big"
TRANSCRIPT="$big" PATH="$wrap:$PATH" ho_block "F1: a 20 MB transcript, heading form" "/playtest ${ITEM_READY}" "$(ho_msg build "$ITEM_READY")"
n_open="$(opens)"
[ "${n_open:-0}" = "$ONE_PASS" ] || { echo "  F1: heading form: want $ONE_PASS jq call on the transcript, got '${n_open:-0}'"; fails=$((fails + 1)); }

big_launch="$tmp/big-launch.jsonl"; said "$big_launch" "build $ITEM_READY"; cat "$bulk" >>"$big_launch"
tr_launch "$big_launch" "$LAUNCH_TOOL" "$TOOL_ONE" "$LAUNCH_PROMPT"; tr_err "$big_launch" "$TOOL_ONE"; tr_asst "$big_launch"
wrapped "$big_launch"
TRANSCRIPT="$big_launch" PATH="$wrap:$PATH" ho_silent "F1: a 20 MB transcript with a failed launch in this turn" "$HO_RUN_MSG"
n_open="$(opens)"
[ "${n_open:-0}" = "$ONE_PASS" ] || { echo "  F1: failed launch: want $ONE_PASS jq call on the transcript, got '${n_open:-0}'"; fails=$((fails + 1)); }
check_slim_traces "F1: after a silent exit"

big_bg="$tmp/big-bg.jsonl"; said "$big_bg" "build $ITEM_READY"; cat "$bulk" >>"$big_bg"; bg "$big_bg" bg-big-1
wrapped "$big_bg"
TRANSCRIPT="$big_bg" PATH="$wrap:$PATH" ho_silent "F1: a 20 MB transcript with background work still running" "$HO_RUN_MSG"
n_open="$(opens)"
[ "${n_open:-0}" = "$ONE_PASS" ] || { echo "  F1: background work: want $ONE_PASS jq call on the transcript, got '${n_open:-0}'"; fails=$((fails + 1)); }
unwrapped; rm -f "$bulk" "$big" "$big_launch" "$big_bg"

# F6: a next-step call for the handoff is not started after the start budget is over (the wrapper sleeps in the transcript passes)
f="$tmp/f6-budget.jsonl"; tr_begin "$f" "build $ITEM_READY"
wrapped "$f"; export JQ_SLEEP_S="$SLEEP_PAST_BUDGET_S"
AGENT_KIT_NEXT_STEP_START_BUDGET_S="$BUDGET_ONE_S" TRANSCRIPT="$f" PATH="$wrap:$PATH" ho_silent "F6: budget over, Run next form: no next-step call is started" "$HO_RUN_MSG"
AGENT_KIT_NEXT_STEP_START_BUDGET_S="$BUDGET_ONE_S" TRANSCRIPT="$f" PATH="$wrap:$PATH" ho_silent "F6: budget over, heading form: no next-step call is started" "$(ho_msg build "$ITEM_READY")"
AGENT_KIT_NEXT_STEP_START_BUDGET_S="$BUDGET_ONE_S" TRANSCRIPT="$f" PATH="$wrap:$PATH" ho_silent "F6: budget over, planning heading: no autoloop-on or next-step call is started" "$(ho_msg planning "$ITEM_UNBUILT")"
TRANSCRIPT="$f" PATH="$wrap:$PATH" ho_block "F6: the same sleep with the load-proof budget still blocks" "/playtest ${ITEM_READY}" "$HO_RUN_MSG"
unwrapped

[ "$fails" = 0 ] && echo "next-step-handoff: all tests pass"
[ "$fails" -eq 0 ] || exit 1
exit 0
