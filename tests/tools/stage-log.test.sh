#!/usr/bin/env bash
# kit/bin/stages/stage-log: one JSON row per finished kit-agent run, read from subagent transcripts under
# PROFILE/projects/*/*/subagents/agent-*.meta.json, and --report over the log.
# Fixture profile, transcripts and kit agents are made up. HOME and the config folder point into the temp dir.
source "$(dirname "$0")/../lib/lib.sh"
readonly -a MERGE_RUNS_OLD=(1 2)
readonly -a MERGE_RUNS_NEW=(3 4 5 6)
readonly RF2_DATE="2026-11-27T11:30:00.000Z"
readonly BN2_DATE="2026-11-27T13:10:00.000Z"
readonly BN3_DATE="2026-11-26T13:20:00.000Z"
readonly MATCH_SNIPPET_BYTES=300
readonly TOOL_PREFIX_LENGTH=5
readonly ITEM_PRIMARY=290
readonly A1_M1_INPUT=3
readonly A1_M1_CACHE_CREATE=1000
readonly A1_M1_OUTPUT=200
readonly A1_M2_MINUTE="03"
readonly A1_M2_INPUT=5
readonly A1_M2_CACHE_CREATE=500
readonly A1_M2_CACHE_READ=1000
readonly A1_M2_OUTPUT=300
readonly A1_USER3_MINUTE="04"
readonly A1_M3_MINUTE="06"
readonly A1_M3_INPUT=2
readonly A1_M3_CACHE_CREATE=50
readonly A1_M3_CACHE_READ=1000
readonly A1_M3_OUTPUT=150
readonly A2_INPUT=2
readonly A2_CACHE_CREATE=100
readonly A2_CACHE_READ=50
readonly A2_OUTPUT=40
readonly ITEM_PARSER=41
readonly A3_CACHE_CREATE=10
readonly A3_OUTPUT=5
readonly U1_START_MINUTE="30"
readonly U2_START_MINUTE="40"
readonly WANT_ROWS_FIRST_RUN=4
readonly WANT_A1_MINUTES=6.5
readonly WANT_A1_TOOL_USES=2
readonly WANT_A1_OUTPUT=650
readonly WANT_A1_INPUT=10
readonly WANT_A1_CACHE_READ=2000
readonly WANT_A1_CACHE_CREATE=1550
readonly WANT_A1_CONTEXT_PEAK=1505
readonly WANT_A2_MINUTES=1.5
readonly WANT_A2_CONTEXT_PEAK=152
readonly WANT_A3_MINUTES=1.7
readonly WANT_A4_MINUTES=0.1
readonly WANT_ROWS_AFTER_U1=5
readonly WANT_U1_MINUTES=0.3
readonly SEED_R1_MINUTES=2.0
readonly SEED_R1_CONTEXT=1000
readonly SEED_R1_OUTPUT=100
readonly SEED_R2_MINUTES=10.0
readonly SEED_R2_CONTEXT=9000
readonly SEED_R2_OUTPUT=200
readonly SEED_R3_MINUTES=4.0
readonly SEED_R3_CONTEXT=5000
readonly SEED_R3_OUTPUT=300
readonly SEED_B1_MINUTES=7.5
readonly SEED_B1_CONTEXT=20000
readonly SEED_B1_OUTPUT=50
readonly SEED_T1_MINUTES=3.0
readonly SEED_T1_CONTEXT=7000
readonly SEED_T1_OUTPUT=70
readonly WANT_REVIEWER_RUNS=3
readonly WANT_REVIEWER_MEDIAN_MINUTES=4
readonly WANT_REVIEWER_MEDIAN_CONTEXT=5000
readonly WANT_REVIEWER_OUTPUT_TOTAL=600
readonly WANT_BUILDER_MINUTES_WHOLE=7
readonly WANT_BUILDER_CONTEXT=20000
readonly WANT_BUILDER_OUTPUT=50
readonly WANT_TESTAUTHOR_MINUTES_WHOLE=3
readonly WANT_TESTAUTHOR_CONTEXT=7000
readonly WANT_TESTAUTHOR_OUTPUT=70
readonly WANT_NEWEST_REVIEWER_OUTPUT=300
readonly WANT_CHECKED_ALL=6
readonly WANT_REFUTED_ALL=2
readonly WANT_REFUSED_ALL=3
readonly ADDED_CHECKED=4   # the pass, two fail and pass-recorded rows added with load keys
readonly ADDED_REFUTED=2
readonly ADDED_REFUSED=1
readonly ROW_WITH_LOAD='{waited_s: 0, ran_s: 12, load_start: 1.5, load_end: 8.25, cpus: 4}'
readonly ROW_NULL_LOAD='{waited_s: 0, ran_s: null, load_start: null, load_end: null, cpus: null}'
readonly WANT_CHECKED_SINCE_27=3
readonly WANT_REFUSED_SINCE_27=2
readonly WANT_CHECKED_SINCE_26=5
readonly MALFORMED_HEAD_LINES=4
readonly MALFORMED_TAIL_FROM=5
readonly ARGS_BEFORE_FLAGS=2
readonly FRICTION_WORDS=90
readonly WANT_RESULT_RUNS=38
readonly ITEM_RV2=319
readonly ITEM_RV3=338
readonly WANT_FRICTION_MIN_LENGTH=199
readonly WANT_FRICTION_MAX_LENGTH=200
readonly WANT_TE1_TOOL_ERRORS=2
readonly WANT_AGENT_SHA_PROFA="054574932785"
readonly WANT_PROFILE_ROWS=4
readonly ITEM_REBUILD_FIX_FIRST=52
readonly ITEM_REBUILD_UNFINISHED=53
readonly STALE_TOOL_ERRORS=9
readonly WANT_REBUILD_ROWS=5
readonly DESC_FILL_LENGTH=80
readonly WANT_FIX_FIRST_PCT_ALL=25
readonly WANT_FLAGS_MERGE_RUNS=6
readonly WANT_FLAGS_FIX_FIRST_RUNS=2
readonly WANT_FLAGS_REVIEWER_NO_ROUND=3
readonly WANT_FLOG_REVIEWER_RUNS=9
readonly WANT_FIX_FIRST_PCT_SINCE=33
readonly WANT_FLAGGED_RUNS=6
readonly FLAGS_DESC_KEPT=80
readonly WANT_FLAGGED_SINCE=5
readonly SECONDS_PER_MINUTE=60
readonly ITEM_ST1=60
readonly ST1_START_AGO=45
readonly ST1_TEXT_AGO=41
readonly ST1_IDLE=40
readonly ITEM_ST2=61
readonly ST2_START_AGO=30
readonly ST2_IDLE=20
readonly ITEM_FR1X=62
readonly FR1X_START_AGO=6
readonly FR1X_IDLE=3
readonly ITEM_FIN1=63
readonly LONG_AGO_START=110
readonly LONG_AGO_LAST=100
readonly ITEM_GP1=64
readonly WANT_ST1_IDLE_BELOW=39
readonly WANT_ST1_IDLE_ABOVE=41
readonly WANT_ST2_IDLE_BELOW=19
readonly WANT_ST2_IDLE_ABOVE=21
readonly IDLE_BETWEEN_RUNS=30
readonly IDLE_BELOW_FRESH=2
readonly ITEM_MI1=80
readonly MI1_START_AGO=3010
readonly MI1_IDLE=3000
readonly ITEM_MI2=81
readonly MI2_START_AGO=100
readonly MI2_IDLE=40
readonly ITEM_MI3=82
readonly MI3_START_AGO=1500
readonly MI3_IDLE=1450
readonly ITEM_MI4=83
readonly MI4_START_AGO=1400
readonly MI4_IDLE=1380
readonly ITEM_MI5=84
readonly MI5_START_AGO=50
readonly MI5_IDLE=33
readonly MAX_IDLE_LONG=4000
readonly MAX_IDLE_SHORT=100
readonly IDLE_WINDOW_FROM=36
readonly MAX_IDLE_WINDOW_TO=45
readonly MAX_IDLE_WINDOW2_TO=36
readonly WANT_DEFAULT_MAX_IDLE=1440
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME"
unset CLAUDE_CONFIG_DIR AGENT_KIT_STAGE_LOG AGENT_KIT_PROJECT AGENT_KIT_CHECK_LOG

# A fake kit next to the script: kit agents are the names of kit/agents/*.md beside it.
kit="$tmp/kit"; mkdir -p "$kit/bin" "$kit/agents"
cp -R "$src"/kit/bin/. "$kit/bin/"
for n in test-author reviewer builder brief-reader; do printf -- '---\nname: %s\ndescription: x\n---\nBody.\n' "$n" >"$kit/agents/$n.md"; done
sl="$kit/bin/stages/stage-log"

prof="$tmp/prof"; mkdir -p "$prof"
log="$tmp/state/deeper/stages.jsonl"   # its folder does not exist yet

matches() {   # matches LABEL REGEX TEXT: extended regex somewhere in TEXT
  grep -qE -- "$2" <<<"$3" || { echo "  $1: output lacks /$2/: $(head -c "$MATCH_SNIPPET_BYTES" <<<"$3")"; fails=$((fails+1)); }
}

# --- fixture builders ------------------------------------------------------------
agent_dir() { echo "$prof/projects/$1/$2/subagents"; }   # agent_dir PROJECT SESSION
meta() {   # meta PROJECT SESSION ID JSON
  mkdir -p "$(agent_dir "$1" "$2")"; printf '%s\n' "$4" >"$(agent_dir "$1" "$2")/agent-$3.meta.json"
  : >>"$(agent_dir "$1" "$2")/agent-$3.jsonl"
}
tr_user() { jq -nc --arg t "$1" '{type: "user", timestamp: $t, message: {role: "user", content: "go"}}'; }   # tr_user TS
tr_asst() {   # tr_asst TS MSGID MODEL IN CACHE_CREATE CACHE_READ OUT BLOCK ; BLOCK is "text", "tool:ID" or "bash:ID:COMMAND"; MODEL "" means none
  jq -nc --arg t "$1" --arg id "$2" --arg m "$3" --argjson i "$4" --argjson cc "$5" --argjson cr "$6" --argjson o "$7" --arg b "$8" '
    {type: "assistant", timestamp: $t,
     message: ({id: $id, role: "assistant",
       content: [if ($b | startswith("tool:")) then {type: "tool_use", id: ($b | .['"$TOOL_PREFIX_LENGTH"':]), name: "Bash", input: {}}
                 elif ($b | startswith("bash:")) then ($b | .['"$TOOL_PREFIX_LENGTH"':] | split(":")) as $p | {type: "tool_use", id: $p[0], name: "Bash", input: {command: ($p[1:] | join(":"))}}
                 else {type: "text", text: "ok"} end],
       usage: {input_tokens: $i, cache_creation_input_tokens: $cc, cache_read_input_tokens: $cr, output_tokens: $o}}
       + (if $m == "" then {} else {model: $m} end))}'
}
transcript() { cat >"$(agent_dir "$1" "$2")/agent-$3.jsonl"; }   # transcript PROJECT SESSION ID < lines

