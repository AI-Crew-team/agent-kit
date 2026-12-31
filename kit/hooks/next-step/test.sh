#!/usr/bin/env bash
# Tests for run.sh: feed Stop JSON with a last message, check block, warn or pass.
# Run directly or through kit/bin/doctor. Exit code = number of failures.
set -uo pipefail
# A git hook or a debugging agent may set GIT_DIR and friends; the fixture repo must never see them.
for v in $(env | sed -n "s/=.*//;/^GIT_/p"); do unset "$v"; done
here="$(cd "$(dirname "$0")" && pwd)"
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
export AGENT_KIT_NEXT_STEP_LOG="$tmp/state/next-step.jsonl"
unset AGENT_KIT_NEXT_STEP AGENT_KIT_PROJECT CLAUDE_CONFIG_DIR   # the real profile's skills stay out of the run
readonly LOAD_PROOF_BUDGET_S=600   # prose checks start after this many seconds at the latest: a loaded machine must not skip one
export AGENT_KIT_NEXT_STEP_START_BUDGET_S="$LOAD_PROOF_BUDGET_S"
readonly ITEM_READY=7
readonly ITEM_LONE=12
readonly ITEM_NEVER_BUILT=99
readonly ITEM_INCIDENT=669
readonly ITEM_RELEASE_PARENT=635
readonly ITEM_AFTER_INCIDENT=670
# the slices of the parent items
readonly ITEM_IMPORT=24 ITEM_EXPORT=25 ITEM_ONLY=26 ITEM_LOOP_ONE=27 ITEM_LOOP_TWO=28 ITEM_CYCLE_ONE=29 ITEM_CYCLE_TWO=30
readonly READY_BRANCH=feature/7-ready
readonly READY_DIR=7-ready
readonly UNBUILT_DIR=8-unbuilt
readonly DRAFT_DIR=9-draft
readonly INCIDENT_DIR=669-release-review-fixes
readonly LONE_DIR=12-lone
readonly WANT_CHAIN_LENGTH=3
readonly STEP_HANDOFF=5
readonly ITEM_UNBUILT=8
readonly ITEM_DRAFT=9
readonly TAIL_LINES=20
fails=0

# A made-up project: item 7 is ready for /playtest, item 8 has no handoff, item 9's spec is still in progress.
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
  out="$(bash "$here/run.sh" <<<"$input")"; rc=$?
  [ "$rc" = 0 ] || { echo "  exit $rc for: $1"; fails=$((fails + 1)); }
  printf '%s' "$out"
}
block() {   # block LABEL WANT MESSAGE [CWD]: the hook blocks and the reason holds WANT
  local got; got="$(run "$3" false "${4:-$repo}" | jq -r 'select(.decision == "block") | .reason' 2>/dev/null)"
  case "$got" in *"$2"*) ;; *) echo "  $1: want a block naming '$2', got '${got}'"; fails=$((fails + 1)) ;; esac
}
pass() {   # pass LABEL MESSAGE [CWD]: no output at all
  local got; got="$(run "$2" false "${3:-$repo}")"
  [ -z "$got" ] || { echo "  $1: want no output, got $got"; fails=$((fails + 1)); }
}

stop_block() {   # stop_block COMMAND: a stop block in the kit's format
  printf '## planning done: #635 Release fixes\nSize and route: XL, full\nWhat I did\n- planned\nRun next\n1. /clear\n2. %s\n' "$1"
}

# A one-line Run next can use inline formatting and name an item without a handoff.
mkdir -p "$feat/$INCIDENT_DIR"
incident=$'## planning done: #'"$ITEM_RELEASE_PARENT"$' Release review\nWhat I did\n- checked the children\n**Run next:** `/clear`, then `/playtest '"$ITEM_INCIDENT"$'`. Merge `origin/develop` into the branch first.'
block "the incident's one-line Run next" "/build ${ITEM_INCIDENT}" "$incident"

# Blocks: one stage command that would stop.
block "playtest with no handoff" "/build ${ITEM_UNBUILT}" "$(stop_block '/playtest '"$ITEM_UNBUILT")"
block "playtest, item never built (no folder)" "/build ${ITEM_NEVER_BUILT}" "$(stop_block '/playtest '"$ITEM_NEVER_BUILT")"
block "build before the spec is approved" "/planning ${ITEM_DRAFT}" "$(stop_block '/build '"$ITEM_DRAFT")"
block "bold Run next heading" "/build ${ITEM_UNBUILT}" $'Done.\n**Run next**\n1. new session\n2. `/playtest '"$ITEM_UNBUILT"$'`'
block "markdown heading, issue mark" "/build ${ITEM_UNBUILT}" $'### Run next\n- /playtest #'"$ITEM_UNBUILT"
block "other heading" "/build ${ITEM_UNBUILT}" $'## Next steps\nStart a new session and type /playtest 8.'
block "plain prose" "/build ${ITEM_UNBUILT}" $'All done. You can now run /clear and then /playtest '"$ITEM_UNBUILT"$' in the main folder.'
block "backtick between command and id" "/build ${ITEM_UNBUILT}" $'Next: `/playtest` '"$ITEM_UNBUILT"$''
block "table cell" "/build ${ITEM_UNBUILT}" $'| Run next | /playtest '"$ITEM_UNBUILT"$' |'

