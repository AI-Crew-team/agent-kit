#!/usr/bin/env bash
# next-step: refuse to end a turn whose closing advice names a stage that would stop at its first check.
# Registered on Stop. Validate the next stage against the checks that would run when it starts.
#
# Acts only in a project with an agent-kit.json (found from the hook's cwd the way kit/bin/lib.sh finds it).
# Reads the last TAIL_LINES non-empty lines of last_assistant_message and collects the stage commands there:
# `/planning`, `/build`, `/playtest` with an item id, and `/release`, in any wording, a backtick between command
# and id allowed. Any other slash word is not a stage command. Two paths:
#   Run next: the last line that starts (after markup) with "Run next" and the lines after it are a stop block's next
#     step, which names one stage command (docs/stages.md). Two or more different ones block; next-step also checks
#     the first one with an id, and a refusal joins the same block.
#   prose: no Run next line. Several items and their later stages may be named, so there is no chain rule. Per item,
#     its earliest stage (planning, build, playtest) goes through kit/bin/gates/next-step, at most MAX_ITEMS items,
#     each call started before the start budget (4 s; AGENT_KIT_NEXT_STEP_START_BUDGET_S sets another, a positive whole number). The block asks the agent to name the right command in plain text.
#   In prose, suppress a refusal that asks for the stage command the owner already started.
#   A chain under another heading is read as prose, so only each item's earliest stage is checked.
#   A ship command (/approve-ship, /auto-ship) is no stage command, so it is never part of a chain.
# When the last stage command typed in the transcript is `/build <N>`, kit/bin/gates/build-ended N must exit 0; it gets this
# session's id as AGENT_KIT_SESSION_ID, so that the finish of an item built in slices is asked of its holder only.
# A build that finished slice review still needs a handoff. A later /playtest or /release command ends the build
# check because the item may have landed and its branch may have been deleted.
# While background work started in this turn is still pending, the hook stays quiet. Closing prose at that point
# may describe a later stage, and handoff checks may still be pending.
# A command the owner typed by their own name for a stage (an alias skill install renders from BRAIN/skill-names.tsv,
# marked `<!-- agent-kit alias-of: STAGE -->`, in $CLAUDE_CONFIG_DIR/skills) counts as that stage.
# Show each distinct reason at most twice per session. The hook stores a cksum of the reason, one per showing,
# next-step-sessions/ next to its log, named by a cksum of session_id. The third showing of a text and later ones print
# nothing, let the turn end, and write one log line with result `muted`. A different text counts on its own. With no
# session_id in the input, nothing is muted. Files older than SESSION_KEEP_DAYS are removed whenever the hook has a
# text to show.
# A block happens once. When the session is already continuing because of a Stop hook (stop_hook_active), the turn
# ends and the owner sees the line as a systemMessage instead, so it never loops.
# The thread handoff (docs/t3-handoff.md), a last check that runs only when nothing above found a problem and
# kit/bin/stages/thread-handoff exits 0 (setting "thread_handoff": true, a T3CODE_THREAD_ID, not the loop; with the
# setting off that one call is its whole cost). A stage ended when the Run next section names exactly one /planning, /build or
# /playtest with an id that next-step passes and does not say "in this session", or, with no Run next section, a heading line
# `## planning done: #N` (also build, playtest; any heading level, `#` optional) anywhere in the message names a stage that
# next-step passes: planning -> build, build -> playtest, playtest -> build only when the message says "not ready" (none after a
# planning whose autoloop is on). The turn is then sent back, once per turn (this hook's own fixed phrase in an isMeta line of
# the turn means it was), also when stop_hook_active, unless the transcript shows the next thread opened: a main-chain
# t3_thread_launch or create_threads call whose prompt names a stage command with an id, in this turn whatever its result, or
# earlier with a result that is no error and after the last stage command the owner typed. The block starts `next-step: `
# like the others; it counts toward the showings limit below. Without a session_id and with stop_hook_active it stays silent.
# A `## build done: #N slice <id>` heading ends one slice of several: no thread, whatever stands under Run next.
# For this check, text inside a ``` fence is a quotation and is ignored, and a user line with isSidechain or isCompactSummary
# starts no turn and is no typing by the owner. A `planning done` heading whose item has the autoloop on (stages/autoloop-on)
# ends the check silently, with or without a Run next section, except when Run next names a /planning (an XL's first child,
# for which no loop starts). With no Run next section, `not ready` counts only on a
# `Verdict:` line (bold or not).
# Whether next-step passes is asked first: a stage that may not start (a planning that waits for its docs request) is asked
# for nothing.
# The parent's command (kit/bin/slices/parent-command) adds two rules. Under Run next, a `/build <N> slice:X` line, and a
# `/planning <N>` beside a ship command of the same item, ask for no thread. A planning done heading with no Run next, whose
# parent-command lines ship that item, is sent back to print those lines instead of opening a thread; when parent-command
# fails or prints something else (an XL, one slice), the rule above holds.
# Misses: a command without its slash ("playtest 8"), one only further up the message, and other projects than cwd's. For the
# handoff: prose with neither a Run next stage command nor a done heading, a heading without an id that has a digit, and a
# transcript the hook cannot read.
# The transcript is parsed once: one jq pass writes a slim copy (mode 600 temp file, removed on every exit) with the lines
# and fields the passes below read, tool results without their bodies, and the launch tool calls. The passes read that copy.
# When it cannot be made they read the transcript itself, as before.
# Each block (result `shown`) or muting (result `muted`) is appended to $AGENT_KIT_NEXT_STEP_LOG (default ~/.local/state/agent-kit/next-step.jsonl).
# Fails open: any error, or next-step exit 2, means no output, exit 0. Off: AGENT_KIT_NEXT_STEP=off. Start budget in seconds: AGENT_KIT_NEXT_STEP_START_BUDGET_S (default 4; anything but a positive whole number means 4). Works with bash 3.2.