# a1: test-author, "#290 r1 tests". One API message (m1) is written as two assistant lines with the same id and usage.
meta -fix-a sess-1 a1 '{"agentType":"test-author","description":"#'"$ITEM_PRIMARY"' r1 tests","finished":true}'
{
  echo '{"type":"api-request-blob","timestamp":null}'
  echo '{"type":"api-request-shape"}'
  tr_user 2026-11-27T10:00:00.000Z
  tr_asst 2026-11-27T10:00:05.000Z m1 claude-sonnet-5-5 "$A1_M1_INPUT" "$A1_M1_CACHE_CREATE" 0 "$A1_M1_OUTPUT" text
  tr_asst 2026-11-27T10:00:06.000Z m1 claude-sonnet-5-5 "$A1_M1_INPUT" "$A1_M1_CACHE_CREATE" 0 "$A1_M1_OUTPUT" tool:t1
  tr_user 2026-11-27T10:01:00.000Z
  tr_asst 2026-11-27T10:"$A1_M2_MINUTE":00.000Z m2 claude-sonnet-5-5 "$A1_M2_INPUT" "$A1_M2_CACHE_CREATE" "$A1_M2_CACHE_READ" "$A1_M2_OUTPUT" tool:t2
  tr_user 2026-11-27T10:"$A1_USER3_MINUTE":00.000Z
  tr_asst 2026-11-27T10:"$A1_M3_MINUTE":30.000Z m3 claude-sonnet-5-5 "$A1_M3_INPUT" "$A1_M3_CACHE_CREATE" "$A1_M3_CACHE_READ" "$A1_M3_OUTPUT" text
} | transcript -fix-a sess-1 a1
# a2: reviewer, "TICKET-12 r2 review", another project and session; meta model only a fallback.
meta -fix-b sess-2 a2 '{"agentType":"reviewer","description":"TICKET-12 r2 review","model":"fable","finished":true}'
{
  tr_user 2026-11-26T08:00:00.000Z
  tr_asst 2026-11-26T08:01:30.000Z n1 claude-fable-5-2 "$A2_INPUT" "$A2_CACHE_CREATE" "$A2_CACHE_READ" "$A2_OUTPUT" text
} | transcript -fix-b sess-2 a2
# a3: builder, an item and no round; no model in the transcript, so the meta model is used.
meta -fix-a sess-1 a3 '{"agentType":"builder","description":"#'"$ITEM_PARSER"' build the parser","model":"sonnet","finished":true}'
{
  tr_user 2026-11-27T09:00:00.000Z
  tr_asst 2026-11-27T09:01:40.000Z p1 "" 1 "$A3_CACHE_CREATE" 0 "$A3_OUTPUT" "bash:pt1:.claude/skills/verify-notes/scripts/drive http GET /notes"
} | transcript -fix-a sess-1 a3
# a4: brief-reader, neither item nor round.
meta -fix-a sess-1 a4 '{"agentType":"brief-reader","description":"Read the brief cold","finished":true}'
{
  tr_user 2026-11-27T11:00:00.000Z
  tr_asst 2026-11-27T11:00:05.000Z q1 claude-sonnet-5-5 1 1 1 1 text
} | transcript -fix-a sess-1 a4
# Not kit agents: skipped however finished.
meta -fix-a sess-1 g1 '{"agentType":"general-purpose","description":"#'"$ITEM_PRIMARY"' r1 something else","finished":true}'
{ tr_user 2026-11-27T12:00:00.000Z; tr_asst 2026-11-27T12:00:10.000Z g1m general-model 1 1 1 1 text; } | transcript -fix-a sess-1 g1
# Nor is a file with more than one object.
meta -fix-a sess-1 g2 '{"agentType":"builder","description":"#'"$ITEM_PRIMARY"' r1 build","finished":true} {"finished":true}'
{ tr_user 2026-11-27T12:00:00.000Z; tr_asst 2026-11-27T12:00:10.000Z g2m general-model 1 1 1 1 text; } | transcript -fix-a sess-1 g2
# Unfinished: no finished key, and finished false.
meta -fix-a sess-1 u1 '{"agentType":"builder","description":"#'"$ITEM_PRIMARY"' r1 build"}'
{ tr_user 2026-11-27T12:"$U1_START_MINUTE":00.000Z; tr_asst 2026-11-27T12:"$U1_START_MINUTE":20.000Z u1m claude-sonnet-5-5 1 1 1 1 text; } | transcript -fix-a sess-1 u1
meta -fix-a sess-1 u2 '{"agentType":"reviewer","description":"#'"$ITEM_PRIMARY"' r1 review","finished":false}'
{ tr_user 2026-11-27T12:"$U2_START_MINUTE":00.000Z; tr_asst 2026-11-27T12:"$U2_START_MINUTE":20.000Z u2m claude-sonnet-5-5 1 1 1 1 text; } | transcript -fix-a sess-1 u2

row() { jq -c --arg id "$1" 'select(.agent_id == $id)' "$log"; }   # row ID: that run's row
field_is() {   # field_is LABEL ID JQ-EXPR (must be true for the row)
  local label="$1" id="$2" expr="$3" r; r="$(row "$id")"
  [ -n "$r" ] && jq -e "$expr" >/dev/null <<<"$r" || { echo "  $label: row for $id fails '$expr': ${r:-no row}"; fails=$((fails+1)); }
}

# --- first run ----------------------------------------------------------------------------
out="$("$sl" --profile "$prof" --log "$log" 2>&1)"; rc=$?; check "first run" 0 "$rc"
[ -f "$log" ] || { echo "  no log written at $log"; fails=$((fails+1)); }
check "four finished kit runs logged" "$WANT_ROWS_FIRST_RUN" "$(jq -s 'length' "$log" 2>/dev/null || echo bad)"
ids="$(jq -r .agent_id "$log" 2>/dev/null | LC_ALL=C sort | tr '\n' ' ')"
[ "$ids" = "a1 a2 a3 a4 " ] || { echo "  logged agent ids: '$ids' (want a1 a2 a3 a4)"; fails=$((fails+1)); }

field_is "a1 identity" a1 '.agent == "test-author" and .project == "-fix-a" and .session == "sess-1" and .description == "#'"$ITEM_PRIMARY"' r1 tests"'
field_is "a1 date" a1 '.date | startswith("2026-11-27")'
field_is "a1 item and round" a1 '.item == "#'"$ITEM_PRIMARY"'" and .round == "r1"'
field_is "a1 model from the transcript" a1 '.model == "claude-sonnet-5-5"'
field_is "a1 minutes (first to last timestamp, nulls skipped)" a1 '.minutes == '"$WANT_A1_MINUTES"
field_is "a1 tool uses" a1 '.tool_uses == '"$WANT_A1_TOOL_USES"
field_is "a1 duplicate message id counted once: output" a1 '.output_tokens == '"$WANT_A1_OUTPUT"
field_is "a1 duplicate message id counted once: input" a1 '.input_tokens == '"$WANT_A1_INPUT"
field_is "a1 cache read" a1 '.cache_read_tokens == '"$WANT_A1_CACHE_READ"
field_is "a1 cache creation" a1 '.cache_creation_tokens == '"$WANT_A1_CACHE_CREATE"
field_is "a1 context peak is the max over messages" a1 '.context_peak == '"$WANT_A1_CONTEXT_PEAK"

field_is "a2 ticket item and round" a2 '.item == "TICKET-12" and .round == "r2" and .agent == "reviewer"'
field_is "a2 other project and session" a2 '.project == "-fix-b" and .session == "sess-2" and (.date | startswith("2026-11-26"))'
field_is "a2 transcript model beats the meta model" a2 '.model == "claude-fable-5-2"'
field_is "a2 numbers" a2 '.minutes == '"$WANT_A2_MINUTES"' and .tool_uses == 0 and .output_tokens == '"$A2_OUTPUT"' and .input_tokens == '"$A2_INPUT"' and .cache_read_tokens == '"$A2_CACHE_READ"' and .cache_creation_tokens == '"$A2_CACHE_CREATE"' and .context_peak == '"$WANT_A2_CONTEXT_PEAK"

field_is "a3 item without round" a3 '.item == "#'"$ITEM_PARSER"'" and .round == null'
field_is "a3 meta model is the fallback" a3 '.model == "sonnet"'
field_is "a3 minutes to one decimal" a3 '.minutes == '"$WANT_A3_MINUTES"
field_is "a3 called a verify script" a3 '.verify == true'
field_is "a1 did not" a1 '.verify == false'

field_is "a4 no item, no round" a4 '.item == null and .round == null and .agent == "brief-reader"'
field_is "a4 minutes" a4 '.minutes == '"$WANT_A4_MINUTES"
# every row carries the new fields, key present even when null. No result text in these transcripts.
for id in a1 a2 a3 a4; do
  field_is "$id has the result fields" "$id" 'has("result") and has("friction") and has("flags") and has("profile") and has("tool_errors") and has("kit_rev") and has("agent_sha")'
done
field_is "a1 profile is the folder's basename, never a path" a1 '.profile == "prof" and .tool_errors == 0 and .result == null and .friction == null'
field_is "a1 has an item and a round, no result" a1 '.flags == ["no-result"]'
field_is "a4 has no item and no round" a4 '(.flags | index("no-item") != null) and (.flags | index("no-round") != null)'
field_is "a3 has an item but no round" a3 '(.flags | index("no-item") == null) and (.flags | index("no-round") != null)'

for id in g1 u1 u2; do
  [ -z "$(row "$id")" ] || { echo "  $id was logged but should be skipped"; fails=$((fails+1)); }
done

# --- idempotent -----------------------------------------------------------------------------
before="$(cat "$log")"
out="$("$sl" --profile "$prof" --log "$log" 2>&1)"; rc=$?; check "second run" 0 "$rc"
[ "$before" = "$(cat "$log")" ] || { echo "  second run changed the log"; fails=$((fails+1)); }

# --- an unfinished run is picked up on a later run, once finished ---------------------------------------
meta -fix-a sess-1 u1 '{"agentType":"builder","description":"#'"$ITEM_PRIMARY"' r1 build","finished":true}'
out="$("$sl" --profile "$prof" --log "$log" 2>&1)"; rc=$?; check "run after u1 finished" 0 "$rc"
check "u1 picked up" "$WANT_ROWS_AFTER_U1" "$(jq -s 'length' "$log" 2>/dev/null || echo bad)"
field_is "u1 row" u1 '.agent == "builder" and .item == "#'"$ITEM_PRIMARY"'" and .round == "r1" and .minutes == '"$WANT_U1_MINUTES"
[ "$(head -n "$WANT_ROWS_FIRST_RUN" "$log")" = "$before" ] || { echo "  earlier rows changed when u1 was added"; fails=$((fails+1)); }
out="$("$sl" --profile "$prof" --log "$log" 2>&1)"
check "no duplicate after u1" "$WANT_ROWS_AFTER_U1" "$(jq -s 'length' "$log" 2>/dev/null || echo bad)"

# --- defaults: config folder, log location ---------------------------------------------------------------
dlog="$tmp/envlog.jsonl"
CLAUDE_CONFIG_DIR="$prof" AGENT_KIT_STAGE_LOG="$dlog" "$sl" >/dev/null 2>&1; rc=$?; check "env defaults" 0 "$rc"
check "profile and log from the environment" "$WANT_ROWS_AFTER_U1" "$(jq -s 'length' "$dlog" 2>/dev/null || echo bad)"
mkdir -p "$HOME/.claude"; cp -R "$prof/projects" "$HOME/.claude/projects"
"$sl" >/dev/null 2>&1; rc=$?; check "home defaults" 0 "$rc"
check "default profile $HOME/.claude and default log under $HOME/.local/state/agent-kit" "$WANT_ROWS_AFTER_U1" "$(jq -s 'length' "$HOME/.local/state/agent-kit/stages.jsonl" 2>/dev/null || echo bad)"
rm -rf "$HOME/.claude" "$HOME/.local"