# Blocks: more than one stage command, even when each one is fine on its own.
block "a chain" "2 stage commands" "$(stop_block '/build '"$ITEM_UNBUILT"', then /playtest '"$ITEM_UNBUILT")"
block "a chain of good commands" "/playtest ${ITEM_READY}, /release" $'Run next\n1. /playtest '"$ITEM_READY"$'\n2. after the merge, /release'

# Report the command chain and the refused command in the same block.
incident_full=$'## planning done: #'"$ITEM_RELEASE_PARENT"$' Release review\nWhat I did\n- checked the children\n**Run next:** `/clear`, then `/playtest '"$ITEM_INCIDENT"$'`. Merge `origin/develop` first. After it lands, run `/playtest '"$ITEM_AFTER_INCIDENT"$'`, then `/release`.'
block "the full incident: chain" "${WANT_CHAIN_LENGTH} stage commands" "$incident_full"
block "the full incident: refusal in the same block" "/build ${ITEM_INCIDENT}" "$incident_full"

# block_without LABEL WANT NOTWANT MESSAGE: the hook blocks, the reason holds WANT and not NOTWANT.
block_without() {
  local got; got="$(run "$4" | jq -r 'select(.decision == "block") | .reason' 2>/dev/null)"
  case "$got" in *"$2"*) ;; *) echo "  $1: want a block naming '$2', got '${got}'"; fails=$((fails + 1)); return ;; esac
  case "$got" in *"$3"*) echo "  $1: reason must not hold '$3', got '$got'"; fails=$((fails + 1)) ;; esac
}

# Stage commands above Run next are outside the next-step instructions.
pass "a note above Run next names another item" "$(printf '## planning done: #635 Release fixes\nWhat I did\n- planned\nReview before continuing\n- do not run `/build 9` until it is approved; `/planning 9` can run any time\nRun next\n1. /clear\n2. /build 8\n')"
pass "a /release note above Run next" "$(printf '## release done: v1\nWhat I did\n- shipped; the next `/release` warns you\nRun next\n1. /clear\n2. /planning '"$ITEM_UNBUILT"'\n')"
pass "Run next says nothing, the body names a stage" "$(printf 'Item '"$ITEM_READY"': run `/build '"$ITEM_READY"'` later.\nRun next\n1. nothing: this session continues `/release` at step '"$STEP_HANDOFF"'\n')"

# Prose: no chain rule; each item's earliest stage goes through next-step.
pass "prose: planning first, then build, for one item" $'Item '"$ITEM_DRAFT"$' needs `/planning '"$ITEM_DRAFT"$'` first, then `/build '"$ITEM_DRAFT"$'`.'
pass "prose: two items, each with its own next step" $'Next, /build '"$ITEM_UNBUILT"$' in a new session, and #'"$ITEM_READY"$' can then go out through /release.'
block_without "prose: a refused stage is named, not a chain" "/planning ${ITEM_DRAFT}" "stage commands" $'Run `/build '"$ITEM_DRAFT"$'`. When it lands, run `/release` again.'
block "prose: two items, first refused" "/build ${ITEM_UNBUILT}" $'/playtest '"$ITEM_UNBUILT"$' and /playtest '"$ITEM_NEVER_BUILT"$''
block_without "prose: the block does not ask for a stop block" "/build ${ITEM_UNBUILT}" "end the turn with a stop block" $'You can run /playtest '"$ITEM_UNBUILT"$' next.'
block_without "prose: at most two items checked" "/build ${ITEM_NEVER_BUILT}" "$ITEM_INCIDENT" $'/playtest '"$ITEM_UNBUILT"$', /playtest '"$ITEM_NEVER_BUILT"$' and /playtest '"$ITEM_INCIDENT"$''

# An override that is no positive whole number falls back to the default and the hook still checks.
readonly BAD_BUDGETS="abc 0 -5 1.5"   # none is a positive whole number
for bad in $BAD_BUDGETS; do
  AGENT_KIT_NEXT_STEP_START_BUDGET_S="$bad" block "prose: start budget '$bad' falls back" "/build ${ITEM_UNBUILT}" $'You can run /playtest '"$ITEM_UNBUILT"$' next.'
done

# Second try on a chain: a line for the owner, no block.
got="$(run $'Run next\n1. /playtest '"$ITEM_UNBUILT"$', then /release' true)"
jq -e 'has("decision") | not' <<<"$got" >/dev/null 2>&1 || { echo "  chain second try: must not block, got $got"; fails=$((fails + 1)); }
[ -n "$(jq -r '.systemMessage // ""' <<<"$got" 2>/dev/null)" ] || { echo "  chain second try: want a systemMessage, got $got"; fails=$((fails + 1)); }