readonly TAIL_LINES=15
readonly MAX_ITEMS=2         # prose: items checked per turn
readonly START_BUDGET_DEFAULT_S=4   # start a next-step call only before this; it may take 10 s, the hook has 15
readonly SWITCH_OFF=off
readonly SWITCH_ON=on
readonly EXTRA_PATH=/opt/homebrew/bin:/usr/local/bin
readonly KIT_BIN_REL=../../bin
readonly NEXT_STEP=gates/next-step
readonly BUILD_ENDED=gates/build-ended
readonly CLAUDE_DIR_DEFAULT_REL=.claude
readonly LOG_DEFAULT_REL=.local/state/agent-kit/next-step.jsonl
readonly LOG_UMASK=077
readonly SESSIONS_DIR=next-step-sessions   # next to the log
readonly MAX_SHOWN=2                       # showings of one text per session
readonly SESSION_KEEP_DAYS=30
readonly RESULT_SHOWN=shown
readonly RESULT_MUTED=muted
readonly PERL_SLURP=-0777
readonly RANK_PLANNING=1
readonly RANK_BUILD=2
readonly RANK_PLAYTEST=3
readonly EXIT_REFUSED=1
readonly THREAD_HANDOFF=stages/thread-handoff
readonly AUTOLOOP_ON=stages/autoloop-on
readonly HANDOFF_PHRASE="the stage ended and no thread was opened"
readonly PARENT_PHRASE="the stage ended without the parent's command"
readonly PARENT_COMMAND=slices/parent-command
readonly LAUNCH_TOOLS='(t3_thread_launch|create_threads)$'
readonly SLIM_PREFIX=next-step-slim
readonly FENCE_LINE='^\s*```'
readonly NOT_READY_LINE='^[\s>*_-]*verdict\s*:[\s*_]*not ready'
readonly STAGE_ID='[A-Za-z0-9._-]*\d[A-Za-z0-9._-]*'   # an item id has a digit
readonly NAMED_STAGE_PATTERN="(?<![\\w/.-])[/$]([\\w-]+)[ \\t]+#?$STAGE_ID"
# The slim copy of the transcript: per line only what the passes below read. Malformed lines are dropped.
readonly SLIM_JQ='
  def blk: if type != "object" then {} elif .type == "text" then {type, text}
    elif .type == "tool_result" then {type, tool_use_id, is_error: (.is_error == true)} else {type} end;
  def launch: select(.type? == "tool_use" and ((.name // "") | test($tools)))
    | {type, id, name, input: (.input | objects | {message, threads: [.threads | arrays | .[] | objects | {prompt}]})};
  fromjson? | select(type == "object")
  | if .type == "user" then
      {type, isMeta, isSidechain, isCompactSummary,
       toolUseResult: (.toolUseResult | if type == "object" then {backgroundTaskId, isAsync, agentId} else null end),
       message: {content: ((.message | objects | .content | if type == "string" then . elif type == "array" then map(blk) else null end) // null)}}
    elif .type == "assistant" then
      ([.message | objects | .content | arrays | .[] | objects | launch]) as $l
      | if ($l | length) > 0 then {type, isSidechain, message: {content: $l}} else empty end
    else empty end'
SLIM=""
# One jq pass over the transcript: prints skip when the next thread was opened (or tried) or this hook already spoke this turn.
readonly HANDOFF_SEEN_JQ='
  def utext: .message.content | if type == "string" then . elif type == "array" then (.[0] | select(.type? == "text") | .text) else empty end;
  def person: select(.type == "user" and .isMeta != true and .isSidechain != true and .isCompactSummary != true) | utext | select((test("<task-notification>") or test("<agent-message")) | not);
  def isstage: . == "planning" or . == "build" or . == "playtest" or . == "release";
  ($al | split(" ") | map(select(contains("=")) | split("=") | {(.[0]): .[1]}) | add // {}) as $alias
  | [inputs | fromjson? | select(type == "object")] | to_entries as $e
  | ([$e[] | select(.value | person | true) | .key] | max // -1) as $turn
  | ([$e[] | select(.value | person | [scan("<command-name>/([\\w-]+)</command-name>") | .[0] | ($alias[.] // .) | select(isstage)] | length > 0) | .key] | max // -1) as $typed
  | ([$e[] | select(.value.type == "user") | .value.message.content | arrays | .[] | select(.type? == "tool_result")
      | {id: .tool_use_id, err: (.is_error == true)}]) as $results
  | ([$e[] | select(.value.type == "assistant" and .value.isSidechain != true) | .key as $k | .value.message.content | arrays | .[]
      | select(.type? == "tool_use" and ((.name // "") | test($tools)))
      | {k: $k, id: .id, named: ([.input | objects | .message?, (.threads | arrays | .[] | objects | .prompt?)] | map(strings)
          | map([scan($named) | (.[0] | ($alias[.] // .)) | select(. != "release" and isstage)] | length > 0) | any)}
      | select(.named)]) as $launches
  | if ([$launches[] | . as $l | select($l.k >= $turn or (([$results[] | select(.id == $l.id and (.err | not))] | length > 0) and $l.k > $typed))] | length > 0)
       or ([$e[] | select(.key > $turn and .value.type == "user" and .value.isMeta == true)
            | .value.message.content | (if type == "string" then . elif type == "array" then map(.text? // "") | join(" ") else "" end)
            | select(contains($phrase) or contains($parent))] | length > 0)
    then "skip" else empty end'
readonly ALIAS_LINE_TO_PAIR='s|^.*/skills/\([^/]*\)/SKILL\.md:<!-- agent-kit alias-of: \([a-z-]*\) -->$|\1=\2|p'

# make_slim: write the slim copy of the transcript to SLIM; fails (SLIM empty) when it cannot be made.
make_slim() {
  SLIM="$(mktemp "${TMPDIR:-/tmp}/$SLIM_PREFIX.XXXXXX" 2>/dev/null)" || { SLIM=""; return 1; }
  jq -cR --arg tools "$LAUNCH_TOOLS" "$SLIM_JQ" "$transcript" >"$SLIM" 2>/dev/null || { rm -f "$SLIM"; SLIM=""; return 1; }
}
cleanup() { [ -z "$SLIM" ] || rm -f -- "$SLIM"; }

# closing_split MESSAGE: sets the caller's tail (the last TAIL_LINES non-empty lines, blank lines dropped; with a Run next
# line only that line and what follows it) and runnext (true or false).
closing_split() {
  local from
  tail="$(printf '%s\n' "$1" | tr -d '\r' | awk 'NF' | tail -n "$TAIL_LINES")"
  runnext=false
  from="$(printf '%s\n' "$tail" | perl -ne '$n = $. if /^[\s#*>|\d.-]*run next\b/i; END { print $n // "" }')"
  if [ -n "$from" ]; then runnext=true; tail="$(printf '%s\n' "$tail" | tail -n "+$from")"; fi
}

# stage_commands: from the tail on stdin, the distinct `stage id` pairs (id empty for /release) in order.
stage_commands() {
  perl -ne '
    BEGIN { }
    while (m{(?<![\w/.-])/(planning|build|playtest|release)(?![\w-])`?(?:\s+#?([A-Za-z0-9._-]*\d[A-Za-z0-9._-]*))?}g) {
      my ($s, $id) = ($1, $2 // "");
      $id =~ s/[._-]+$//;
      next if $s ne "release" && $id eq "";
      print "$s $id\n" unless $seen{"$s $id"}++;
    }'
}

# The handoff's helpers read main's locals (msg, transcript, view, cwd, bin, passed, started, budget).
# strip_fences: the message on stdin without fenced code blocks (an unclosed fence runs to the end).
strip_fences() {
  FENCE_RE="$FENCE_LINE" perl -ne 'BEGIN { $re = qr/$ENV{FENCE_RE}/ } if (/$re/) { $in ^= 1; next } print unless $in'
}
# done_heading: from the message on stdin, "STAGE ID NOT_READY SLICE" of its last done heading (NOT_READY is 1 with a not ready
# verdict line, SLICE is 1 for a `build done: #ID slice <id>` heading).
done_heading() {
  NOT_READY_RE="$NOT_READY_LINE" perl -ne '
    BEGIN { $re = qr/$ENV{NOT_READY_RE}/i }
    if (m{^\s*#+\s*(planning|build|playtest)\s+done:\s*#?('"$STAGE_ID"')(\s+slice\s+#?'"$STAGE_ID"')?}i) {
      ($s, $id) = (lc $1, $2); $sl = ($s eq "build" && defined $3) ? 1 : 0; $id =~ s/[._-]+$//; }
    $nr = 1 if /$re/;
    END { print "$s $id " . ($nr ? 1 : 0) . " $sl\n" if $s }'
}
# handoff_target: prints "STAGE ID" for the stage a done stage hands over to, or nothing. Reads the caller's tail, runnext,
# cmds, hstage, hid and hnr.
handoff_target() {
  if [ "$runnext" = true ]; then
    [ "$(printf '%s\n' "$cmds" | sed '/^$/d' | wc -l | tr -d ' ')" -eq 1 ] || return 0
    printf '%s\n' "$tail" | grep -qi 'in this session' && return 0
    local cstage cid
    read -r cstage cid <<<"$(printf '%s\n' "$cmds" | awk '$2 != "" && $1 != "release" { print $1, $2 }')"
    [ -n "$cid" ] || return 0
    # The parent's second line is no stage that ended: the owner picks between it and the ship command.
    case "$cstage" in
      build) ! printf '%s\n' "$tail" | grep -Eq "/build\`?[[:space:]]+#?$cid\`?[[:space:]]+slice:" || return 0 ;;
      planning) ! printf '%s\n' "$tail" | grep -Eq "[/\$](approve|auto)-ship\`?[[:space:]]+#?$cid($|[^A-Za-z0-9_-])" || return 0 ;;
    esac
    echo "$cstage $cid"
    return 0
  fi
  case "$hstage" in
    planning) echo "build $hid" ;;
    build) echo "playtest $hid" ;;
    playtest) [ "$hnr" != 1 ] || echo "build $hid" ;;
  esac
}

# handoff_problem: the problem text (without the `next-step: ` prefix) when the thread handoff applies, a stage ended and no
# next thread was opened or tried; nothing otherwise, also on any error.
handoff_problem() {
  [ -f "$transcript" ] && [ -x "$bin/$THREAD_HANDOFF" ] && (cd "$cwd" && "$bin/$THREAD_HANDOFF") 2>/dev/null || return 0
  local stage n skip text tail runnext cmds hstage hid hnr hslice
  text="$(printf '%s\n' "$msg" | tr -d '\r' | strip_fences)"
  closing_split "$text"
  cmds="$(printf '%s\n' "$tail" | stage_commands)"
  read -r hstage hid hnr hslice <<<"$(printf '%s\n' "$text" | done_heading)"
  [ "$hslice" != 1 ] || return 0
  read -r stage n <<<"$(handoff_target)"
  [ -n "$n" ] || return 0
  skip="$(jq -nrR --arg al "$AGENT_KIT_STAGE_ALIASES" --arg phrase "$HANDOFF_PHRASE" --arg parent "$PARENT_PHRASE" --arg named "$NAMED_STAGE_PATTERN" --arg tools "$LAUNCH_TOOLS" "$HANDOFF_SEEN_JQ" "$view" 2>/dev/null)" || return 0
  [ -z "$skip" ] || return 0
  if [ "$hstage" = planning ] && [ "$stage" != planning ]; then   # an XL names its first child's /planning and starts no loop
    [ $((SECONDS - started)) -lt "$budget" ] || return 0
    (cd "$cwd" && "$bin/$AUTOLOOP_ON" "$hid" >/dev/null 2>&1) && return 0
  fi
  case "$passed" in
    *"$stage $n"$'\n'*) ;;
    *)
      [ $((SECONDS - started)) -lt "$budget" ] || return 0
      (cd "$cwd" && CLAUDE_CODE_SESSION_ID="" "$bin/$NEXT_STEP" "$stage" "$n" >/dev/null 2>&1) || return 0 ;;
  esac
  if [ "$hstage" = planning ] && [ "$runnext" = false ] && [ -x "$bin/$PARENT_COMMAND" ]; then
    [ $((SECONDS - started)) -lt "$budget" ] || return 0
    local lines
    lines="$(cd "$cwd" && "$bin/$PARENT_COMMAND" "$hid" 2>/dev/null)" || lines=""
    # Only lines that ship this item count: an XL names its children, and keeps the thread rule.
    case "$lines" in
      *"approve-ship $hid\`"*)
        printf '%s. Run kit-bin/slices/parent-command %s --in-t3 and print its lines word for word under Run next, after the /clear line. Open no thread: the owner types the ship command.' \
          "$PARENT_PHRASE" "$hid"
        return 0 ;;
    esac
  fi
  local xl=""
  [ "$hstage" != planning ] || [ "$runnext" = true ] || xl=" For an XL, open its first child's thread instead, with /planning and the child's id."
  printf '%s. The thread handoff is on: open the next thread now with t3_thread_launch, with /%s %s on the first line of its message.%s An open question is no reason to wait: put it in that message. Rules: kit-docs/t3-handoff.md. If the launch fails or the code the next stage needs is missing from its base, keep the Run next block and name that under Review before continuing.' \
    "$HANDOFF_PHRASE" "$stage" "$n" "$xl"
}

main() {
  [ "${AGENT_KIT_NEXT_STEP:-$SWITCH_ON}" = "$SWITCH_OFF" ] && return 0
  local started=$SECONDS
  local budget="${AGENT_KIT_NEXT_STEP_START_BUDGET_S:-$START_BUDGET_DEFAULT_S}"
  case "$budget" in ''|*[!0-9]*|0) budget=$START_BUDGET_DEFAULT_S ;; esac
  # A GIT_DIR left in the environment would point the check at another repo than cwd.
  local v; for v in $(env | sed -n "s/=.*//;/^GIT_/p"); do unset "$v"; done
  export PATH="$PATH:$EXTRA_PATH"
  command -v jq >/dev/null 2>&1 || return 0
  local input; input="$(cat)"
  [ -n "$input" ] || return 0
  local msg cwd active transcript session
  msg="$(jq -r '.last_assistant_message // ""' <<<"$input" 2>/dev/null)" || return 0
  transcript="$(jq -r '.transcript_path // ""' <<<"$input" 2>/dev/null)" || return 0
  session="$(jq -r '.session_id // ""' <<<"$input" 2>/dev/null)" || return 0
  cwd="$(jq -r '.cwd // ""' <<<"$input" 2>/dev/null)" || return 0
  active="$(jq -r '.stop_hook_active // false' <<<"$input" 2>/dev/null)" || return 0
  [ -d "$cwd" ] || return 0

  local bin; bin="$(cd "$(dirname "$0")/$KIT_BIN_REL" 2>/dev/null && pwd)" || return 0
  [ -x "$bin/$NEXT_STEP" ] && [ -x "$bin/$BUILD_ENDED" ] && [ -f "$bin/lib.sh" ] || return 0
  local adapter; adapter="$(cd "$cwd" && source "$bin/lib.sh" && project_config)" || return 0
  [ -n "$adapter" ] || return 0

  local problem="" ended="" item out rc running="" passed="" handoff="" view="$transcript"
  # Typed aliases of the stages: "own=stage" words for the perl below.
  # One grep over every skill: the hook has a 4 s start budget, and a process per skill folder ate into it.
  local aliases
  aliases="$(grep -H -m 1 '^<!-- agent-kit alias-of: [a-z-]* -->$' "${CLAUDE_CONFIG_DIR:-$HOME/$CLAUDE_DIR_DEFAULT_REL}"/skills/*/SKILL.md 2>/dev/null \
    | sed -n "$ALIAS_LINE_TO_PAIR" | tr '\n' ' ')"
  export AGENT_KIT_STAGE_ALIASES="$aliases"
  if [ -f "$transcript" ]; then
    ! make_slim || view="$SLIM"
    # Background work started in this turn (since the last message that woke the session; a hook's own feedback line
    # does not count) that has not reported, or an agent whose interim notice says it is still waiting: the turn is a
    # pause, not an ending, so its closing lines are plans and the handoff is expected to be stale. Stay quiet. A Bash
    # task ends with a task-notification; an agent ends with its hand-back message or a task-notification that is not
    # the "has not reported yet" one. Only this turn counts: a task whose end the transcript never records would
    # otherwise switch the hook off for the rest of the session.
    local pending
    pending="$(jq -rR 'fromjson? | select(.type == "user") | (.isMeta == true) as $meta
        | ((.toolUseResult | objects | (.backgroundTaskId // (select(.isAsync == true) | .agentId)) // empty | "L \(.)"),
           (.message.content | if type == "string" then . elif type == "array" then (.[] | select(.type? == "text") | .text) else empty end
             | ((select($meta | not) | "T"),
                (select(test("<task-notification>")) | (if test("has not reported yet") then "L" else "D" end) as $k
                 | scan("<task-id>([^<]+)</task-id>") | "\($k) \(.[0])"),
                (scan("<agent-message from=\"([^\"]+)\"") | "D \(.[0])"))))' "$view" 2>/dev/null \
      | awk '$1 == "T" { split("", l) } $1 == "L" { l[$2] = 1 } $1 == "D" { delete l[$2] } END { for (i in l) { print i; exit } }')"
    [ -z "$pending" ] || return 0

    # The item of the last `/build <N>` the owner typed in this session, as the transcript records a command.
    # Only messages the owner typed: a user line whose content is a string or starts with a text block. A tool result
    # that quotes a command (the agent reading this file, a grep of transcripts) must not end the /build.
    item="$(jq -rR 'fromjson? | select(.type == "user") | .message.content
        | if type == "string" then . elif type == "array" then (.[0] | select(.type? == "text") | .text) else empty end' \
        "$view" 2>/dev/null | perl "$PERL_SLURP" -ne 'BEGIN { %a = map { split /=/ } split " ", $ENV{AGENT_KIT_STAGE_ALIASES} // ""; } while (m{^<command-name>/([\w-]+)</command-name>(?:\n<command-args>\s*#?([A-Za-z0-9._-]+))?}mg) { my ($c, $id) = ($a{$1} // $1, $2); next unless $c =~ /^(build|playtest|release)$/; if ($c ne "build") { $last = "" } elsif (defined $id) { $last = $id } } END { print $last // "" }' 2>/dev/null)"
    if [ -n "$item" ]; then
      out="$(cd "$cwd" && AGENT_KIT_SESSION_ID="$session" "$bin/$BUILD_ENDED" "$item" 2>/dev/null)"; rc=$?
      [ "$rc" -eq "$EXIT_REFUSED" ] && problem="${out#build-ended: }" && ended=1
    fi
    # The stage command the owner typed last names the stage this session is running.
    running="$(jq -rR 'fromjson? | select(.type == "user") | .message.content
        | if type == "string" then . elif type == "array" then (.[0] | select(.type? == "text") | .text) else empty end' \
        "$view" 2>/dev/null | perl "$PERL_SLURP" -ne 'BEGIN { %a = map { split /=/ } split " ", $ENV{AGENT_KIT_STAGE_ALIASES} // ""; } while (m{^<command-name>/([\w-]+)</command-name>(?:\n<command-args>\s*#?([A-Za-z0-9._-]+))?}mg) { my ($c, $id) = ($a{$1} // $1, $2); next unless $c =~ /^(planning|build|playtest|release)$/; $last = "$c " . ($id // "") } END { print $last // "" }' 2>/dev/null)"
  fi

  # The tail, blank lines dropped. With a Run next line, only that line and what follows it count.
  local tail runnext
  closing_split "$msg"

  # Distinct `stage id` pairs (id empty for /release) in that text, in order.
  local cmds
  cmds="$(printf '%s\n' "$tail" | stage_commands)" || return 0
  local count stage n next="" checks="" refusal
  count="$(printf '%s\n' "$cmds" | sed '/^$/d' | wc -l | tr -d ' ')"
  if [ "$runnext" = true ]; then
    # Run next: one stage command; next-step checks the first one with an id.
    [ "$count" -gt 1 ] && next="your closing lines name $count stage commands ($(printf '%s\n' "$cmds" | sed 's|^|/|; s/ $//' | paste -sd, - | sed 's/,/, /g')). A stop block names only the next one; the later steps live in the handoff."
    checks="$(printf '%s\n' "$cmds" | awk '$2 != "" { print; exit }')"
  else
    # Prose: no chain rule. Per item, its earliest stage, items in order of first mention, at most MAX_ITEMS.
    checks="$(printf '%s\n' "$cmds" | awk -v max="$MAX_ITEMS" -v r_planning="$RANK_PLANNING" -v r_build="$RANK_BUILD" -v r_playtest="$RANK_PLAYTEST" '
      $2 == "" { next }
      { r = ($1 == "planning") ? r_planning : ($1 == "build") ? r_build : r_playtest
        if (!($2 in rank)) { order[++k] = $2; rank[$2] = r; st[$2] = $1 }
        else if (r < rank[$2]) { rank[$2] = r; st[$2] = $1 } }
      END { for (i = 1; i <= k && i <= max; i++) print st[order[i]], order[i] }')"
  fi
  while read -r stage n; do
    [ -n "$n" ] || continue
    # One next-step build may wait 10 s on tracker.size when item.md has no size; the hook has 15 s.
    [ $((SECONDS - started)) -lt "$budget" ] || break
    # Without the session id: the gate notes its result for the session that ran it, and this check is not the session's own.
    out="$(cd "$cwd" && CLAUDE_CODE_SESSION_ID="" "$bin/$NEXT_STEP" "$stage" "$n" 2>/dev/null)"; rc=$?
    [ "$rc" -eq 0 ] && passed="$passed$stage $n"$'\n'
    if [ "$rc" -eq "$EXIT_REFUSED" ]; then
      refusal="${out#next-step: }"
      # Prose mid-stage: a refusal that asks for the stage this session is running is a plan, not wrong advice.
      if [ "$runnext" = false ] && [ -n "${running#* }" ]; then
        case "$refusal" in *"Run /$running first"*) continue ;; esac
      fi
      next="$next${next:+ }$refusal"
    fi
  done <<<"$checks"
  problem="$problem${problem:+${next:+ }}$next"
  if [ -z "$problem" ]; then problem="$(handoff_problem)"; handoff="${problem:+1}"; fi
  [ -n "$problem" ] || return 0
  [ -z "$handoff" ] || [ "$active" != true ] || [ -n "$session" ] || return 0

  local log="${AGENT_KIT_NEXT_STEP_LOG:-$HOME/$LOG_DEFAULT_REL}" result="$RESULT_SHOWN"
  # Remember the text for this session; the third showing is muted.
  local dir; dir="$(dirname "$log")/$SESSIONS_DIR"
  find "$dir" -type f -mtime "+$SESSION_KEEP_DAYS" -delete 2>/dev/null
  if [ -n "$session" ]; then
    if (umask "$LOG_UMASK"; mkdir -p "$dir") 2>/dev/null; then
      local file key seen
      file="$dir/$(printf '%s' "$session" | cksum | tr -d ' ')"
      key="$(printf '%s' "$problem" | cksum | tr -d ' ')"
      seen="$(grep -cx "$key" "$file" 2>/dev/null)"
      if [ "${seen:-0}" -ge "$MAX_SHOWN" ]; then result="$RESULT_MUTED"; else (umask "$LOG_UMASK"; echo "$key" >>"$file") 2>/dev/null; fi
    fi
  fi
  if mkdir -p "$(dirname "$log")" 2>/dev/null; then
    (umask "$LOG_UMASK"; jq -nc --arg ts "$(date -u +%Y-%m-%dT%H:%M:%SZ)" --arg cwd "$cwd" --arg p "$problem" \
      --argjson again "$active" --arg r "$result" '{ts: $ts, cwd: $cwd, problem: $p, second_try: $again, result: $r}' >>"$log") 2>/dev/null || true
  fi
  [ "$result" = "$RESULT_MUTED" ] && return 0
  if [ -n "$handoff" ]; then
    jq -nc --arg r "next-step: $problem" '{decision: "block", reason: $r}'
  elif [ "$active" = true ]; then
    jq -nc --arg m "next-step: the next command in this reply may be wrong. $problem" '{systemMessage: $m}'
  else
    local ask="Fix it, then end the turn with a stop block that names the one stage that can start now."
    [ "$runnext" = true ] || [ -n "$ended" ] || ask="Name that command instead. Print a stop block only if a stage just ended."
    jq -nc --arg r "next-step: $problem $ask" '{decision: "block", reason: $r}'
  fi
}

trap cleanup EXIT
trap 'exit 1' HUP INT TERM
main 2>/dev/null || true
exit 0