# --- report ---------------------------------------------------------------------------------------------------
# Seeded log, empty profile: three reviewer runs on one model, one builder on another, one old test-author run.
empty="$tmp/emptyprof"; mkdir -p "$empty"
rlog="$tmp/report.jsonl"
seed() {   # seed ID AGENT MODEL DATE MINUTES CONTEXT OUT
  jq -nc --arg id "$1" --arg a "$2" --arg m "$3" --arg d "$4" --argjson mi "$5" --argjson c "$6" --argjson o "$7" \
    '{agent_id: $id, date: $d, project: "-fix", session: "s", agent: $a, model: $m, description: "d", item: null, round: null,
      minutes: $mi, tool_uses: 1, output_tokens: $o, input_tokens: 1, cache_read_tokens: 1, cache_creation_tokens: 1, context_peak: $c}' >>"$rlog"
}
seed r1 reviewer claude-fable-5-2 2026-11-26T09:00:00.000Z "$SEED_R1_MINUTES" "$SEED_R1_CONTEXT" "$SEED_R1_OUTPUT"
seed r2 reviewer claude-fable-5-2 2026-11-26T10:00:00.000Z "$SEED_R2_MINUTES" "$SEED_R2_CONTEXT" "$SEED_R2_OUTPUT"
seed r3 reviewer claude-fable-5-2 2026-11-27T10:00:00.000Z "$SEED_R3_MINUTES" "$SEED_R3_CONTEXT" "$SEED_R3_OUTPUT"
seed b1 builder claude-sonnet-5-5 2026-11-27T11:00:00.000Z "$SEED_B1_MINUTES" "$SEED_B1_CONTEXT" "$SEED_B1_OUTPUT"
seed t1 test-author claude-sonnet-5-5 2026-11-20T11:00:00.000Z "$SEED_T1_MINUTES" "$SEED_T1_CONTEXT" "$SEED_T1_OUTPUT"
jq -c 'if .agent_id == "b1" then .verify = true else . end' "$rlog" >"$rlog.tmp" && mv "$rlog.tmp" "$rlog"
rbefore="$(cat "$rlog")"
out="$("$sl" --profile "$empty" --log "$rlog" --report 2>&1)"; rc=$?; check "report" 0 "$rc"
# columns: agent, model, runs, median minutes, median context_peak, total output tokens
matches "reviewer row" 'reviewer +claude-fable-5-2 +'"$WANT_REVIEWER_RUNS"' +'"$WANT_REVIEWER_MEDIAN_MINUTES"'(\.0)? +'"$WANT_REVIEWER_MEDIAN_CONTEXT"' +'"$WANT_REVIEWER_OUTPUT_TOTAL"'( |$)' "$out"
matches "builder row" 'builder +claude-sonnet-5-5 +1 +'"$WANT_BUILDER_MINUTES_WHOLE"'\.5 +'"$WANT_BUILDER_CONTEXT"' +'"$WANT_BUILDER_OUTPUT"'( |$)' "$out"
matches "test-author row" 'test-author +claude-sonnet-5-5 +1 +'"$WANT_TESTAUTHOR_MINUTES_WHOLE"'(\.0)? +'"$WANT_TESTAUTHOR_CONTEXT"' +'"$WANT_TESTAUTHOR_OUTPUT"'( |$)' "$out"
matches "verify-runs counts rows with verify" 'builder +claude-sonnet-5-5 +1 +'"$WANT_BUILDER_MINUTES_WHOLE"'\.5 +'"$WANT_BUILDER_CONTEXT"' +'"$WANT_BUILDER_OUTPUT"' +1$' "$out"
matches "verify-runs is 0 without the field" 'reviewer +claude-fable-5-2 +'"$WANT_REVIEWER_RUNS"' +'"$WANT_REVIEWER_MEDIAN_MINUTES"'(\.0)? +'"$WANT_REVIEWER_MEDIAN_CONTEXT"' +'"$WANT_REVIEWER_OUTPUT_TOTAL"' +0$' "$out"
[ "$rbefore" = "$(cat "$rlog")" ] || { echo "  --report changed the log"; fails=$((fails+1)); }
out="$("$sl" --profile "$empty" --log "$rlog" --report --since 2026-11-27 2>&1)"; rc=$?; check "report --since" 0 "$rc"
matches "since keeps only the newest reviewer run" 'reviewer +claude-fable-5-2 +1 +'"$WANT_REVIEWER_MEDIAN_MINUTES"'(\.0)? +'"$WANT_REVIEWER_MEDIAN_CONTEXT"' +'"$WANT_NEWEST_REVIEWER_OUTPUT"'( |$)' "$out"
matches "since keeps the builder" 'builder +claude-sonnet-5-5 +1 +'"$WANT_BUILDER_MINUTES_WHOLE"'\.5 +'"$WANT_BUILDER_CONTEXT"' +'"$WANT_BUILDER_OUTPUT"'( |$)' "$out"
lacks "since drops the old run" "test-author" "$out"

# --- done-claims line (#213): read from the check log written by check-commit --------------------------------------------
# $AGENT_KIT_CHECK_LOG, else ~/.local/state/agent-kit/checks.jsonl. One extra line after the table:
#   done-claims checked: N, refuted: M (fail), refused: R      N = pass + pass-recorded + pass-adapter + fail, M = fail, R = refused
clog="$tmp/checks.jsonl"
crow() {   # crow TS RESULT REASON(or null)
  jq -nc --arg ts "$1" --arg r "$2" --arg why "$3" \
    '{ts: $ts, repo: "kitrepo", sha: "0123456789abcdef0123456789abcdef01234567", result: $r, reason: (if $why == "null" then null else $why end)}' >>"$clog"
}
crow 2026-11-20T09:00:00Z pass null
crow 2026-11-26T09:00:00Z pass-recorded null
crow 2026-11-26T10:00:00Z fail null
crow 2026-11-26T11:00:00Z refused head-mismatch
crow 2026-11-27T09:00:00Z pass-adapter null
crow 2026-11-27T10:00:00Z fail null
crow 2026-11-27T11:00:00Z refused dirty-tree
crow 2026-11-27T12:00:00Z refused no-check-key
crow 2026-11-27T13:00:00Z pass null
cbefore="$(cat "$clog")"
last_line() { tail -n 1 <<<"$1"; }

out="$(AGENT_KIT_CHECK_LOG="$clog" "$sl" --profile "$empty" --log "$rlog" --report 2>&1)"; rc=$?; check "report with a check log" 0 "$rc"
[ "$(last_line "$out")" = "done-claims checked: ${WANT_CHECKED_ALL}, refuted: ${WANT_REFUTED_ALL} (fail), refused: ${WANT_REFUSED_ALL}" ] || { echo "  done-claims line is not the last line, or wrong: '$(last_line "$out")'"; fails=$((fails+1)); }
matches "table still printed" 'reviewer +claude-fable-5-2 +'"$WANT_REVIEWER_RUNS"' +'"$WANT_REVIEWER_MEDIAN_MINUTES"'(\.0)? +'"$WANT_REVIEWER_MEDIAN_CONTEXT"' +'"$WANT_REVIEWER_OUTPUT_TOTAL"' +0$' "$out"
[ "$(grep -c '^done-claims' <<<"$out")" = 1 ] || { echo "  want exactly one done-claims line"; fails=$((fails+1)); }
lacks "a log is present: not 'no log'" "done-claims: no log" "$out"
[ "$cbefore" = "$(cat "$clog")" ] || { echo "  --report changed the check log"; fails=$((fails+1)); }

out="$(AGENT_KIT_CHECK_LOG="$clog" "$sl" --profile "$empty" --log "$rlog" --report --since 2026-11-27 2>&1)"; rc=$?; check "report --since, check log" 0 "$rc"
[ "$(last_line "$out")" = "done-claims checked: ${WANT_CHECKED_SINCE_27}, refuted: 1 (fail), refused: ${WANT_REFUSED_SINCE_27}" ] || { echo "  --since 2026-11-27: '$(last_line "$out")'"; fails=$((fails+1)); }
out="$(AGENT_KIT_CHECK_LOG="$clog" "$sl" --profile "$empty" --log "$rlog" --report --since 2026-11-26 2>&1)"
[ "$(last_line "$out")" = "done-claims checked: ${WANT_CHECKED_SINCE_26}, refuted: ${WANT_REFUTED_ALL} (fail), refused: ${WANT_REFUSED_ALL}" ] || { echo "  --since 2026-11-26 (rows at that date are kept): '$(last_line "$out")'"; fails=$((fails+1)); }
# A malformed line in the check log is skipped (like `fromjson?` in the transcript reader): the good rows are still
# counted, the line is still printed, exit 0. A garbage line in the middle and a truncated last line (a write cut short).
mlog="$tmp/checks-malformed.jsonl"
{ head -n "$MALFORMED_HEAD_LINES" "$clog"; echo 'this is not json {'; tail -n +"$MALFORMED_TAIL_FROM" "$clog"; printf '{"ts": "2026-11-27T14:00:00Z", "result": "pa'; } >"$mlog"
out="$(AGENT_KIT_CHECK_LOG="$mlog" "$sl" --profile "$empty" --log "$rlog" --report 2>&1)"; rc=$?; check "report, malformed check log line" 0 "$rc"
[ "$(last_line "$out")" = "done-claims checked: ${WANT_CHECKED_ALL}, refuted: ${WANT_REFUTED_ALL} (fail), refused: ${WANT_REFUSED_ALL}" ] || { echo "  malformed check log line: '$(last_line "$out")'"; fails=$((fails+1)); }
matches "malformed check log: table still printed" 'builder +claude-sonnet-5-5 +1 +'"$WANT_BUILDER_MINUTES_WHOLE"'\.5 +'"$WANT_BUILDER_CONTEXT"' +'"$WANT_BUILDER_OUTPUT"' +1$' "$out"
out="$(AGENT_KIT_CHECK_LOG="$mlog" "$sl" --profile "$empty" --log "$rlog" --report --since 2026-11-27 2>&1)"; rc=$?; check "report --since, malformed check log line" 0 "$rc"
[ "$(last_line "$out")" = "done-claims checked: ${WANT_CHECKED_SINCE_27}, refuted: 1 (fail), refused: ${WANT_REFUSED_SINCE_27}" ] || { echo "  malformed check log line with --since: '$(last_line "$out")'"; fails=$((fails+1)); }
out="$(AGENT_KIT_CHECK_LOG="$mlog" "$sl" --profile "$empty" --log "$tmp/missing-stages.jsonl" --report 2>&1)"; rc=$?; check "no stage log, malformed check log line" 0 "$rc"
contains "no stage log, malformed check log line: done-claims line" "done-claims checked: ${WANT_CHECKED_ALL}, refuted: ${WANT_REFUTED_ALL} (fail), refused: ${WANT_REFUSED_ALL}" "$out"
# GUESS (not in the brief): a check log that exists but has no row in range prints zeros, not "no log".
out="$(AGENT_KIT_CHECK_LOG="$clog" "$sl" --profile "$empty" --log "$rlog" --report --since 2026-12-01 2>&1)"
[ "$(last_line "$out")" = "done-claims checked: 0, refuted: 0 (fail), refused: 0" ] || { echo "  --since after every row: '$(last_line "$out")'"; fails=$((fails+1)); }

# no stage log, check log present: the line still prints
out="$(AGENT_KIT_CHECK_LOG="$clog" "$sl" --profile "$empty" --log "$tmp/missing-stages.jsonl" --report 2>&1)"; rc=$?; check "report with no stage log" 0 "$rc"
contains "no stage log: done-claims line" "done-claims checked: ${WANT_CHECKED_ALL}, refuted: ${WANT_REFUTED_ALL} (fail), refused: ${WANT_REFUSED_ALL}" "$out"
out="$(AGENT_KIT_CHECK_LOG="$clog" "$sl" --profile "$empty" --log "$tmp/missing-stages.jsonl" --report --since 2026-11-27 2>&1)"
contains "no stage log, --since: done-claims line" "done-claims checked: ${WANT_CHECKED_SINCE_27}, refuted: 1 (fail), refused: ${WANT_REFUSED_SINCE_27}" "$out"

# rows with the run time and load keys (#286), numbers or null, count like old rows
llog="$tmp/checks-load.jsonl"; cp "$clog" "$llog"
load_row() {   # load_row TS RESULT LOAD-KEYS-JSON
  jq -nc --arg ts "$1" --arg r "$2" "{ts: \$ts, repo: \"kitrepo\", sha: \"0123456789abcdef0123456789abcdef01234567\", result: \$r, reason: null} + $3" >>"$llog"
}
load_row 2026-11-27T14:00:00Z pass "$ROW_WITH_LOAD"
load_row 2026-11-27T15:00:00Z fail "$ROW_WITH_LOAD"
load_row 2026-11-27T16:00:00Z fail "$ROW_NULL_LOAD"
load_row 2026-11-27T17:00:00Z refused "$ROW_NULL_LOAD"
load_row 2026-11-27T18:00:00Z pass-recorded "$ROW_NULL_LOAD"
out="$(AGENT_KIT_CHECK_LOG="$llog" "$sl" --profile "$empty" --log "$rlog" --report 2>&1)"; rc=$?; check "report, old, new and null rows" 0 "$rc"
[ "$(last_line "$out")" = "done-claims checked: $((WANT_CHECKED_ALL + ADDED_CHECKED)), refuted: $((WANT_REFUTED_ALL + ADDED_REFUTED)) (fail), refused: $((WANT_REFUSED_ALL + ADDED_REFUSED))" ] || { echo "  old, new and null rows: '$(last_line "$out")'"; fails=$((fails+1)); }