# Passes.
pass "playtest with a current handoff" "$(stop_block '/playtest '"$ITEM_READY")"
pass "the right next stage" "$(stop_block '/build '"$ITEM_UNBUILT")"
pass "planning has nothing to check" "$(stop_block '/planning '"$ITEM_UNBUILT")"
pass "the same command twice" $'Run next: /playtest '"$ITEM_READY"$'\n(type /playtest '"$ITEM_READY"$' in the main folder)'
pass "a stage named only above the tail" "$(printf '/playtest '"$ITEM_UNBUILT"' failed earlier.\n'; for i in $(seq "$TAIL_LINES"); do echo "line $i"; done)"
pass "path, not a command" $'Run next\n1. read kit/skills/playtest '"$ITEM_UNBUILT"$' lines'
pass "a command with no id" $'Run next: /playtest once a handoff exists'
pass "the playtest block, two-way" $'## playtest done: #N Title\n\nChange request: none (no host)\n\n**Run next**\n\n### 1. See what changed\n\nReply `overview` and I\'ll open a page in your browser that explains this change. Optional, because this change is easy to undo.\n\n### 2. Decide\n\nMerging puts a new button into develop. Production stays untouched.\n\n- `merge #N` to merge now\n- `hold` to keep it open\n\n> **If you do nothing**, it merges by itself after M quiet minutes.'
pass "the playtest block, one-way" $'**Run next**\n\n### 1. Review it first\n\n**This can\'t be fully undone:** a data migration.\n\nThe page that explains this change is open in your browser. Read it, then test the change by hand.\n\n### 2. Decide\n\nMerging puts a data change into develop.\n\n- `merge #N` to merge now\n\n> **Nothing merges by itself.** It waits for your `merge #N`.'
# a stage command in the old overview wording still reads as before: the Run next line decides, not the prose under it
block "the playtest block names a stage under Run next" "/build ${ITEM_UNBUILT}" $'**Run next**\n\n### 1. See what changed\n\nReply `overview`.\n\n1. /playtest '"$ITEM_UNBUILT"
pass "not a git folder" "$(stop_block '/playtest '"$ITEM_UNBUILT")" "$tmp"
plain="$tmp/plain"; git init -q -b main "$plain"
pass "a git repo with no agent-kit.json" "$(stop_block '/playtest '"$ITEM_UNBUILT")" "$plain"
pass "empty message" ""

# A linked worktree of the project finds the main folder's handoffs.
g worktree add -q "$tmp/wt" "$READY_BRANCH"
block "from a linked worktree" "/build ${ITEM_UNBUILT}" "$(stop_block '/playtest '"$ITEM_UNBUILT")" "$tmp/wt"

# A build with completed slice reviews still needs a handoff.
mkdir -p "$feat/$LONE_DIR"; echo "# Brief" >"$feat/$LONE_DIR/brief.md"; printf 'Verdict: merge\n' >"$feat/$LONE_DIR/review-1.md"
typed() {   # typed FILE ID...: a transcript in which the owner typed /build ID, in order
  local f="$1"; shift; : >"$f"
  for id in "$@"; do
    jq -nc --arg c "<command-name>/build</command-name>"$'\n'"<command-args>$id</command-args>" \
      '{type: "user", message: {role: "user", content: $c}}' >>"$f"
    jq -nc '{type: "assistant", message: {role: "assistant", content: [{type: "text", text: "working"}]}}' >>"$f"
  done
}
typed "$tmp/t12.jsonl" "$ITEM_LONE"
landoffer=$'Round 1 says merge. Shall I write playtest.md with Verdict: ready (owner accepted: XS or S without a playtest) and run task land?'
TRANSCRIPT="$tmp/t12.jsonl" block "build stopped before the handoff" "step ${STEP_HANDOFF}" "$landoffer"
TRANSCRIPT="$tmp/t12.jsonl" block "both problems in one reason" "/build ${ITEM_UNBUILT}" "$(stop_block '/playtest '"$ITEM_UNBUILT")"
got="$(TRANSCRIPT="$tmp/t12.jsonl" run "$(stop_block '/playtest '"$ITEM_UNBUILT")" | jq -r .reason)"
case "$got" in *"step ${STEP_HANDOFF}"*) ;; *) echo "  both problems: want step ${STEP_HANDOFF} too, got $got"; fails=$((fails + 1)) ;; esac
typed "$tmp/t7.jsonl" "$ITEM_LONE" "$ITEM_READY"
TRANSCRIPT="$tmp/t7.jsonl" pass "the last /build counts (${ITEM_READY} has a current handoff)" "$landoffer"
typed "$tmp/t99.jsonl" "$ITEM_NEVER_BUILT"
TRANSCRIPT="$tmp/t99.jsonl" pass "an item with no folder" "$landoffer"
# A later /playtest or /release ends the build check even after the build branch is deleted.
said() {   # said FILE "COMMAND ARGS"...: a transcript in which the owner typed these commands, in order
  local f="$1" c; shift; : >"$f"
  for c in "$@"; do
    jq -nc --arg c "<command-name>/${c%% *}</command-name>"$'\n'"<command-args>${c#* }</command-args>" \
      '{type: "user", message: {role: "user", content: $c}}' >>"$f"
  done
}
said "$tmp/tfc.jsonl" "build ${ITEM_LONE}" "playtest ${ITEM_LONE}"
TRANSCRIPT="$tmp/tfc.jsonl" pass "an /build before a /playtest" "$landoffer"
said "$tmp/tafter.jsonl" "playtest ${ITEM_READY}" "build ${ITEM_LONE}"
TRANSCRIPT="$tmp/tafter.jsonl" block "an /build after a /playtest still counts" "step ${STEP_HANDOFF}" "$landoffer"
# The shapes Claude Code writes: a command message line before the name, /release with no args tag, an array content.
rel='<command-message>release</command-message>'$'\n''<command-name>/release</command-name>'
said "$tmp/treal.jsonl" "build ${ITEM_LONE}"
jq -nc --arg c "$rel" '{type: "user", message: {role: "user", content: $c}}' >>"$tmp/treal.jsonl"
TRANSCRIPT="$tmp/treal.jsonl" pass "a /release with no args tag" "$landoffer"
said "$tmp/tarr.jsonl" "build ${ITEM_LONE}"
jq -nc --arg c "$rel"$'\n' '{type: "user", message: {role: "user", content: [{type: "text", text: $c}]}}' >>"$tmp/tarr.jsonl"
TRANSCRIPT="$tmp/tarr.jsonl" pass "a /release as an array text block" "$landoffer"
# A tool result that quotes a command is not the owner typing it.
said "$tmp/ttool.jsonl" "build ${ITEM_LONE}"
jq -nc --arg c "$rel" '{type: "user", message: {role: "user", content: [{type: "tool_result", tool_use_id: "x", content: $c}]}}' >>"$tmp/ttool.jsonl"
jq -nc --arg c "$rel" '{type: "assistant", message: {role: "assistant", content: [{type: "text", text: $c}]}}' >>"$tmp/ttool.jsonl"
TRANSCRIPT="$tmp/ttool.jsonl" block "a quoted /release in a tool result or reply does not count" "step ${STEP_HANDOFF}" "$landoffer"
# A typed alias (install renders one per line of BRAIN/skill-names.tsv) counts as the stage it names.
cfg="$tmp/cfg"; mkdir -p "$cfg/skills/go" "$cfg/skills/ship" "$cfg/skills/plan"
printf -- '---\nname: go\n---\n<!-- agent-kit alias-of: build -->\n' >"$cfg/skills/go/SKILL.md"
printf -- '---\nname: ship\n---\n<!-- agent-kit alias-of: playtest -->\n' >"$cfg/skills/ship/SKILL.md"
printf -- '---\nname: plan\n---\n<!-- agent-kit alias-of: planning -->\n' >"$cfg/skills/plan/SKILL.md"
said "$tmp/talias.jsonl" "go ${ITEM_LONE}"
CLAUDE_CONFIG_DIR="$cfg" TRANSCRIPT="$tmp/talias.jsonl" block "a typed alias of /build (go) counts" "step ${STEP_HANDOFF}" "$landoffer"
said "$tmp/talias2.jsonl" "build ${ITEM_LONE}" "ship ${ITEM_LONE}"
CLAUDE_CONFIG_DIR="$cfg" TRANSCRIPT="$tmp/talias2.jsonl" pass "a typed alias of /playtest ends the /build" "$landoffer"
TRANSCRIPT="$tmp/talias.jsonl" pass "without the alias skill, /go is not /build" "$landoffer"
# The hook stays quiet while background work is still running. Use the transcript shapes for launch and completion.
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
said "$tmp/tbg.jsonl" "build ${ITEM_LONE}"; bg "$tmp/tbg.jsonl" b26sbo7qt
TRANSCRIPT="$tmp/tbg.jsonl" pass "a background command still running" "$landoffer"
cp "$tmp/tbg.jsonl" "$tmp/tbgdone.jsonl"
note "$tmp/tbgdone.jsonl" $'<task-notification>\n<task-id>b26sbo7qt</task-id>\n<status>completed</status>\n</task-notification>'
TRANSCRIPT="$tmp/tbgdone.jsonl" block "a background command that finished" "step ${STEP_HANDOFF}" "$landoffer"
said "$tmp/tag.jsonl" "build ${ITEM_LONE}"; agent "$tmp/tag.jsonl" a5bbe06ddb005afd0
TRANSCRIPT="$tmp/tag.jsonl" pass "a background agent still running" "$landoffer"
note "$tmp/tag.jsonl" $'<task-notification>\n<task-id>a5bbe06ddb005afd0</task-id>\n<status>completed</status>\n<result>This agent has not reported yet: it is waiting on its own background work</result>\n</task-notification>'
TRANSCRIPT="$tmp/tag.jsonl" pass "an agent waiting on its own background work" "$landoffer"
note "$tmp/tag.jsonl" $'Another Claude session sent a message:\n<agent-message from="a5bbe06ddb005afd0">\nVerdict: merge\n</agent-message>'
TRANSCRIPT="$tmp/tag.jsonl" block "an agent that handed back" "step ${STEP_HANDOFF}" "$landoffer"
# Pending background work also suppresses the stage check when prose mentions a later /playtest.
cp "$tmp/tbg.jsonl" "$tmp/tplan.jsonl"
TRANSCRIPT="$tmp/tplan.jsonl" pass "a plan that names a later stage while waiting" $'The reviewer is running. Then you run `/playtest '"$ITEM_UNBUILT"$'` in a new session.'
# Only this turn's work counts: a task whose end the transcript never records must not switch the check off for good.
said "$tmp/told.jsonl" "build ${ITEM_LONE}"; bg "$tmp/told.jsonl" b86mgvqk1
note "$tmp/told.jsonl" $'Another Claude session sent a message:\n<agent-message from="other">\ndone\n</agent-message>'
TRANSCRIPT="$tmp/told.jsonl" block "a background command from an earlier turn" "step ${STEP_HANDOFF}" "$landoffer"
# During planning, prose can describe what the build of the same item is waiting for.
said "$tmp/tsb.jsonl" "planning ${ITEM_DRAFT}"
TRANSCRIPT="$tmp/tsb.jsonl" pass "a /planning playback names /build of the same item" $'- Q42: `/build '"$ITEM_DRAFT"$'` waits for DEMO-37.\nIs the playback right?'
TRANSCRIPT="$tmp/tsb.jsonl" block "a /planning stop block that names /build before approval" "/planning ${ITEM_DRAFT}" "$(stop_block '/build '"$ITEM_DRAFT")"
said "$tmp/tsb8.jsonl" "planning ${ITEM_UNBUILT}"
TRANSCRIPT="$tmp/tsb8.jsonl" block "a /planning of another item still checks this one" "/planning ${ITEM_DRAFT}" $'Then run `/build '"$ITEM_DRAFT"$'`.'
TRANSCRIPT="$tmp/missing.jsonl" pass "no transcript file" "$landoffer"
pass "no transcript path" "$landoffer"