# no check log: a fixed line
out="$(AGENT_KIT_CHECK_LOG="$tmp/no-such-checks.jsonl" "$sl" --profile "$empty" --log "$rlog" --report 2>&1)"; rc=$?; check "report with no check log" 0 "$rc"
[ "$(last_line "$out")" = "done-claims: no log" ] || { echo "  no check log: '$(last_line "$out")'"; fails=$((fails+1)); }
matches "no check log: table still printed" 'builder +claude-sonnet-5-5 +1 +'"$WANT_BUILDER_MINUTES_WHOLE"'\.5 +'"$WANT_BUILDER_CONTEXT"' +'"$WANT_BUILDER_OUTPUT"' +1$' "$out"

# default check log: ~/.local/state/agent-kit/checks.jsonl when AGENT_KIT_CHECK_LOG is unset
mkdir -p "$HOME/.local/state/agent-kit"; cp "$clog" "$HOME/.local/state/agent-kit/checks.jsonl"
out="$("$sl" --profile "$empty" --log "$rlog" --report 2>&1)"; rc=$?; check "report, default check log" 0 "$rc"
[ "$(last_line "$out")" = "done-claims checked: ${WANT_CHECKED_ALL}, refuted: ${WANT_REFUTED_ALL} (fail), refused: ${WANT_REFUSED_ALL}" ] || { echo "  default check log path: '$(last_line "$out")'"; fails=$((fails+1)); }
rm -rf "$HOME/.local"


# =====================================================================================================================
# result, friction, flags, profile, tool_errors, kit_rev, agent_sha, --rebuild, --report additions, --flags
# and #211: --running. Everything below uses throwaway profiles and logs; transcripts are made up.
# =====================================================================================================================
tx() {   # tx TS TEXT: an assistant line with one text block (message id is unique per timestamp)
  jq -nc --arg t "$1" --arg s "$2" '{type: "assistant", timestamp: $t, message: {id: ("m" + $t), role: "assistant", content: [{type: "text", text: $s}]}}'
}
hb() {   # hb TS MESSAGE: an assistant line calling SubagentHandback (the run's final report)
  jq -nc --arg t "$1" --arg s "$2" '{type: "assistant", timestamp: $t, message: {id: ("m" + $t), role: "assistant", content: [{type: "tool_use", id: ("h" + $t), name: "SubagentHandback", input: {message: $s}}]}}'
}
tu() {   # tu TS TOOLID: an assistant line calling Bash
  jq -nc --arg t "$1" --arg i "$2" '{type: "assistant", timestamp: $t, message: {id: ("m" + $t), role: "assistant", content: [{type: "tool_use", id: $i, name: "Bash", input: {command: "true"}}]}}'
}
trs() {   # trs TS TOOLID ERR: a user line with one tool_result; ERR is true, false or none (key absent)
  jq -nc --arg t "$1" --arg i "$2" --arg e "$3" '{type: "user", timestamp: $t, message: {role: "user", content: [
    {type: "tool_result", tool_use_id: $i, content: "out"} + (if $e == "none" then {} else {is_error: ($e == "true")} end)]}}'
}
rr() {   # rr ID AGENT DESC, transcript body on stdin after a first user line; project -fix-r, session s-r, in $prof
  meta -fix-r s-r "$1" "$(jq -nc --arg a "$2" --arg d "$3" '{agentType: $a, description: $d, finished: true}')"
  { tr_user 2026-11-27T10:00:00.000Z; cat; } | transcript -fix-r s-r "$1"
}
flags_are() {   # flags_are LABEL ID FLAG...: the row's flags, sorted, are exactly these
  local label="$1" id="$2" want; shift "$ARGS_BEFORE_FLAGS"
  want="$(printf '%s\n' "$@" | LC_ALL=C sort | jq -R . | jq -sc .)"; [ "$#" -gt 0 ] || want='[]'
  field_is "$label" "$id" "(.flags | type == \"array\") and (.flags | sort == $want)"
}

prof="$tmp/profR"; mkdir -p "$prof"; log="$tmp/res/stages.jsonl"; mkdir -p "$tmp/res"
M=$'\n'

# --- reviewer verdicts -----------------------------------------------------------------------------------------------
hb 2026-11-27T10:00:05.000Z "Blockers: none.${M}Checked the parser and the log.${M}${M}merge" | rr rv1 reviewer "#${ITEM_PRIMARY} r1 review"
hb 2026-11-27T10:00:05.000Z "Blocker: the parser drops a row.${M}${M}**fix first**." | rr rv2 reviewer "Review #319 round 2"
hb 2026-11-27T10:00:05.000Z "**Verdict:** merge${M}${M}Blockers: none.${M}Notes: one edge case." | rr rv3 reviewer "Reviewer round 2 for #338"
hb 2026-11-27T10:00:05.000Z "Blocker: none found, so this could merge.${M}fix first${M}Notes below.${M}merge" | rr rv4 reviewer "#5 r1 review"
hb 2026-11-27T10:00:05.000Z "Verdict: fix first${M}${M}Update after the fix.${M}Verdict: merge" | rr rv5 reviewer "#6 r1 review"
hb 2026-11-27T10:00:05.000Z "Notes: none.${M}Verdict: do not merge" | rr rv6 reviewer "#7 r1 review"
hb 2026-11-27T10:00:05.000Z "Blockers: none.${M}This is ok to merge in my view.${M}Done." | rr rv7 reviewer "#8 r1 review"
{ tx 2026-11-27T10:00:05.000Z "Verdict: fix first"; tx 2026-11-27T10:00:09.000Z "Blockers: none.${M}Verdict: merge"; } | rr rv8 reviewer "#9 r1 review"
{ hb 2026-11-27T10:00:05.000Z "Verdict: merge"; hb 2026-11-27T10:00:06.000Z "Verdict: fix first"; tx 2026-11-27T10:00:09.000Z "Verdict: merge"; } | rr rv9 reviewer "#10 r1 review"
hb 2026-11-27T10:00:05.000Z "Blockers: none.${M}Result: fix-first" | rr rv10 reviewer "#11 r1 review"
hb 2026-11-27T10:00:05.000Z "fix first${M}Verdict: merge" | rr rv11 reviewer "#12 r1 review"
hb 2026-11-27T10:00:05.000Z "Blockers: none.${M}> - \`Verdict: Merge.\`" | rr rv12 reviewer "#13 r1 review"
hb 2026-11-27T10:00:05.000Z "Blockers: none.${M}Verdict: don't merge yet" | rr rv13 reviewer "#14 r1 review"
hb 2026-11-27T10:00:05.000Z "### Done when${M}Axis: pass${M}### Rules${M}Axis: fail${M}### Correctness${M}Axis: pass${M}### Findings${M}Verdict: merge" | rr rv14 reviewer "#15 r1 review"
hb 2026-11-27T10:00:05.000Z "### Done when${M}Axis: pass${M}### Rules${M}Axis: pass${M}### Correctness${M}Axis: pass${M}### Findings${M}Verdict: fix first" | rr rv15 reviewer "#16 r1 review"
# Wordings the first parser missed.
hb 2026-11-27T10:00:05.000Z "Verdict: **ship**. I found no blockers. The review is in a/review-1.md." | rr rv16 reviewer "#17 r1 review"
hb 2026-11-27T10:00:05.000Z "Review 2 of #306 is done: 0 new findings, verdict \`ready\`. The review is in a/review-2.md." | rr rv17 reviewer "#18 r2 review"
hb 2026-11-27T10:00:05.000Z "Round 2 verdict: fix first. The review is in a/review-2.md." | rr rv18 reviewer "#19 r2 review"
hb 2026-11-27T10:00:05.000Z "Verdict for #401: fix first, because of one blocker.${M}- I did not write the \"ok to merge\" line you asked for." | rr rv19 reviewer "#20 r1 review"
hb 2026-11-27T10:00:05.000Z "Round 2 for #334: no blockers, verdict merge. The round-1 bug is fixed." | rr rv20 reviewer "#21 r2 review"
hb 2026-11-27T10:00:05.000Z "#302 review 1: ok to merge, no blockers." | rr rv21 reviewer "#22 r1 review"
hb 2026-11-27T10:00:05.000Z "Round three on #338: **fix first**. Saving any subscription breaks the rule." | rr rv22 reviewer "#23 r3 review"
hb 2026-11-27T10:00:05.000Z "TRELLO-362, review round 1: **merge**. There are no blockers." | rr rv23 reviewer "TRELLO-362 r1 review"
{ hb 2026-11-27T10:00:05.000Z "Verdict: fix first. The review is in a/review-1.md."; hb 2026-11-27T10:00:09.000Z "My background wait timer has ended on its own, so there is nothing to stop."; } | rr rv24 reviewer "#25 r1 review"
hb 2026-11-27T10:00:05.000Z "Verdict: ok. No blockers." | rr rv25 reviewer "#26 r1 review"
hb 2026-11-27T10:00:05.000Z "I found no blockers, and the verdict is ok to merge." | rr rv26 reviewer "#27 r1 review"
hb 2026-11-27T10:00:05.000Z "## Verdict${M}${M}Fix first: bugs 1, 2 and 5 before the notes are used." | rr rv27 reviewer "#28 r1 review"
hb 2026-11-27T10:00:05.000Z "**Notes (none block the merge):**${M}3. Done when 2: the spec has to pass before the merge.${M}The verdicts are unchanged." | rr rv28 reviewer "#29 r1 review"

# --- other agents: RESULT line ---------------------------------------------------------------------------------------------
hb 2026-11-27T10:00:05.000Z "Changed the parser.${M}RESULT: blocked" | rr bd1 builder "#${ITEM_PARSER} r1 build"
hb 2026-11-27T10:00:05.000Z "RESULT: done${M}later thought${M}**RESULT: needs-input**" | rr bd2 test-author "#${ITEM_PARSER} r1 test"
hb 2026-11-27T10:00:05.000Z "All fine.${M}Verdict: merge" | rr bd3 builder "fix the parser"
hb 2026-11-27T10:00:05.000Z "RESULT: disputed" | rr bd4 builder "#43 r1 build"
hb 2026-11-27T10:00:05.000Z "Notes${M}RESULT: sort of done" | rr bd5 builder "#44 r1 build"
tx 2026-11-27T10:00:05.000Z "Notes${M}RESULT: done" | rr bd6 builder "#45 r1 build"

# --- friction ---------------------------------------------------------------------------------------------------------------
hb 2026-11-27T10:00:05.000Z "Done the work.${M}FRICTION: old note${M}FRICTION: a1 tokens: ABCDEFGHIJKLMNOPQRSTUVW and ghp_abcdefghijklmnopqrstuvwxyz012345 done" | rr fr1 builder "#46 r1 build"
hb 2026-11-27T10:00:05.000Z "FRICTION: the brief named no test command${M}RESULT: done" | rr fr2 builder "#46 r2 build"
words="$(for i in $(seq 1 "$FRICTION_WORDS"); do printf 'w%02d ' "$i"; done)"
hb 2026-11-27T10:00:05.000Z "Done.${M}FRICTION: $words" | rr fr3 builder "#46 r3 build"

# --- tool_errors -------------------------------------------------------------------------------------------------------------
{ tu 2026-11-27T10:00:01.000Z t1; trs 2026-11-27T10:00:02.000Z t1 true; tu 2026-11-27T10:00:03.000Z t2; trs 2026-11-27T10:00:04.000Z t2 true
  tu 2026-11-27T10:00:05.000Z t3; trs 2026-11-27T10:00:06.000Z t3 false; tu 2026-11-27T10:00:07.000Z t4; trs 2026-11-27T10:00:08.000Z t4 none
  hb 2026-11-27T10:00:09.000Z "RESULT: done"; } | rr te1 builder "#47 r1 build"