# --- the old stage names are gone --------------------------------------------------------------------------------------------
# /storyboard, /implement and /final-cut are no stage commands any more: the hook neither checks nor counts them. No alias skill is
# installed here (CLAUDE_CONFIG_DIR is unset), so nothing else could map them either.
pass "old /final-cut is not a stage: no handoff, no block" "$(stop_block '/final-cut '"$ITEM_UNBUILT")"
pass "old /final-cut is not a stage: item never built, no block" "$(stop_block '/final-cut '"$ITEM_NEVER_BUILT")"
pass "old /implement is not a stage: spec in progress, no block" "$(stop_block '/implement '"$ITEM_DRAFT")"
pass "old /storyboard is not a stage" "$(stop_block '/storyboard '"$ITEM_UNBUILT")"
# /assemble and /show-me-around are old names too: no stage, and no alias maps them.
pass "old /assemble is not a stage: spec in progress, no block" "$(stop_block '/assemble '"$ITEM_DRAFT")"
pass "old /assemble is not a stage: item never built, no block" "$(stop_block '/assemble '"$ITEM_NEVER_BUILT")"
pass "old /assemble in prose is not checked" $'You can now run /assemble '"$ITEM_DRAFT"$' in a new session.'
pass "old /show-me-around is not a stage" $'Run next\n1. In this session: /show-me-around --git develop...feature/7-ready --spec docs/7.md\n2. Say "merge" here'
block_without "old /assemble does not count in a chain" "/planning ${ITEM_DRAFT}" "stage commands" $'Run next\n1. /assemble '"$ITEM_DRAFT"$', then /build '"$ITEM_DRAFT"$''
block_without "old /storyboard does not count in a chain" "/planning ${ITEM_DRAFT}" "stage commands" $'Run next\n1. /storyboard '"$ITEM_DRAFT"$', then /build '"$ITEM_DRAFT"$''
pass "an old name and /release are not a chain" $'Run next\n1. /final-cut '"$ITEM_UNBUILT"$', then /release'
pass "an old name beside a new one: only the new one is a command" $'Run next\n1. /final-cut '"$ITEM_UNBUILT"$', then /playtest '"$ITEM_READY"$''
pass "prose: an old name is not checked" $'You can now run /final-cut '"$ITEM_UNBUILT"$' in the main folder.'
pass "an old name in a table cell is not checked" $'| Run next | /final-cut '"$ITEM_UNBUILT"$' |'
# What the owner typed: an old name in the transcript is no stage.
said "$tmp/told-impl.jsonl" "implement ${ITEM_LONE}"
TRANSCRIPT="$tmp/told-impl.jsonl" pass "a typed old /implement is not /build: no item to end" "$landoffer"
said "$tmp/told-asm.jsonl" "assemble ${ITEM_LONE}"
TRANSCRIPT="$tmp/told-asm.jsonl" pass "a typed old /assemble is not /build: no item to end" "$landoffer"
said "$tmp/told-asm2.jsonl" "build ${ITEM_LONE}" "assemble ${ITEM_READY}"
TRANSCRIPT="$tmp/told-asm2.jsonl" block "a typed old /assemble does not replace a typed /build" "step ${STEP_HANDOFF}" "$landoffer"
said "$tmp/told-sma.jsonl" "build ${ITEM_LONE}" "show-me-around ${ITEM_READY}"
TRANSCRIPT="$tmp/told-sma.jsonl" block "a typed old /show-me-around does not end a typed /build" "step ${STEP_HANDOFF}" "$landoffer"
said "$tmp/told-fc2.jsonl" "build ${ITEM_LONE}" "final-cut ${ITEM_LONE}"
TRANSCRIPT="$tmp/told-fc2.jsonl" block "a typed old /final-cut does not end a typed /build" "step ${STEP_HANDOFF}" "$landoffer"
said "$tmp/told-fc3.jsonl" "final-cut ${ITEM_READY}" "build ${ITEM_LONE}"
TRANSCRIPT="$tmp/told-fc3.jsonl" block "a typed /build after an old /final-cut counts" "step ${STEP_HANDOFF}" "$landoffer"
said "$tmp/told-sb.jsonl" "storyboard ${ITEM_DRAFT}"
TRANSCRIPT="$tmp/told-sb.jsonl" block "a typed old /storyboard is not the stage running: a playback naming /build ${ITEM_DRAFT} is checked" "/planning ${ITEM_DRAFT}" $'- Q42: `/build '"$ITEM_DRAFT"$'` waits for DEMO-37.\nIs the playback right?'