out="$("$sl" --profile "$prof" --log "$log" 2>&1)"; rc=$?; check "results run" 0 "$rc"
check "results: every finished kit run logged once" "$WANT_RESULT_RUNS" "$(jq -s 'length' "$log" 2>/dev/null || echo bad)"

field_is "rv1 reviewer report ending in merge" rv1 '.result == "merge" and .item == "#'"$ITEM_PRIMARY"'" and .round == "r1" and .friction == null'
flags_are "rv1 has no flags" rv1
field_is "rv2 ends in **fix first**." rv2 '.result == "fix-first" and .item == "#'"$ITEM_RV2"'" and .round == "r2"'
flags_are "rv2 flags: not at the start, round spelt out" rv2 no-round
field_is "rv3 **Verdict:** merge on the first line" rv3 '.result == "merge" and .item == "#'"$ITEM_RV3"'" and .round == "r2"'
flags_are "rv3 flags: item not first" rv3 no-round
field_is "rv4 both words, no label: a lone fix first line wins" rv4 '.result == "fix-first"'
field_is "rv5 the last verdict line wins" rv5 '.result == "merge"'
field_is "rv6 do not merge" rv6 '.result == "fix-first"'
field_is "rv7 prose only: no result" rv7 'has("result") and .result == null'
flags_are "rv7 flags no-result" rv7 no-result
field_is "rv8 no handback: the last text block is the report" rv8 '.result == "merge"'
field_is "rv9 the last handback beats later text and earlier handbacks" rv9 '.result == "fix-first"'
field_is "rv10 result: fix-first" rv10 '.result == "fix-first"'
field_is "rv11 a verdict line beats lone words" rv11 '.result == "merge"'
field_is "rv12 markdown, quote and backticks stripped, case folded" rv12 '.result == "merge"'
field_is "rv13 don't merge" rv13 '.result == "fix-first"'
field_is "rv14 axis lines do not decide the result" rv14 '.result == "merge"'
field_is "rv15 verdict wins over passing axes" rv15 '.result == "fix-first"'
field_is "rv16 Verdict: ship" rv16 '.result == "merge"'
field_is "rv17 verdict ready, mid-line" rv17 '.result == "merge"'
field_is "rv18 Round 2 verdict: fix first" rv18 '.result == "fix-first"'
field_is "rv19 Verdict for #401, a quoted ok to merge later does not count" rv19 '.result == "fix-first"'
field_is "rv20 verdict merge without a colon" rv20 '.result == "merge"'
field_is "rv21 review label: ok to merge" rv21 '.result == "merge"'
field_is "rv22 round label: fix first" rv22 '.result == "fix-first"'
field_is "rv23 review round label: merge" rv23 '.result == "merge"'
field_is "rv24 a closing note without a verdict: the handback before it decides" rv24 '.result == "fix-first"'
field_is "rv25 Verdict: ok" rv25 '.result == "merge"'
field_is "rv26 the verdict is ok to merge" rv26 '.result == "merge"'
field_is "rv27 Verdict heading, value on the next line" rv27 '.result == "fix-first"'
field_is "rv28 merge in notes and done-when lines is no verdict" rv28 'has("result") and .result == null'

field_is "bd1 RESULT: blocked" bd1 '.result == "blocked" and .item == "#'"$ITEM_PARSER"'" and .round == "r1"'
flags_are "bd1 has no flags" bd1
field_is "bd2 the last RESULT line wins, markdown stripped" bd2 '.result == "needs-input"'
field_is "bd3 a Verdict line means nothing to a builder; no item, no round" bd3 'has("result") and .result == null and .item == null and .round == null'
field_is "bd3 flags" bd3 '(.flags | index("no-result") != null) and (.flags | index("no-item") != null)'
field_is "bd4 RESULT: disputed" bd4 '.result == "disputed"'
field_is "bd5 an unknown RESULT value is no result" bd5 'has("result") and .result == null'
flags_are "bd5 flags no-result only" bd5 no-result
field_is "bd6 non-reviewer, no handback: last text block" bd6 '.result == "done"'

field_is "fr1 friction: text after the last FRICTION:, long token masked, 23 chars kept" fr1 '((.friction // "") | ltrimstr(" ")) == "a1 tokens: ABCDEFGHIJKLMNOPQRSTUVW and <masked> done"'
field_is "fr2 friction one line, then a RESULT line" fr2 '.result == "done" and ((.friction // "") | ltrimstr(" ") | startswith("the brief named no test command"))'
field_is "fr3 friction cut to 200 characters" fr3 '((.friction // "") | length) >= '"$WANT_FRICTION_MIN_LENGTH"' and ((.friction // "") | length) <= '"$WANT_FRICTION_MAX_LENGTH"' and ((.friction // "") | ltrimstr(" ") | startswith("w01 w02 w03"))'

field_is "te1 tool_errors counts is_error true only" te1 '.tool_errors == '"$WANT_TE1_TOOL_ERRORS"' and .result == "done"'

# --- profile, kit_rev, agent_sha (set when first logged) ----------------------------------------------------------------------
plog="$tmp/pro.jsonl"
mkprof() {   # mkprof NAME: a profile folder with one finished run "<name>-run"; prints nothing
  prof="$tmp/$1"; mkdir -p "$prof"
  hb 2026-11-27T10:00:05.000Z "Blockers: none.${M}merge" | rr "$1-run" reviewer "#1 r1 review"
}
mkprof profA; mkdir -p "$prof/.agent-kit" "$prof/agents"
printf '{"kit": "/x/kit", "release": "v1.2.3", "kit_rev": "deadbeefcafe"}\n' >"$prof/.agent-kit/manifest.json"
printf 'reviewer body\n' >"$prof/agents/reviewer.md"
mkprof profB; mkdir -p "$prof/.agent-kit"
printf '{"kit": "/x/kit", "kit_rev": "deadbeefcafe"}\n' >"$prof/.agent-kit/manifest.json"
mkprof profC
for n in profA profB profC; do "$sl" --profile "$tmp/$n" --log "$plog" >/dev/null 2>&1; rc=$?; check "run on $n" 0 "$rc"; done
log="$plog"
field_is "profA: profile is the basename" profA-run '.profile == "profA"'
field_is "profA: kit_rev is the release, agent_sha the first 12 hex of sha256 of agents/reviewer.md" profA-run '.kit_rev == "v1.2.3" and .agent_sha == "'"$WANT_AGENT_SHA_PROFA"'"'
field_is "profB: no release, so the manifest's kit_rev; no agent file, so null" profB-run '.profile == "profB" and .kit_rev == "deadbeefcafe" and .agent_sha == null'
field_is "profC: no manifest, no agent file" profC-run '.profile == "profC" and .kit_rev == null and .agent_sha == null'
lacks "no full path in the log" "$tmp" "$(cat "$plog")"
# The profile moves on; a normal run does not touch the logged row, and --rebuild keeps kit_rev and agent_sha.
printf '{"kit": "/x/kit", "release": "v2.0.0", "kit_rev": "feedface0000"}\n' >"$tmp/profA/.agent-kit/manifest.json"
printf 'reviewer body, edited\n' >"$tmp/profA/agents/reviewer.md"
hb 2026-11-27T10:00:05.000Z "Blockers: none.${M}merge" | { prof="$tmp/profA"; rr profA-two reviewer "#2 r1 review"; }
"$sl" --profile "$tmp/profA" --log "$plog" >/dev/null 2>&1
field_is "profA: a new run gets the current release and agent hash" profA-two '.kit_rev == "v2.0.0" and .agent_sha != "'"$WANT_AGENT_SHA_PROFA"'" and .agent_sha != null'
field_is "profA: the old row is unchanged by the next normal run" profA-run '.kit_rev == "v1.2.3" and .agent_sha == "'"$WANT_AGENT_SHA_PROFA"'"'
"$sl" --profile "$tmp/profA" --log "$plog" --rebuild >/dev/null 2>&1; rc=$?; check "rebuild on profA" 0 "$rc"
field_is "profA: rebuild keeps the old kit_rev and agent_sha" profA-run '.kit_rev == "v1.2.3" and .agent_sha == "'"$WANT_AGENT_SHA_PROFA"'" and .result == "merge"'
check "rebuild: other profiles' rows kept, none duplicated" "$WANT_PROFILE_ROWS" "$(jq -s 'length' "$plog" 2>/dev/null || echo bad)"
field_is "rebuild: a row from another profile is unchanged" profB-run '.kit_rev == "deadbeefcafe" and .profile == "profB"'

# --- --rebuild -----------------------------------------------------------------------------------------------------------------
prof="$tmp/profRB"; mkdir -p "$prof/.agent-kit" "$prof/agents"
printf '{"kit": "/x/kit", "release": "v2.0.0"}\n' >"$prof/.agent-kit/manifest.json"
printf 'reviewer body\n' >"$prof/agents/reviewer.md"; printf 'builder body\n' >"$prof/agents/builder.md"
hb 2026-11-27T10:00:05.000Z "Blockers: none.${M}Verdict: merge" | rr rb1 reviewer "#50 r1 review"
hb 2026-11-27T10:00:05.000Z "Changed it.${M}RESULT: done" | rr rb2 builder "#51 r1 build"
hb 2026-11-27T10:00:05.000Z "Blocker: one.${M}Verdict: fix first" | rr rb3 reviewer "#${ITEM_REBUILD_FIX_FIRST} r1 review"
meta -fix-r s-r rbu '{"agentType":"builder","description":"#'"$ITEM_REBUILD_UNFINISHED"' r1 build"}'; { tr_user 2026-11-27T10:00:00.000Z; tx 2026-11-27T10:00:09.000Z "RESULT: done"; } | transcript -fix-r s-r rbu
log="$tmp/rb/stages.jsonl"; mkdir -p "$tmp/rb"
oldrow() {   # oldrow ID AGENT DESC EXTRA-JSON: a row as an older stage-log wrote it, plus EXTRA
  jq -nc --arg id "$1" --arg a "$2" --arg d "$3" --argjson x "$4" \
    '{agent_id: $id, date: "2026-11-27T10:00:00.000Z", project: "-fix-r", session: "s-r", agent: $a, model: "m", description: $d, item: null, round: null,
      minutes: 1, tool_uses: 1, output_tokens: 1, input_tokens: 1, cache_read_tokens: 1, cache_creation_tokens: 1, verify: false, context_peak: 1} + $x'
}
{
  oldrow rb1 reviewer "#50 r1 review" '{"result": "fix-first", "flags": ["no-result"], "profile": "profRB", "kit_rev": "v0.9.0", "agent_sha": "aaaaaaaaaaaa", "tool_errors": '"$STALE_TOOL_ERRORS"', "friction": "stale"}'
  oldrow rb2 builder "#51 r1 build" '{}'
  oldrow gone1 reviewer "#1 r1 review" '{"result": "merge", "flags": [], "profile": "profOther", "kit_rev": "v0.8.0", "agent_sha": "bbbbbbbbbbbb", "tool_errors": 0, "friction": null}'
  oldrow gone2 builder "no transcript any more" '{}'
} >"$log"
gone1_before="$(jq -c 'select(.agent_id == "gone1")' "$log")"; gone2_before="$(jq -c 'select(.agent_id == "gone2")' "$log")"
tsum() { find "$prof" -type f | LC_ALL=C sort | while IFS= read -r f; do shasum "$f"; done | shasum; }
tbefore="$(tsum)"
"$sl" --profile "$prof" --log "$log" --rebuild >/dev/null 2>&1; rc=$?; check "--rebuild" 0 "$rc"
check "--rebuild: rb1 rb2 gone1 gone2 plus the run rb3 that was not in the log; the unfinished one is not added" "$WANT_REBUILD_ROWS" "$(jq -s 'length' "$log" 2>/dev/null || echo bad)"
check "--rebuild: one row per agent id" "$WANT_REBUILD_ROWS" "$(jq -r .agent_id "$log" | LC_ALL=C sort -u | wc -l | tr -d ' ')"
field_is "rebuild: rb1 re-parsed, old kit_rev and agent_sha kept" rb1 '.result == "merge" and .flags == [] and .profile == "profRB" and .tool_errors == 0 and .friction == null and .kit_rev == "v0.9.0" and .agent_sha == "aaaaaaaaaaaa"'
field_is "rebuild: rb2 had no kit_rev or agent_sha: null, not the current profile's" rb2 '.result == "done" and has("kit_rev") and .kit_rev == null and has("agent_sha") and .agent_sha == null and .profile == "profRB"'
field_is "rebuild: rb3 is added with its result" rb3 '.result == "fix-first" and .item == "#'"$ITEM_REBUILD_FIX_FIRST"'"'
[ -z "$(row rbu)" ] || { echo "  rbu (unfinished) was added by --rebuild"; fails=$((fails+1)); }
[ "$gone1_before" = "$(jq -c 'select(.agent_id == "gone1") | del(.item_source, .machine, .tool, .tool_version, .cwd)' "$log")" ] || { echo "  --rebuild changed a row whose transcript is gone (other profile) beyond the new null keys"; fails=$((fails+1)); }
[ "$gone2_before" = "$(jq -c 'select(.agent_id == "gone2") | del(.item_source, .machine, .tool, .tool_version, .cwd)' "$log")" ] || { echo "  --rebuild changed an old-format row with no transcript beyond the new null keys"; fails=$((fails+1)); }
for k in item_source machine tool tool_version cwd; do
  field_is "--rebuild: gone2 (old format, no transcript) has $k as null" gone2 'has("'$k'") and .'$k' == null'