# Second try: the owner sees a line, the session is not blocked again.
got="$(run "$(stop_block '/playtest '"$ITEM_UNBUILT")" true)"
jq -e 'has("decision") | not' <<<"$got" >/dev/null 2>&1 || { echo "  second try: must not block, got $got"; fails=$((fails + 1)); }
case "$(jq -r '.systemMessage // ""' <<<"$got" 2>/dev/null)" in *"/build ${ITEM_UNBUILT}"*) ;; *) echo "  second try: want a systemMessage, got $got"; fails=$((fails + 1)) ;; esac

# The third showing of the same reason ends the turn silently and logs `muted`.
readonly MUTE_AFTER=2
muted_n() { jq -s --arg p "$1" '[.[] | select(.result == "muted" and (.problem | contains($p)))] | length' "$AGENT_KIT_NEXT_STEP_LOG" 2>/dev/null; }
loud() {   # loud LABEL MESSAGE [ACTIVE]: the hook says something (a block, or a systemMessage on a second try)
  local got; got="$(run "$2" "${3:-false}")"
  [ -n "$got" ] || { echo "  $1: want output, got none"; fails=$((fails + 1)); }
}
silent() {   # silent LABEL MESSAGE [ACTIVE]: no output; run checks the exit code is 0, so the turn ends
  local got; got="$(run "$2" "${3:-false}")"
  [ -z "$got" ] || { echo "  $1: want no output, got $got"; fails=$((fails + 1)); }
}
msg_a="$(stop_block '/playtest '"$ITEM_UNBUILT")"
msg_b="$(stop_block '/build '"$ITEM_DRAFT")"
: >"$AGENT_KIT_NEXT_STEP_LOG"
SESSION=sess-one
loud "mute: first time" "$msg_a"
loud "mute: second time (the second-try warning)" "$msg_a" true
silent "mute: third time" "$msg_a"
silent "mute: fourth time, as a second try" "$msg_a" true
[ "$(muted_n "/build ${ITEM_UNBUILT}")" = "$MUTE_AFTER" ] || { echo "  mute: want $MUTE_AFTER muted log lines, got $(muted_n "/build ${ITEM_UNBUILT}")"; fails=$((fails + 1)); }
loud "mute: a different text counts on its own (1)" "$msg_b"
loud "mute: a different text counts on its own (2)" "$msg_b"
silent "mute: a different text is muted on its third" "$msg_b"
SESSION=sess-two
loud "mute: another session starts fresh" "$msg_a"
SESSION=
readonly NO_SESSION_TRIES=4
for ((k = 0; k < NO_SESSION_TRIES; k++)); do loud "mute: no session id never mutes" "$msg_a"; done
SESSION='../odd id'
loud "mute: an odd session id (1)" "$msg_a"
loud "mute: an odd session id (2)" "$msg_a"
silent "mute: an odd session id still counts" "$msg_a"
[ ! -e "$tmp/state/odd id" ] && [ ! -e "$tmp/odd id" ] || { echo "  mute: odd session id escaped the sessions folder"; fails=$((fails + 1)); }
SESSION=
# State of old sessions is removed when the hook runs.
readonly OLD_DAYS=40
oldfile="$(dirname "$AGENT_KIT_NEXT_STEP_LOG")/next-step-sessions/old-session"
mkdir -p "$(dirname "$oldfile")"
touch -t "$(date -d "-$OLD_DAYS days" +%Y%m%d%H%M 2>/dev/null || date -v-${OLD_DAYS}d +%Y%m%d%H%M)" "$oldfile"
run "$msg_a" >/dev/null
[ ! -e "$oldfile" ] || { echo "  mute: a $OLD_DAYS day old session file stays"; fails=$((fails + 1)); }

# Off switch, a log line per block, bad input fails open.
got="$(AGENT_KIT_NEXT_STEP=off run "$(stop_block '/playtest '"$ITEM_UNBUILT")")"
[ -z "$got" ] || { echo "  off switch: want no output, got $got"; fails=$((fails + 1)); }
[ -s "$AGENT_KIT_NEXT_STEP_LOG" ] || { echo "  no block log at $AGENT_KIT_NEXT_STEP_LOG"; fails=$((fails + 1)); }
out="$(printf 'not json' | bash "$here/run.sh")"; rc=$?
[ "$rc" = 0 ] && [ -z "$out" ] || { echo "  bad input: exit $rc, out '$out'"; fails=$((fails + 1)); }

# --- the parent's command: a ship command beside the first slice, and the thread handoff -------------------------------------
readonly ITEM_PARENT=20
readonly ITEM_ONE_SLICE=21
readonly ITEM_LOOPED=22
readonly ITEM_CYCLE=23
readonly ITEM_FIRST_SLICE=13
readonly NO_THREAD_PHRASE="the stage ended and no thread was opened"
readonly NO_PARENT_PHRASE="the stage ended without the parent's command"
parent_item() {   # parent_item ID BUILD-ORDER [AUTOLOOP-LINE]: an approved L item
  local d="$feat/$1-parent"; mkdir -p "$d"
  printf 'Spec: approved\n\n## Build order\n\n%s\n' "$2" >"$d/planning-handoff.md"
  printf 'Title: parent\nSize: L\n%s\n' "${3:-}" >"$d/item.md"
}
parent_item "$ITEM_PARENT" "- ${ITEM_IMPORT} Import screen"$'\n'"- ${ITEM_EXPORT} Export button | after ${ITEM_IMPORT} (x)"
parent_item "$ITEM_ONE_SLICE" "- ${ITEM_ONLY} Only one"
parent_item "$ITEM_LOOPED" "- ${ITEM_LOOP_ONE} One"$'\n'"- ${ITEM_LOOP_TWO} Two" 'Autoloop: on (owner, /planning, 2026-12-01)'
parent_item "$ITEM_CYCLE" "- ${ITEM_CYCLE_ONE} One | after ${ITEM_CYCLE_TWO} (x)"$'\n'"- ${ITEM_CYCLE_TWO} Two | after ${ITEM_CYCLE_ONE} (y)"
printf '{"thread_handoff": true}\n' >"$tmp/handoff-on.json"
printf '{"thread_handoff": false}\n' >"$tmp/handoff-off.json"
unset AGENT_KIT_LOOP
said "$tmp/tparent.jsonl" "planning ${ITEM_LONE}"
export TRANSCRIPT="$tmp/tparent.jsonl"
handoff() {   # handoff on|off: the machine setting for the cases that follow
  export AGENT_KIT_SETTINGS="$tmp/handoff-$1.json" T3CODE_THREAD_ID=thread-under-test
}
ship_pair() {   # ship_pair SIGIL SHIP ID SECOND-COMMAND: a closing message with the parent's command and one more
  printf '## planning done: #%s Title\nSize and route: L, full\nWhat I did\n- planned\nRun next\n1. /clear\n`%s%s %s` builds the full scope of #%s: all 2 slices, one change request that waits for your merge.\nSlice by slice instead: `%s` builds the first slice, Import screen.\n' \
    "$3" "$1" "$2" "$3" "$3" "$4"
}
slice_cmd="/build ${ITEM_PARENT} slice:24"

for setting in off on; do
  handoff "$setting"
  pass "handoff $setting: /approve-ship and the first slice" "$(ship_pair / approve-ship "$ITEM_PARENT" "$slice_cmd")"
  pass "handoff $setting: /auto-ship and the first slice" "$(ship_pair / auto-ship "$ITEM_PARENT" "$slice_cmd")"
  pass "handoff $setting: the Codex forms" "$(ship_pair '$' approve-ship "$ITEM_PARENT" "\$build ${ITEM_PARENT} slice:24")"
  pass "handoff $setting: /approve-ship and /planning of the same item" "$(ship_pair / approve-ship "$ITEM_PARENT" "/planning ${ITEM_PARENT}")"
  pass "handoff $setting: only the slice line" $'Run next\n1. /clear\n2. `'"$slice_cmd"$'`'
  block "handoff $setting: a chain behind the pair still blocks" "stage commands" \
    "$(ship_pair / approve-ship "$ITEM_PARENT" "$slice_cmd")"$'\nThen `/playtest '"$ITEM_PARENT"$'`.'
  block "handoff $setting: stage commands of two items still block" "stage commands" \
    $'Run next\n1. /planning '"$ITEM_UNBUILT"$'\n2. `'"$slice_cmd"$'`'
  block "handoff $setting: a slice of an unapproved item is still refused" "/planning ${ITEM_DRAFT}" \
    "$(ship_pair / approve-ship "$ITEM_DRAFT" "/build ${ITEM_DRAFT} slice:${ITEM_FIRST_SLICE}")"
done

handoff on
block "handoff on: /build with no slice still asks for a thread" "$NO_THREAD_PHRASE" $'Run next\n1. /clear\n2. `/build '"$ITEM_PARENT"$'`'
block "handoff on: /planning alone still asks for a thread" "$NO_THREAD_PHRASE" $'Run next\n1. /clear\n2. `/planning '"$ITEM_UNBUILT"$'`'

done_msg() {   # done_msg STAGE ID: a closing message with a done heading and no Run next
  printf '## %s done: #%s Title\nSize and route: L, full\nWhat I did\n- planned\n' "$1" "$2"
}
parent_done="$(done_msg planning "$ITEM_PARENT")"
block "planning done, two slices, no Run next: the parent's command is asked for" "$NO_PARENT_PHRASE" "$parent_done"
block "and the reason names the script" "kit-bin/slices/parent-command" "$parent_done"
block_without "and it asks for no thread" "$NO_PARENT_PHRASE" "$NO_THREAD_PHRASE" "$parent_done"
block_without "a single slice still asks for a thread" "$NO_THREAD_PHRASE" "$NO_PARENT_PHRASE" "$(done_msg planning "$ITEM_ONE_SLICE")"
block_without "a build order with a cycle fails open to the thread" "$NO_THREAD_PHRASE" "$NO_PARENT_PHRASE" "$(done_msg planning "$ITEM_CYCLE")"
pass "autoloop on: nothing is asked" "$(done_msg planning "$ITEM_LOOPED")"
got="$(run "$(done_msg build "$ITEM_PARENT")")"
case "$got" in *"$NO_PARENT_PHRASE"*) echo "  a build done heading asks for no parent command, got $got"; fails=$((fails + 1)) ;; esac