done
[ "$tbefore" = "$(tsum)" ] || { echo "  --rebuild changed the profile (transcripts are read-only)"; fails=$((fails+1)); }
[ "$(/bin/ls "$tmp/rb")" = "stages.jsonl" ] || { echo "  --rebuild left files next to the log: $(/bin/ls "$tmp/rb" | tr '\n' ' ')"; fails=$((fails+1)); }
rbafter="$(cat "$log")"
"$sl" --profile "$prof" --log "$log" >/dev/null 2>&1
[ "$rbafter" = "$(cat "$log")" ] || { echo "  a normal run after --rebuild changed the log"; fails=$((fails+1)); }

# --- --report: fix-first rate and flag counts per agent ------------------------------------------------------------------
flog="$tmp/flags.jsonl"
fseed() {   # fseed ID AGENT DATE RESULT FLAGS-JSON DESC
  jq -nc --arg id "$1" --arg a "$2" --arg d "$3" --arg r "$4" --argjson f "$5" --arg desc "$6" \
    '{agent_id: $id, date: $d, project: "-fix", session: "s", agent: $a, model: "m", description: $desc, item: null, round: null, minutes: 1, tool_uses: 1,
      output_tokens: 1, input_tokens: 1, cache_read_tokens: 1, cache_creation_tokens: 1, verify: false, context_peak: 1,
      result: (if $r == "null" then null else $r end), friction: null, flags: $f, profile: "p", tool_errors: 0, kit_rev: null, agent_sha: null}' >>"$flog"
}
for i in "${MERGE_RUNS_OLD[@]}"; do fseed "rm$i" reviewer 2026-11-20T10:00:00.000Z merge '[]' "#$i r1 review"; done
for i in "${MERGE_RUNS_NEW[@]}"; do fseed "rm$i" reviewer 2026-11-27T10:00:00.000Z merge '[]' "#$i r1 review"; done
fseed rf1 reviewer 2026-11-27T11:00:00.000Z fix-first '["no-item","no-round"]' "Review #7 round 2"
fseed rf2 reviewer "$RF2_DATE" fix-first '["no-round"]' "#8 review"
fseed rn1 reviewer 2026-11-27T12:00:00.000Z null '["no-result","no-item","no-round"]' "$(printf 'a%.0s' $(seq 1 "$DESC_FILL_LENGTH"))TAILMARK"
fseed bn1 builder 2026-11-27T13:00:00.000Z null '["no-result"]' "#9 r1 build"
fseed bn2 builder "$BN2_DATE" null '["no-result"]' "#9 r2 build"
fseed bn3 builder "$BN3_DATE" "done" '["no-item","no-round"]' "fix the parser"
fbefore="$(cat "$flog")"
out="$("$sl" --profile "$empty" --log "$flog" --report 2>&1)"; rc=$?; check "report with results" 0 "$rc"
rate="$(grep -i 'fix-first' <<<"$out" | head -n 1)"
matches "fix-first rate: 2 of 8 is 25%" "$WANT_FIX_FIRST_PCT_ALL"'(\.0)?%|0\.25' "$rate"
matches "fix-first rate line has the counts 6 merge and 2 fix-first, 1 null" '(^|[^0-9])'"$WANT_FLAGS_MERGE_RUNS"'([^0-9]|$).*(^|[^0-9])'"$WANT_FLAGS_FIX_FIRST_RUNS"'([^0-9]|$)|(^|[^0-9])'"$WANT_FLAGS_FIX_FIRST_RUNS"'([^0-9]|$).*(^|[^0-9])'"$WANT_FLAGS_MERGE_RUNS"'([^0-9]|$)' "$rate"
matches "fix-first rate line has the null count" 'null' "$rate"
matches "reviewer flag counts: no-result 1, no-item 2, no-round 3" 'reviewer.*no-result[: =]*1.*no-item[: =]*2.*no-round[: =]*'"$WANT_FLAGS_REVIEWER_NO_ROUND" "$out"
matches "builder flag counts: no-result 2, no-item 1, no-round 1" 'builder.*no-result[: =]*2.*no-item[: =]*1.*no-round[: =]*1' "$out"
matches "table still printed" 'reviewer +m +'"$WANT_FLOG_REVIEWER_RUNS"' ' "$out"
out="$("$sl" --profile "$empty" --log "$flog" --report --since 2026-11-27 2>&1)"; rc=$?; check "report with results, --since" 0 "$rc"
rate="$(grep -i 'fix-first' <<<"$out" | head -n 1)"
matches "--since: 2 of 6 is 33%" "$WANT_FIX_FIRST_PCT_SINCE"'(\.3+)?%|0\.33' "$rate"
lacks "--since: the old rate is gone" "${WANT_FIX_FIRST_PCT_ALL}%" "$rate"
matches "--since: builder no-item drops with the 11-26 row" 'builder.*no-result[: =]*2.*no-item[: =]*0.*no-round[: =]*0' "$out"
[ "$fbefore" = "$(cat "$flog")" ] || { echo "  --report changed the log"; fails=$((fails+1)); }

# --- --flags --------------------------------------------------------------------------------------------------------------------------
out="$("$sl" --profile "$empty" --log "$flog" --flags 2>&1)"; rc=$?; check "--flags" 0 "$rc"
check "--flags: one line per flagged run (rf1 rf2 rn1 bn1 bn2 bn3)" "$WANT_FLAGGED_RUNS" "$(grep -c 'no-' <<<"$out")"
matches "--flags rf1: day, agent, id, flags, description" '2026-11-27[[:space:]]+reviewer[[:space:]]+rf1[[:space:]]+.*no-item.*no-round.*Review #7 round 2' "$out"
lacks "--flags: date is the day only" "T11:00" "$out"
lacks "--flags: unflagged runs are not listed" "rm3" "$out"
lacks "--flags: runs with an empty flags list are not listed" "rm1" "$out"
rn="$(grep 'rn1' <<<"$out")"
matches "--flags rn1: all three flags" 'no-result' "$rn"
matches "--flags: description cut to 80 characters (80 kept)" "$(printf 'a%.0s' $(seq 1 "$FLAGS_DESC_KEPT"))" "$rn"
lacks "--flags: description cut to 80 characters (rest dropped)" "TAILMARK" "$rn"
matches "--flags bn3: other day" '2026-11-26[[:space:]]+builder[[:space:]]+bn3' "$out"
out="$("$sl" --profile "$empty" --log "$flog" --flags --since 2026-11-27 2>&1)"; rc=$?; check "--flags --since" 0 "$rc"
check "--flags --since: five runs" "$WANT_FLAGGED_SINCE" "$(grep -c 'no-' <<<"$out")"
lacks "--flags --since: drops the 11-26 run" "bn3" "$out"
[ "$fbefore" = "$(cat "$flog")" ] || { echo "  --flags changed the log"; fails=$((fails+1)); }

# --- #211 --running (Claude Code writes agent-*.meta.json when a run starts: no `finished` key until it ends) -----------------------------
ago() { jq -nr --argjson m "$1" --argjson s "$SECONDS_PER_MINUTE" 'now - ($m * $s) | todate'; }   # ago MINUTES: an ISO timestamp that long ago
prof="$tmp/profRun"; mkdir -p "$prof"
runmeta() { meta -fix-run s-run "$1" "$2"; }   # runmeta ID JSON
runmeta st1 '{"agentType":"reviewer","description":"#'"$ITEM_ST1"' r1 review"}'
{ tr_user "$(ago "$ST1_START_AGO")"; tx "$(ago "$ST1_TEXT_AGO")" "reading"; trs "$(ago "$ST1_IDLE")" tx1 false; } | transcript -fix-run s-run st1
runmeta st2 '{"agentType":"builder","description":"#'"$ITEM_ST2"' r1 build","finished":false}'
{ tr_user "$(ago "$ST2_START_AGO")"; tx "$(ago "$ST2_IDLE")" "writing"; } | transcript -fix-run s-run st2
runmeta fr1x '{"agentType":"test-author","description":"#'"$ITEM_FR1X"' r1 test"}'
{ tr_user "$(ago "$FR1X_START_AGO")"; tx "$(ago "$FR1X_IDLE")" "working"; } | transcript -fix-run s-run fr1x
runmeta fin1 '{"agentType":"reviewer","description":"#'"$ITEM_FIN1"' r1 review","finished":true}'
{ tr_user "$(ago "$LONG_AGO_START")"; tx "$(ago "$LONG_AGO_LAST")" "done"; } | transcript -fix-run s-run fin1
runmeta gp1 '{"agentType":"general-purpose","description":"#'"$ITEM_GP1"' side quest"}'
{ tr_user "$(ago "$LONG_AGO_START")"; tx "$(ago "$LONG_AGO_LAST")" "idle"; } | transcript -fix-run s-run gp1
rsum() { find "$prof" -type f | LC_ALL=C sort | while IFS= read -r f; do shasum "$f"; done | shasum; }
rbefore2="$(rsum)"
out="$("$sl" --profile "$prof" --running 2>&1)"; rc=$?; check "--running" 0 "$rc"
contains "--running lists the stale run without finished" "st1" "$out"
contains "--running lists a stale run with finished: false" "st2" "$out"
lacks "--running: a fresh run is not listed at the default 15 minutes" "fr1x" "$out"
lacks "--running: a finished run is not listed" "fin1" "$out"
lacks "--running: only kit agents" "gp1" "$out"
l1="$(grep 'st1' <<<"$out")"; l2="$(grep 'st2' <<<"$out")"
matches "--running st1: agent, description" 'reviewer.*#'"$ITEM_ST1"' r1 review' "$l1"
matches "--running st1: about 40 minutes idle" '(^|[^0-9])('"$WANT_ST1_IDLE_BELOW"'|'"$ST1_IDLE"'|'"$WANT_ST1_IDLE_ABOVE"')([^0-9]|$)' "$l1"
matches "--running st1: last event type is user" '(^|[^a-z])user([^a-z]|$)' "$l1"
lacks "--running st1: not assistant" "assistant" "$l1"
matches "--running st2: builder, about 20 minutes, last event assistant" 'builder.*#'"$ITEM_ST2"' r1 build' "$l2"
matches "--running st2: about 20 minutes idle" '(^|[^0-9])('"$WANT_ST2_IDLE_BELOW"'|'"$ST2_IDLE"'|'"$WANT_ST2_IDLE_ABOVE"')([^0-9]|$)' "$l2"
matches "--running st2: last event type is assistant" 'assistant' "$l2"
out="$("$sl" --profile "$prof" --running --idle "$IDLE_BETWEEN_RUNS" 2>&1)"; rc=$?; check "--running --idle 30" 0 "$rc"
contains "--idle 30 keeps the 40-minute run" "st1" "$out"; lacks "--idle 30 drops the 20-minute run" "st2" "$out"
out="$("$sl" --profile "$prof" --running --idle "$IDLE_BELOW_FRESH" 2>&1)"; rc=$?; check "--running --idle 2" 0 "$rc"
contains "--idle 2 lists the 3-minute run" "fr1x" "$out"; contains "--idle 2 still lists st1" "st1" "$out"; lacks "--idle 2 still skips finished" "fin1" "$out"
[ "$rbefore2" = "$(rsum)" ] || { echo "  --running changed the profile (read-only, kills nothing)"; fails=$((fails+1)); }
[ ! -e "$HOME/.local" ] || { echo "  --running created the default log"; fails=$((fails+1)); }
"$sl" --profile "$prof" --running --log "$tmp/running-must-not-exist.jsonl" >/dev/null 2>&1
[ ! -e "$tmp/running-must-not-exist.jsonl" ] || { echo "  --running wrote a log"; fails=$((fails+1)); }


# =====================================================================================================================
# reviewer verdict prefers the last `verdict:` line; brief-reader reports give done; --running --max-idle.
# =====================================================================================================================
prof="$tmp/profR2"; mkdir -p "$prof"; log="$tmp/r2/stages.jsonl"; mkdir -p "$tmp/r2"
# A finding line `Result: <field> becomes ...` after the verdict must not hide it (2 real runs lost `Verdict: fix first`).
hb 2026-11-27T10:00:05.000Z "Verdict: fix first${M}Blocker: the row loses a field.${M}Result: field becomes null on a retry" | rr x1 reviewer "#70 r1 review"
hb 2026-11-27T10:00:05.000Z "Verdict: fix first${M}Result: x becomes y${M}Result: z becomes w" | rr x2 reviewer "#71 r1 review"
hb 2026-11-27T10:00:05.000Z "Verdict: merge${M}Notes: one.${M}Result: fix-first" | rr x3 reviewer "#72 r1 review"
hb 2026-11-27T10:00:05.000Z "Blockers: none.${M}Result: fix-first" | rr x4 reviewer "#73 r1 review"
hb 2026-11-27T10:00:05.000Z "Blockers: none.${M}Result: merge" | rr x5 reviewer "#74 r1 review"
hb 2026-11-27T10:00:05.000Z "Verdict: merge${M}Result: x becomes y${M}Verdict: fix first" | rr x6 reviewer "#75 r1 review"
# brief-reader has no RESULT line: a non-empty report is done.
hb 2026-11-27T10:00:05.000Z "NO_AMBIGUITIES" | rr x7 brief-reader "#76 r1 brief"
hb 2026-11-27T10:00:05.000Z "1. The brief says 'recent' but not how many days.${M}2. Two builders could pick different files for the log." | rr x8 brief-reader "#77 r1 brief"
hb 2026-11-27T10:00:05.000Z "Nothing to flag.${M}NO_AMBIGUITIES" | rr x9 brief-reader "Read the brief cold"
out="$("$sl" --profile "$prof" --log "$log" 2>&1)"; rc=$?; check "results run, verdict line" 0 "$rc"
field_is "x1 Verdict: fix first, then a Result: finding line" x1 '.result == "fix-first"'
flags_are "x1 flags: no-result is not among them" x1
field_is "x2 two Result: finding lines after the verdict" x2 '.result == "fix-first"'
field_is "x3 the verdict line wins over a later Result: line" x3 '.result == "merge"'
field_is "x4 no verdict line: the last result line is used (fix-first)" x4 '.result == "fix-first"'
field_is "x5 no verdict line: the last result line is used (merge)" x5 '.result == "merge"'
field_is "x6 the last verdict line wins, whatever Result: lines lie between" x6 '.result == "fix-first"'
field_is "x7 brief-reader NO_AMBIGUITIES gives done" x7 '.result == "done"'
flags_are "x7 brief-reader NO_AMBIGUITIES: no no-result flag" x7
field_is "x8 brief-reader findings list gives done" x8 '.result == "done"'
flags_are "x8 brief-reader findings list: no no-result flag" x8
field_is "x9 brief-reader NO_AMBIGUITIES as the last line gives done" x9 '.result == "done"'
flags_are "x9 brief-reader: description without item or round, but a result" x9 no-item no-round
out="$("$sl" --log "$log" --report 2>&1)"
matches "report: brief-reader row has no-result 0" 'brief-reader.*no-result[: =]*0( |$)' "$out"

# --running --max-idle MIN (default 1440): a run idle longer is left out, so dead sessions do not bury a fresh stall.
prof="$tmp/profRun2"; mkdir -p "$prof"
runmeta() { meta -fix-run2 s-run "$1" "$2"; }
runmeta mi1 '{"agentType":"reviewer","description":"#'"$ITEM_MI1"' r1 review"}'
{ tr_user "$(ago "$MI1_START_AGO")"; tx "$(ago "$MI1_IDLE")" "old"; } | transcript -fix-run2 s-run mi1                  # about 2 days idle
runmeta mi2 '{"agentType":"builder","description":"#'"$ITEM_MI2"' r1 build"}'
{ tr_user "$(ago "$MI2_START_AGO")"; tx "$(ago "$MI2_IDLE")" "stalled"; } | transcript -fix-run2 s-run mi2                 # 40 minutes
runmeta mi3 '{"agentType":"builder","description":"#'"$ITEM_MI3"' r1 build"}'
{ tr_user "$(ago "$MI3_START_AGO")"; tx "$(ago "$MI3_IDLE")" "just over a day"; } | transcript -fix-run2 s-run mi3     # 1450: over the default
runmeta mi4 '{"agentType":"test-author","description":"#'"$ITEM_MI4"' r1 test"}'
{ tr_user "$(ago "$MI4_START_AGO")"; tx "$(ago "$MI4_IDLE")" "just under a day"; } | transcript -fix-run2 s-run mi4    # 1380: under the default
runmeta mi5 '{"agentType":"reviewer","description":"#'"$ITEM_MI5"' r1 review"}'
{ tr_user "$(ago "$MI5_START_AGO")"; tx "$(ago "$MI5_IDLE")" "a bit"; } | transcript -fix-run2 s-run mi5                  # 33 minutes
out="$("$sl" --profile "$prof" --running 2>&1)"; rc=$?; check "--running default max-idle" 0 "$rc"
contains "default max-idle keeps a 40-minute run" "mi2" "$out"
contains "default max-idle (1440) keeps a run idle 1380 minutes" "mi4" "$out"
lacks "default max-idle drops a run idle 1450 minutes" "mi3" "$out"
lacks "default max-idle drops a run idle 3000 minutes" "mi1" "$out"
out="$("$sl" --profile "$prof" --running --max-idle "$MAX_IDLE_LONG" 2>&1)"; rc=$?; check "--running --max-idle 4000" 0 "$rc"
contains "--max-idle 4000 lists the 3000-minute run" "mi1" "$out"; contains "--max-idle 4000 lists the 1450-minute run" "mi3" "$out"
contains "--max-idle 4000 still lists the 40-minute run" "mi2" "$out"
out="$("$sl" --profile "$prof" --running --max-idle "$MAX_IDLE_SHORT" 2>&1)"; rc=$?; check "--running --max-idle 100" 0 "$rc"
contains "--max-idle 100 keeps the 40-minute run" "mi2" "$out"; lacks "--max-idle 100 drops the 1380-minute run" "mi4" "$out"
out="$("$sl" --profile "$prof" --running --idle "$IDLE_WINDOW_FROM" --max-idle "$MAX_IDLE_WINDOW_TO" 2>&1)"; rc=$?; check "--running --idle 36 --max-idle 45" 0 "$rc"
contains "--idle 36 --max-idle 45: the 40-minute run is inside the window" "mi2" "$out"
lacks "--idle 36 --max-idle 45: the 33-minute run is under --idle" "mi5" "$out"
lacks "--idle 36 --max-idle 45: the 1380-minute run is over --max-idle" "mi4" "$out"
out="$("$sl" --profile "$prof" --running --idle "$IDLE_BETWEEN_RUNS" --max-idle "$MAX_IDLE_WINDOW2_TO" 2>&1)"
contains "--idle 30 --max-idle 36: the 33-minute run is inside the window" "mi5" "$out"
lacks "--idle 30 --max-idle 36: the 40-minute run is over --max-idle" "mi2" "$out"
out="$("$sl" --help 2>&1)"; contains "--help names --max-idle" "--max-idle" "$out"; contains "--help gives the default 1440" "${WANT_DEFAULT_MAX_IDLE}" "$out"

# --- item ids are letters, digits, `.`, `_` and `-` (project-adapter.md); a description that starts with `#<id>` has an item ---
prof="$tmp/profI"; mkdir -p "$prof"; log="$tmp/ids/stages.jsonl"; mkdir -p "$tmp/ids"
hb 2026-11-27T10:00:05.000Z "Verdict: merge" | rr id1 reviewer "#ABC-12 r1 review"
hb 2026-11-27T10:00:05.000Z "RESULT: done" | rr id2 builder "#v1.2_x-y r1 build"
hb 2026-11-27T10:00:05.000Z "RESULT: done" | rr id3 test-author "#42 r1 test"
hb 2026-11-27T10:00:05.000Z "RESULT: done" | rr id4 builder "r1 build the parser"
hb 2026-11-27T10:00:05.000Z "RESULT: done" | rr id5 builder "build the parser"
out="$("$sl" --profile "$prof" --log "$log" 2>&1)"; rc=$?; check "item id forms: the run" 0 "$rc"
flags_are "#ABC-12 r1 review: an item and a round, no flags" id1
flags_are "#v1.2_x-y r1 build: an item and a round, no flags" id2
flags_are "#42 r1 test: an item and a round, no flags" id3
field_is "id4 (no id) still has no-item" id4 '.flags | index("no-item") != null'
field_is "id5 (no id) still has no-item" id5 '.flags | index("no-item") != null'