# Once per turn: the feedback line the first block leaves in the transcript ends the check.
cp "$tmp/tparent.jsonl" "$tmp/tparent-again.jsonl"
jq -nc --arg c "Stop hook feedback:"$'\n'"next-step: ${NO_PARENT_PHRASE}. Run kit-bin/slices/parent-command ${ITEM_PARENT}." \
  '{type: "user", isMeta: true, message: {role: "user", content: $c}}' >>"$tmp/tparent-again.jsonl"
for active_now in false true; do
  got="$(TRANSCRIPT="$tmp/tparent-again.jsonl" run "$parent_done" "$active_now")"
  case "$got" in *'"block"'*) echo "  sent back twice in one turn (stop_hook_active $active_now): $got"; fails=$((fails + 1)) ;; esac
done

handoff off
pass "handoff off: a done heading asks for nothing" "$parent_done"
handoff on
AGENT_KIT_LOOP=1 pass "in the loop: a done heading asks for nothing" "$parent_done"
# A marked branch (slices/loop-branch) in the call's folder is the loop: what AGENT_KIT_LOOP=1 silences, the mark silences.
lb="$here/../../bin/slices/loop-branch"
if [ -x "$lb" ]; then
  was="$(g branch --show-current)"
  g switch -q -c loop-work
  (cd "$repo" && "$lb" add loop-work >/dev/null 2>&1) || { echo "  loop-branch add failed"; fails=$((fails + 1)); }
  pass "a marked branch: a done heading asks for nothing" "$parent_done"
  got="$(run $'Run next\n1. /clear\n2. `/build '"$ITEM_PARENT"$'`')"
  case "$got" in *"$NO_THREAD_PHRASE"*) echo "  a marked branch still asks for a thread: $got"; fails=$((fails + 1)) ;; esac
  g switch -q "$was"
else
  echo "  marked branch: kit/bin/slices/loop-branch is missing"; fails=$((fails + 1))
fi
unset TRANSCRIPT

# --- one slice at a time (/build with the autoloop off) -----------------------------------------------------------------------
# A slice that is not the last ends the turn with no thread, whatever stands under Run next. A build done heading with no
# `slice <id>` keeps the rule above.
readonly ITEM_SLICE=13 ITEM_NEXT_SLICE=25
slice_done="## build done: #${ITEM_READY} slice ${ITEM_SLICE} Import screen"
said "$tmp/tslice.jsonl" "planning ${ITEM_LONE}"
export TRANSCRIPT="$tmp/tslice.jsonl"
handoff on
pass "a slice done, no Run next: no thread" "$slice_done"$'\nWhat I did\n- built it'
pass "a slice done, Run next nothing" "$slice_done"$'\nWhat I did\n- built it\nRun next\nnothing\nThe session that merges the last slice finishes the item.'
pass "a slice done, the next slice under Run next" "$slice_done"$'\nRun next\n1. /clear\n2. `/build '"$ITEM_READY"$' slice:'"$ITEM_NEXT_SLICE"$'`'
block "a build done with no slice still asks for a thread" "$NO_THREAD_PHRASE" "$(done_msg build "$ITEM_READY")"
block "a title that says slice is no slice heading" "$NO_THREAD_PHRASE" "## build done: #${ITEM_READY} Add the slice picker"
unset AGENT_KIT_SETTINGS T3CODE_THREAD_ID TRANSCRIPT

# The hook passes its own session id to build-ended, which needs it to know whose finish claim it is. A copy of the hook
# and the kit's scripts, with a build-ended that records what it got.
fake="$tmp/fake"; mkdir -p "$fake/hooks/next-step"
cp "$here/run.sh" "$fake/hooks/next-step/run.sh"
cp -R "$here/../../bin" "$fake/bin"
printf '#!/usr/bin/env bash\nprintf "%%s" "${AGENT_KIT_SESSION_ID:-}" >"%s/session-seen"\n' "$tmp" >"$fake/bin/gates/build-ended"
readonly HOOK_SESSION=hook-session-id
jq -nc --arg c "$repo" --arg t "$tmp/t12.jsonl" --arg s "$HOOK_SESSION" \
  '{hook_event_name: "Stop", cwd: $c, stop_hook_active: false, last_assistant_message: "done", transcript_path: $t, session_id: $s}' |
  env -u AGENT_KIT_SESSION_ID bash "$fake/hooks/next-step/run.sh" >/dev/null 2>&1
[ "$(cat "$tmp/session-seen" 2>/dev/null)" = "$HOOK_SESSION" ] || { echo "  build-ended did not get the hook's session id as AGENT_KIT_SESSION_ID"; fails=$((fails + 1)); }

[ "$fails" = 0 ] && echo "next-step: all tests pass"
exit "$fails"