# =====================================================================================================================
# Item fallbacks (handoff, prompt), item_source, machine, tool, tool_version, cwd, the new no-item flag, --rebuild, --report lines.
# =====================================================================================================================
readonly MACHINE_DEFAULT_CHARS=8
readonly MACHINE_OVERRIDE_A="aaaaaaaa"
readonly MACHINE_OVERRIDE_B="bbbbbbbb"
readonly TOOL_FIXTURE="cli"
readonly TOOL_FIXTURE_VERSION="2.1.0"
readonly CWD_FIXTURE="/work/demo"
readonly PROMPT_SECRET="ZEBRAQUILL"
readonly ITEM_HANDOFF=302
readonly ITEM_SHIPPED_KEY="TICKET-31"
readonly ITEM_PROMPT=77
readonly ITEM_MIDDLE=55
readonly ITEM_START=12
readonly WANT_SOURCE_START=2
readonly WANT_SOURCE_DESCRIPTION=1
readonly WANT_SOURCE_HANDOFF=3
readonly WANT_SOURCE_PROMPT=2
readonly WANT_SOURCE_NONE=2
readonly ITEM_FF10=8
readonly ITEM_GONE=5
readonly WANT_FIELD_ROWS=10
readonly SHA_BITS=256
readonly WANT_NO_ITEM_COUNT=1
readonly WANT_ITEM_AGENTS=9
readonly WANT_NO_ITEM_PCT=11
readonly WANT_TOOL_RUNS=9
printf -- '---\nname: researcher\ndescription: x\n---\nBody.\n' >"$kit/agents/researcher.md"
prof="$tmp/profF"; mkdir -p "$prof"; log="$tmp/fields/stages.jsonl"; mkdir -p "$tmp/fields"
rf() {   # rf ID AGENT DESC PROMPT: first line is the first user prompt and carries entrypoint, version and cwd
  meta -fix-f s-f "$1" "$(jq -nc --arg a "$2" --arg d "$3" '{agentType: $a, description: $d, finished: true}')"
  { jq -nc --arg p "$4" --arg e "$TOOL_FIXTURE" --arg v "$TOOL_FIXTURE_VERSION" --arg c "$CWD_FIXTURE" \
      '{type: "user", timestamp: "2026-11-27T10:00:00.000Z", entrypoint: $e, version: $v, cwd: $c, message: {role: "user", content: $p}}'
    tx 2026-11-27T10:00:30.000Z "RESULT: done"; } | transcript -fix-f s-f "$1"
}
rf ff1 builder "build the parser" "Brief at /h/handoff/features/${ITEM_HANDOFF}-stage-log/brief.md. $PROMPT_SECRET"
rf ff2 builder "build the parser" "Please fix issue #${ITEM_PROMPT} today"
rf ff3 builder "build the parser" "See #${ITEM_PROMPT} and #78, then decide"
rf ff4 builder "r1 review of #${ITEM_MIDDLE} now" "nothing to see"
rf ff5 researcher "look up jq docs" "what does limit do"
rf ff6 builder "#${ITEM_START} r1 build" "unrelated #99 mention"
rf ff7 builder "build it" "Brief at /h/handoff/shipped/${ITEM_SHIPPED_KEY}-tidy/brief.md"
rf ff8 builder "build it" "Work on TICKET-9, see TICKET-9 again"
rf ff9 builder "build it" "Handoff features/${ITEM_HANDOFF}-x/ also mentions #78 and #79"
meta -fix-f s-f ff10 '{"agentType":"builder","description":"#'"$ITEM_FF10"' r1 build","finished":true}'
{ tr_user 2026-11-27T10:00:00.000Z; tx 2026-11-27T10:00:30.000Z "RESULT: done"; } | transcript -fix-f s-f ff10
export AGENT_KIT_MACHINE="$MACHINE_OVERRIDE_A"
out="$("$sl" --profile "$prof" --log "$log" 2>&1)"; rc=$?; check "fields run" 0 "$rc"
check "ten fixture rows" "$WANT_FIELD_ROWS" "$(jq -s 'length' "$log" 2>/dev/null || echo bad)"
field_is "ff1 handoff path gives the item" ff1 '.item == "#'"$ITEM_HANDOFF"'" and .item_source == "handoff"'
field_is "ff1 no-item flag absent" ff1 '.flags | index("no-item") == null'
field_is "ff2 single id in the prompt" ff2 '.item == "#'"$ITEM_PROMPT"'" and .item_source == "prompt"'
field_is "ff3 two ids leave item null" ff3 '.item == null and .item_source == null and (.flags | index("no-item") != null)'
field_is "ff4 id in the middle of the description" ff4 '.item == "#'"$ITEM_MIDDLE"'" and .item_source == "description" and (.flags | index("no-item") == null)'
field_is "ff5 researcher with no id has no flag" ff5 '.item == null and .item_source == null and (.flags | index("no-item") == null)'
field_is "ff6 id at the start" ff6 '.item == "#'"$ITEM_START"'" and .item_source == "start"'
field_is "ff7 shipped path with a key id" ff7 '.item == "'"$ITEM_SHIPPED_KEY"'" and .item_source == "handoff"'
field_is "ff8 one distinct KEY-N repeated" ff8 '.item == "TICKET-9" and .item_source == "prompt"'
field_is "ff9 handoff path wins over ids in the prompt" ff9 '.item == "#'"$ITEM_HANDOFF"'" and .item_source == "handoff"'
field_is "tool, version and cwd come from the first line" ff1 '.tool == "'"$TOOL_FIXTURE"'" and .tool_version == "'"$TOOL_FIXTURE_VERSION"'" and .cwd == "'"$CWD_FIXTURE"'"'
field_is "machine override" ff1 '.machine == "'"$MACHINE_OVERRIDE_A"'"'
field_is "a first line without entrypoint, version or cwd gives null keys" ff10 '.tool == null and .tool_version == null and .cwd == null and .item_source == "start"'
for id in ff1 ff2 ff3 ff4 ff5; do
  field_is "$id has every new key" "$id" 'has("item_source") and has("machine") and has("tool") and has("tool_version") and has("cwd")'
done
! grep -q "$PROMPT_SECRET" "$log" || { echo "  a row holds prompt text"; fails=$((fails+1)); }
nolog="$tmp/fields/other.jsonl"; unset AGENT_KIT_MACHINE
"$sl" --profile "$prof" --log "$nolog" >/dev/null 2>&1
mach="$(jq -r 'select(.agent_id == "ff1") | .machine' "$nolog")"
matches "default machine is 8 hex characters" "^[0-9a-f]{$MACHINE_DEFAULT_CHARS}\$" "$mach"
want_mach="$(printf '%s' "$({ hostname -s 2>/dev/null || uname -n | cut -d. -f1; } | tr '[:upper:]' '[:lower:]')" | shasum -a "$SHA_BITS" | cut -c1-"$MACHINE_DEFAULT_CHARS")"
check "default machine is the hashed host name" "$want_mach" "$mach"
export AGENT_KIT_MACHINE="$MACHINE_OVERRIDE_A"

# --- --rebuild: fills a null machine, keeps a set one, adds null keys to a row with no transcript -------------------------------------
jq -c 'if .agent_id == "ff1" then .machine = null else . end' "$log" >"$log.tmp" && mv "$log.tmp" "$log"
jq -nc '{agent_id: "gone1", date: "2026-11-01T10:00:00.000Z", agent: "builder", description: "#'"$ITEM_GONE"' r1 build", item: "#'"$ITEM_GONE"'", round: "r1", flags: ["no-round"]}' >>"$log"
AGENT_KIT_MACHINE="$MACHINE_OVERRIDE_B" "$sl" --profile "$prof" --log "$log" --rebuild >/dev/null 2>&1; rc=$?; check "fields rebuild" 0 "$rc"
field_is "rebuild fills a null machine" ff1 '.machine == "'"$MACHINE_OVERRIDE_B"'"'
field_is "rebuild keeps a set machine" ff2 '.machine == "'"$MACHINE_OVERRIDE_A"'"'
field_is "rebuild recomputes the item source" ff1 '.item_source == "handoff" and .item == "#'"$ITEM_HANDOFF"'"'
field_is "rebuild: a row with no transcript keeps its fields and gets null keys" gone1 '.item == "#'"$ITEM_GONE"'" and .flags == ["no-round"] and has("item_source") and .item_source == null and has("machine") and .machine == null and has("tool") and has("tool_version") and has("cwd") and .tool == null'

# --- --report lines ------------------------------------------------------------------------------------------------------------------------
jq -c 'select(.agent_id != "gone1")' "$log" >"$log.tmp" && mv "$log.tmp" "$log"
out="$("$sl" --profile "$prof" --log "$log" --report 2>&1)"; rc=$?; check "fields report" 0 "$rc"
matches "report: item_source counts" "item source: start $WANT_SOURCE_START  description $WANT_SOURCE_DESCRIPTION  handoff $WANT_SOURCE_HANDOFF  prompt $WANT_SOURCE_PROMPT  none $WANT_SOURCE_NONE" "$out"
matches "report: no-item share among agents that can have an item" 'no-item among agents with an item: '"$WANT_NO_ITEM_COUNT"' of '"$WANT_ITEM_AGENTS"' \('"$WANT_NO_ITEM_PCT"'%\)' "$out"
matches "report: runs per tool" "runs per tool: $TOOL_FIXTURE $WANT_TOOL_RUNS, unknown 1" "$out"
matches "report: runs per machine" "runs per machine: ($MACHINE_OVERRIDE_A $WANT_TOOL_RUNS, $MACHINE_OVERRIDE_B 1|$MACHINE_OVERRIDE_B 1, $MACHINE_OVERRIDE_A $WANT_TOOL_RUNS)" "$out"
matches "report: later fixes n/a with no landed items" 'later fixes: n/a' "$out"
# --- the prompt fallback ignores keys that are not issue keys; --report shows later-fixes' line -------------------------
readonly -a NOT_KEY_PROMPTS=("Use SHA-256 for the digest" "Write it as UTF-8")
readonly ITEM_PROMPT_REAL=12
readonly STUB_EXIT=3
readonly LANDED_AGE_DAYS=40
readonly FIX_AGE_DAYS=38
readonly SECONDS_PER_DAY_FIX=86400
readonly ITEM_LANDED=7
prof="$tmp/profG"; mkdir -p "$prof"; log="$tmp/notkey/stages.jsonl"; mkdir -p "$tmp/notkey"
rf nk1 builder "build it" "${NOT_KEY_PROMPTS[0]}"
rf nk2 builder "build it" "${NOT_KEY_PROMPTS[1]} for #${ITEM_PROMPT_REAL}"
rf nk3 builder "build it" "${NOT_KEY_PROMPTS[1]} and TICKET-4, SHA-256 too"
"$sl" --profile "$prof" --log "$log" >/dev/null 2>&1; rc=$?; check "not-key prompts run" 0 "$rc"
field_is "a prompt with only SHA-256 leaves item null" nk1 '.item == null and .item_source == null and (.flags | index("no-item") != null)'
field_is "a prompt with UTF-8 and #12 yields #12" nk2 '.item == "#'"$ITEM_PROMPT_REAL"'" and .item_source == "prompt"'
field_is "UTF-8, SHA-256 and one real key yield the key" nk3 '.item == "TICKET-4" and .item_source == "prompt"'

# --report: a real later-fixes line from a temp repository, and a failure that is not n/a.
lrepo="$tmp/later-repo"; mkdir -p "$lrepo"
git -C "$lrepo" init -q -b main; git -C "$lrepo" config user.email t@example.com; git -C "$lrepo" config user.name t
lcommit() {   # lcommit DAYS_AGO SUBJECT TRAILER: change x.txt, commit dated that long ago
  local when=$(($(date +%s) - $1 * SECONDS_PER_DAY_FIX))
  echo "$2" >>"$lrepo/x.txt"; git -C "$lrepo" add x.txt
  GIT_AUTHOR_DATE="@$when +0000" GIT_COMMITTER_DATE="@$when +0000" git -C "$lrepo" commit -q -m "$2

$3"
}
lcommit $((LANDED_AGE_DAYS + 1)) "chore: base" ""
lcommit "$LANDED_AGE_DAYS" "feat: x" "Refs: #$ITEM_LANDED"
lcommit "$FIX_AGE_DAYS" "fix: y" ""
llog="$tmp/notkey/later.jsonl"
jq -nc --arg c "$lrepo" --argjson n "$ITEM_LANDED" '{agent_id: "l1", date: "2026-11-27T10:00:00.000Z", agent: "builder", model: "m", minutes: 1, context_peak: 1, output_tokens: 1, item: ("#" + ($n | tostring)), cwd: $c, flags: []}' >"$llog"
out="$("$sl" --profile "$prof" --log "$llog" --report 2>&1)"; rc=$?; check "later fixes report" 0 "$rc"
matches "report: a real later fixes line" '^later fixes: 1 of 1$' "$out"
stubkit="$tmp/stubkit/bin"; mkdir -p "$stubkit/stages" "$stubkit/outcomes"; cp "$sl" "$stubkit/stages/stage-log"
printf '#!/bin/sh\necho boom >&2\nexit %s\n' "$STUB_EXIT" >"$stubkit/outcomes/later-fixes"; chmod +x "$stubkit/outcomes/later-fixes"
out="$("$stubkit/stages/stage-log" --profile "$prof" --log "$llog" --report 2>&1)"; rc=$?; check "report with a failing later-fixes" 0 "$rc"
matches "report: a failing later-fixes says so" "^later fixes: failed \\(exit $STUB_EXIT\\)\$" "$out"
lacks "report: a failure is not n/a" "later fixes: n/a" "$out"
unset AGENT_KIT_MACHINE

exit "$fails"
