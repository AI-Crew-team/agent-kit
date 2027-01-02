#!/usr/bin/env bash
# command-guard TOOL: the kit's PreToolUse guard for Codex, Grok and Antigravity (TOOL is codex, grok or antigravity), and
# for Claude Code's PowerShell tool (TOOL is claude). Claude Code has the hooks it runs on for Bash; these get one entry
# point that does what those do. It reads the tool's payload on
# stdin and answers in the tool's own denial format, or prints nothing so the tool's own permissions apply. It never answers
# "allow" or "ask": an auto-approve mode could answer a prompt.
#
# Per tool, kept as data: maps/TOOL.jq turns the payload into {command, cwd, session_cwd, session_id,
# edit, truncated, paths}; tools.json holds the tool's label, settings folder, denial shape, wording for a background job, the keys of its calls that name a
# file (path_keys) and the files that register a hook or hold permissions (settings).
#
# Refuses, in this order, and the first refusal wins:
#   - a call it cannot read whole: a command over MAX_COMMAND_BYTES (the matchers are slow on one), and a shell or file
#     write that the tool cut short (Grok above 131072 bytes). A file write of any size still has its path checked.
#   - a recursive rm, however its options are written (../temp-rm): the answer is the command to run instead for temp
#     files, else to list the paths and ask the owner. When temp-rm breaks off, the deny list below is asked first, and
#     what it lets through is refused unchecked.
#   - what settings/claude/deny.json lists, all of it (a tool's own rules drop some entries): ../agy-guard/denied.pl holds
#     commands against the Bash entries, and paths and command words against the Read entries. An Edit entry applies to the
#     files a writing call names, anchored at the tool's own settings folder where Claude's entry is anchored at its own,
#     and so does each settings file of tools.json. A path is read as given, trimmed, with ~ and $HOME expanded, joined to
#     the folder and with . and .. resolved. Only the values under a path key are paths, never other text of a call.
#   - a land command or a merge of a pull or merge request (../merge-word), a push to a long-lived branch (../push-guard), a kill by name (../kill-guard), the full check where the pipeline runs it (../check-guard), a job
#     in the background (../bg-job) and a commit or request of an item whose spec is only here (../spec-guard). Each gets the Claude PreToolUse JSON for Bash. A land, a merge or a push of the dev branch
#     passes when the owner's latest message in the session approves it, by the rules of Claude Code: owner_transcript hands the
#     two guards what the owner typed. A session where nothing proves who typed is refused all three,
#     except a push in a repository the owner listed in push_guard_off_in. push-guard alone also gets session_cwd, the
#     session's folder: cwd is the call's own folder when it names one.
#     A folder that does not exist runs them from / (a push of a named long-lived branch still shows), and a command that
#     names a land is refused there, because the project's own land command cannot be read.
# A command of the session itself that passes all of this goes to ../leftovers/record.sh, which notes the folders and temp
# paths it names and whether it lands or releases work, never its text.
# PowerShell: on Windows (AGENT_KIT_OS=windows, as kit/bin/windows/run sets it) a shell command of Codex or Grok is
# PowerShell text, and so is every call of TOOL claude. powershell.pl turns it into the Bash form the checks above read; a
# command it cannot read for certain, or a failure of the reader, is refused. The paths it writes are held against the Edit
# entries and the settings files too.
# AGENT_KIT_TEMP_RM, AGENT_KIT_MERGE_WORD, AGENT_KIT_PUSH_GUARD, AGENT_KIT_KILL_GUARD, AGENT_KIT_BG_JOB and AGENT_KIT_SPEC_GUARD=off turn their refusals off. Without jq
# or perl a call that names a land, a merge or a push is refused, and any other passes. A payload it cannot read, or a TOOL it
# does not know: no output, exit 0. Works with bash 3.2.
#
# Hook limit: 60 seconds. Whatever registers this hook has to give it that long: with less, the tool stops it before it can
# answer and runs the command unchecked.
# The whole run has one deadline (DEADLINE_S, counted from the start; ../push-guard/guard.sh), well below that limit, and
# each hook it calls gets less than what is left of it. When it passes, or a program in the check cannot start or fails, the
# answer is a deny in the tool's own format that says to run the command again by itself, made with builtins only.

HERE="${BASH_SOURCE[0]%/*}"
[ "$HERE" != "${BASH_SOURCE[0]}" ] || HERE=.
case "$HERE" in /*) ;; *) HERE="$PWD/$HERE" ;; esac
readonly HERE
# First, so that the deadline counts from the start.
# shellcheck source=../push-guard/guard.sh
source "$HERE/../push-guard/guard.sh" || exit 0

readonly DEADLINE_S=50
# What a hook it calls leaves of the deadline, to answer and end its own processes in.
readonly INNER_MARGIN_S=5
readonly INNER_LEAST_S=1
readonly TOOL_NAME_RE='^[a-z]+$'
TOOL=""
SHAPE=""
readonly EXTRA_PATH=/opt/homebrew/bin:/usr/local/bin
readonly DENY_REL=../../settings/claude/deny.json
readonly MATCHER_REL=../agy-guard/denied.pl
readonly TOOLS_FILE=tools.json
readonly PS_READER=powershell.pl
readonly CLAUDE_TOOL=claude
readonly OS_WINDOWS=windows
readonly PS_OK=ok
readonly PS_REFUSE=refuse
readonly WRITES_MARK=$'\x1e'
readonly CLAUDE_AGENT=subagent
readonly NEWLINE=$'\n'
readonly MAPS_DIR=maps
readonly GUARDS="merge-word push-guard kill-guard check-guard bg-job spec-guard"
readonly SHAPE_NESTED=nested
readonly PUSH_GUARD=push-guard
readonly TEMP_RM=temp-rm
readonly TEMP_RM_WORD='[rR][mM]|\$['"'"'"]'   # a word written with $'...' can be an rm too
readonly OWNER_GUARDS=" merge-word push-guard "   # the guards the owner's word opens
readonly LIB_REL=../../bin/lib.sh
readonly OWNER_READER_REL=../../bin/landing/owner-record.sh
readonly NO_LOG=/dev/null
readonly RECORDER_REL=../leftovers/record.sh
readonly SHOWN_CHARS=300
readonly MAX_COMMAND_BYTES=32768
readonly UNIT_SEP=$'\x1f'
readonly UNREADABLE_PUSH="cannot tell which branch"
readonly REQUEST_MERGE="this merges a pull or merge request"
readonly LAND_WORD='(^|[^[:alnum:]_])land([^[:alnum:]_]|$)|catch-up'
readonly LANDING_TEXT='land|merge|push|catch-up|glab.*accept'
readonly NO_PROGRAM="command-guard: jq or perl is not installed or not on the PATH, so the kit cannot check a landing, a merge or a push, and this call may hold one. Ask the owner to install the missing program."
readonly NO_FOLDER=/
readonly OWNER_UMASK=077
readonly ASK_OWNER="Ask the owner to run the command in their own terminal"
# One line per entry: the rule as denied.pl reads it, a tab, the entry as the deny list has it. Bash and Read entries stand
# as they are; an Edit entry, for a call that writes a file, becomes a Read entry under the tool's settings folder, and so
# does each settings file of the tool (an entry that starts with / is under that folder).
# shellcheck disable=SC2016  # jq variables
readonly RULES_JQ='
  include "common";
  ($home | posix_path) as $home |
  def row($rule; $shown): [$rule, $shown] | join("\t");
  def anchored: if startswith("/") then $home + . else . end;
  ((.permissions.deny // [])[] as $e
   | if ($e | startswith("Bash(") or startswith("Read(")) then row($e; $e)
     elif $edit and ($e | startswith("Edit(")) then row("Read(" + ($e[5:-1] | anchored) + ")"; $e)
     else empty end),
  (if $edit then $settings[] | row("Read(" + anchored + ")"; "a write to the " + $tool_label + " settings file " + .) else empty end)'
# shellcheck disable=SC2016  # jq variables
readonly DENIAL_JQ='
  if $shape == $nested
  then {hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: $r}}
  else {decision: "deny", reason: $r} end'

# owner_transcript SESSION FILE SUBAGENT: OWNER_FILE becomes a transcript with what the owner typed in this session, in Claude
# Code's shape, so merge-word and push-guard judge it as they do there (../../bin/landing/owner-record.sh). Empty when nothing
# proves it, with the reason in OWNER_WHY. Asked for only when one of the two refuses. The caller removes the file, and main
# does when the deadline ends the check first.
owner_transcript() {
  # Claude Code's own transcript is already in the shape the guards read.
  if [ "$TOOL" = "$CLAUDE_TOOL" ]; then
    OWNER_FILE="$2" OWNER_WHY=""
    [ -n "$2" ] || OWNER_WHY="the payload names no transcript"
    return 0
  fi
  OWNER_FILE="" OWNER_WHY="the kit's reader is missing"
  [ "$3" != true ] || { OWNER_WHY="it is a subagent's session, which no person types in"; return 0; }
  [ -f "$HERE/$OWNER_READER_REL" ] || return 0
  # shellcheck source=../../bin/lib.sh
  source "$HERE/$LIB_REL"
  # shellcheck source=../../bin/landing/owner-record.sh
  source "$HERE/$OWNER_READER_REL"
  # Made here under the name main chose: only a new file of this user's own, never one that is there already.
  (umask "$OWNER_UMASK"; set -C; : >"$OWNER_PATH") || exit 1
  OWNER_FILE="$OWNER_PATH"
  owner_record "$TOOL" "$1" "$2" "$OWNER_FILE" && return 0
  rm -f "$OWNER_FILE"; OWNER_FILE=""
}

# Removes the transcript owner_transcript made, never Claude Code's own.
drop_owner_file() {
  [ -z "$OWNER_FILE" ] || [ "$TOOL" = "$CLAUDE_TOOL" ] || rm -f "$OWNER_FILE"
}

# True when the shell commands of this tool are PowerShell text.
reads_powershell() {
  [ "$TOOL" = "$CLAUDE_TOOL" ] || [ "${AGENT_KIT_OS:-}" = "$OS_WINDOWS" ]
}

ps_refusal() {   # ps_refusal SHAPE WHY
  deny "$1" "command-guard: the kit cannot read this PowerShell command for certain ($2), so it is refused. Run the plain command: each program by its own name with its arguments written out, without aliases, variables or built strings as the command."
}

deny() {   # deny SHAPE REASON
  jq -nc --arg shape "$1" --arg nested "$SHAPE_NESTED" --arg r "$2" "$DENIAL_JQ" || exit 1
  exit 0
}

# SHAPE becomes the denial shape tools.json gives TOOL, read with builtins; exit 1 for a tool it does not list.
tool_shape() {
  local table="" rest
  [[ "$TOOL" =~ $TOOL_NAME_RE ]] || return 1
  IFS= read -r -d '' table <"$HERE/$TOOLS_FILE"
  rest="${table#*"\"$TOOL\": {"}"
  [ "$rest" != "$table" ] || return 1
  rest="${rest#*'"denial": "'}"
  SHAPE="${rest%%'"'*}"
}

# The deny for a check that did not finish. REASON is the kit's own text, with no quote and no backslash.
deny_unchecked() {   # deny_unchecked REASON
  if [ "$SHAPE" = "$SHAPE_NESTED" ]; then guard_deny "$1"
  else printf '{"decision":"deny","reason":"%s"}\n' "$1"; fi
}

guard_reason() {   # guard_reason GUARD ANSWER LABEL FOLDER COMMAND BACKGROUND WHY
  local guard="$1" answer="$2" label="$3" dir="$4" cmd="$5" background="$6" why="$7"
  # A guard that could not finish says so; there is nothing to say about the command.
  case "$answer" in "$GUARD_SLOW"*|"$GUARD_BROKE"*) printf '%s' "command-guard ($guard): $answer"; return 0 ;; esac
  # The owner's word could be read: the guard's own answer says what it lacks.
  if [ -z "$why" ] && [[ "$OWNER_GUARDS" == *" $guard "* ]]; then printf '%s' "command-guard ($guard): $answer"; return 0; fi
  case "$guard" in
    merge-word)
      case "$answer" in
        "$REQUEST_MERGE"*)
          printf '%s' "command-guard (merge-word): this merges a pull or merge request, and this $label session holds no owner's word the kit can read: $why. Do not merge by another route. $ASK_OWNER, in $dir: ${cmd:0:SHOWN_CHARS}" ;;
        *)
          printf '%s' "command-guard (merge-word): this is a land command, and this $label session holds no owner's word the kit can read: $why. Do not land by another route. $ASK_OWNER, in $dir: ${cmd:0:SHOWN_CHARS}" ;;
      esac ;;
    push-guard)
      # A push whose target push-guard cannot read is told to be written out; the owner's word has no part in it.
      case "$answer" in
        *"$UNREADABLE_PUSH"*) printf '%s' "command-guard (push-guard): $answer" ;;
        *) printf '%s' "command-guard (push-guard): $answer This $label session holds no owner's word the kit can read: $why. $ASK_OWNER, in $dir: ${cmd:0:SHOWN_CHARS}" ;;
      esac ;;
    bg-job)
      printf '%s' "command-guard (bg-job): this command puts a job in the shell's background (&, nohup or disown), and such a job ends without telling you. $background" ;;
    *) printf '%s' "command-guard ($guard): $answer" ;;
  esac
}

# What a refusal by the deny list says: a read of a value stays with the owner; anything else is theirs to run.
deny_list_reason() {   # deny_list_reason SHOWN
  case "$1" in
    "Read("*|"Bash(security "*)
      printf '%s' "command-guard: the kit's deny list refuses this: $1. Do not try another way to read or change it; if the owner needs the value, they read it themselves." ;;
    *)
      printf '%s' "command-guard: the kit's deny list refuses this command: $1. Do not try another way to do it; if it is needed, ask the owner to run it in their own terminal." ;;
  esac
}

# ask_guard GUARD PAYLOAD: the reason GUARD refuses with, nothing when it lets the command through. Exit 1 when it broke off.
ask_guard() {
  local left answer
  left=$((GUARD_LIMIT - (SECONDS - GUARD_START) - INNER_MARGIN_S))
  [ "$left" -ge "$INNER_LEAST_S" ] || left="$INNER_LEAST_S"
  # MW_DRY_PASSES: an `auto-land --now` that only reads passes without the owner's word.
  answer="$(AGENT_KIT_GUARD_DEADLINE="$left" MW_DRY_PASSES=1 bash "$HERE/../$1/run.sh" <<<"$2")" || return 1
  [ -n "$answer" ] || return 0
  jq -r '.hookSpecificOutput | select(.permissionDecision == "deny") | .permissionDecisionReason' <<<"$answer"
}

# temp_rm_reason COMMAND FOLDER: what temp-rm says about an rm; nothing when it says nothing. Exit 1 when it broke off.
temp_rm_reason() {
  local input answer
  input="$(jq -nc --arg c "$1" --arg d "$2" '{tool_name: "Bash", tool_input: {command: $c}, cwd: $d}')" || return 1
  answer="$(ask_guard "$TEMP_RM" "$input")" || return 1
  printf '%s' "${answer#"$TEMP_RM: "}"
}

# The whole check: prints the deny, or nothing. It ends with status 0 only with a verdict (guard.sh): a program that cannot
# run or fails ends it with another one.
check() {
  local tool="$TOOL" info fields
  guard_rest || exit 1
  info="$(jq -ces --arg t "$tool" 'select(length == 1) | .[0][$t]' "$HERE/$TOOLS_FILE")" || exit 1
  local label shape background home_dir env_name keys settings home
  fields="$(jq -r '[.label, .denial, .background, .home_dir, .home_env, (.path_keys // {} | tojson), (.settings // [] | tojson)] | join("\u001f")' <<<"$info")" || exit 1
  IFS="$UNIT_SEP" read -r label shape background home_dir env_name keys settings <<<"$fields"
  home="$HOME/$home_dir"
  [ -z "$env_name" ] || home="${!env_name:-$home}"
  home="${home%/}"

  local request
  # A payload the map cannot read is no call to refuse; a jq that does not work is.
  if ! request="$(jq -c --argjson keys "$keys" -L "$HERE/$MAPS_DIR" -f "$HERE/$MAPS_DIR/$tool.jq" <<<"$GUARD_PAYLOAD")"; then
    jq -n empty || exit 1
    return 0
  fi
  [ -n "$request" ] || return 0
  local cmd cwd session_cwd session transcript subagent edit truncated bytes
  local nul
  # A command over the limit is not handed on: bash 3.2 alone can need the whole deadline to read a megabyte, and the
  # answer would say "too slow" where it means "too long".
  fields="$(jq -r --argjson max "$MAX_COMMAND_BYTES" '(.command | utf8bytelength) as $bytes | (if $bytes > $max then "" else .command end) as $command
    | [.session_id, .transcript, .subagent, .edit, .truncated, $bytes, ($command | explode | index(0) != null), .session_cwd, .cwd, $command] | map(tostring) | join("\u001f")' <<<"$request")" || exit 1
  IFS="$UNIT_SEP" read -r -d '' session transcript subagent edit truncated bytes nul session_cwd cwd cmd <<<"$fields"
  cmd="${cmd%$'\n'}"
  if [ "$truncated" = true ] || [ "$bytes" -gt "$MAX_COMMAND_BYTES" ]; then
    deny "$shape" "command-guard: this call is too long for the kit to check, so it is refused. Split the command into smaller ones, or write the content in smaller parts."
  fi
  # From here cmd is Bash; shown stays what the tool sent, for the owner.
  local sent="$cmd" writes=""
  if [ -n "$cmd" ] && reads_powershell; then
    [ "$nul" != true ] || ps_refusal "$shape" "it holds a NUL character"
    local read_out verdict
    read_out="$(printf '%s' "$cmd" | AG_CWD="$cwd" AG_PS_WRITES=1 perl "$HERE/$PS_READER")" || ps_refusal "$shape" "the reader failed"
    verdict="${read_out%%"$NEWLINE"*}"
    cmd="${read_out#"$verdict"}"; cmd="${cmd#"$NEWLINE"}"
    [ "$verdict" != "$PS_REFUSE" ] || ps_refusal "$shape" "$cmd"
    [ "$verdict" = "$PS_OK" ] || ps_refusal "$shape" "the reader failed"
    case "$cmd" in *"$WRITES_MARK"*) writes="${cmd#*"$WRITES_MARK"}"; cmd="${cmd%%"$WRITES_MARK"*}" ;; esac
  fi
  # Each path as given, trimmed, expanded and resolved.
  local paths
  paths="$(jq -r -L "$HERE/$MAPS_DIR" --arg d "$cwd" --arg h "$HOME" 'include "common"; .paths[] | path_forms($d; $h)[]' <<<"$request")" || exit 1

  # Before the deny list, which refuses the common spellings with no other way.
  local rm_unchecked=""
  if [[ "$cmd" =~ $TEMP_RM_WORD ]] && ! reads_powershell; then
    local instead
    instead="$(temp_rm_reason "$cmd" "$cwd")" || rm_unchecked=1
    [ -z "$instead" ] || deny "$shape" "command-guard ($TEMP_RM): $instead"
  fi

  local deny_file="$HERE/$DENY_REL" table rules rule shown deny_json="{}"
  if [ -f "$deny_file" ]; then deny_json="$(cat "$deny_file")" || exit 1; fi
  # One pass over the call; a second, as a write, over what PowerShell text writes.
  local pass pass_edit pass_cmd pass_paths
  for pass in call writes; do
    pass_edit="$edit" pass_cmd="$cmd" pass_paths="$paths"
    if [ "$pass" = writes ]; then
      [ -n "$writes" ] || break
      pass_edit=true pass_cmd="" pass_paths="$writes"
    fi
    table="$(jq -r -L "$HERE/$MAPS_DIR" --arg home "$home" --arg tool_label "$label" --argjson edit "$pass_edit" --argjson settings "$settings" "$RULES_JQ" <<<"$deny_json")" || exit 1
    rules="$(cut -f1 <<<"$table")" || exit 1
    rule="$(AG_CMD="$pass_cmd" AG_PATHS="$pass_paths" AG_CWD="$cwd" AG_RULES="$rules" perl "$HERE/$MATCHER_REL")" || exit 1
    if [ -n "$rule" ]; then
      shown="$(HIT="$rule" awk -F'\t' '$1 == ENVIRON["HIT"] {print $2; exit}' <<<"$table")" || exit 1
      deny "$shape" "$(deny_list_reason "${shown:-$rule}")"
    fi
  done
  [ -z "$rm_unchecked" ] || exit 1

  [ -n "$cmd" ] || return 0
  # A folder that cannot be read is no reason to let a land or a push through: the guards run from NO_FOLDER.
  local run_in="$cwd" unreadable=""
  [ -d "$cwd" ] || { run_in="$NO_FOLDER"; unreadable=1; }
  local claude input guard answer owner_asked=""
  OWNER_FILE="" OWNER_WHY=""
  claude="$(jq -nc --arg c "$cmd" --arg d "$run_in" --arg s "$session" --arg w "$session_cwd" \
    '{tool_name: "Bash", tool_input: {command: $c}, cwd: $d, session_id: $s, transcript_path: "", session_cwd: $w}')" || exit 1
  # Claude Code's guards are told of a subagent by its id.
  [ "$TOOL" != "$CLAUDE_TOOL" ] || [ "$subagent" != true ] ||
    claude="$(jq -c --arg a "$CLAUDE_AGENT" '.agent_id = $a' <<<"$claude")" || exit 1
  for guard in $GUARDS; do
    input="$claude"; [ "$guard" = "$PUSH_GUARD" ] || input="$(jq -c 'del(.session_cwd)' <<<"$claude")" || exit 1
    if [[ "$OWNER_GUARDS" != *" $guard "* ]]; then
      answer="$(ask_guard "$guard" "$input")" || exit 1
    else
      # Asked without the owner's word first: most commands need none, and reading it takes time. Only the second answer is logged.
      answer="$(export AGENT_KIT_MERGE_WORD_LOG="$NO_LOG" AGENT_KIT_PUSH_GUARD_LOG="$NO_LOG"; ask_guard "$guard" "$input")" || exit 1
      [ -n "$answer" ] || continue
      [ -n "$owner_asked" ] || { owner_transcript "$session" "$transcript" "$subagent"; owner_asked=1; }
      input="$(jq -c --arg t "$OWNER_FILE" '.transcript_path = $t' <<<"$input")" || exit 1
      answer="$(ask_guard "$guard" "$input")" || { drop_owner_file; exit 1; }
    fi
    [ -n "$answer" ] || continue
    [ -z "$OWNER_FILE" ] || { drop_owner_file; OWNER_WHY=""; }
    deny "$shape" "$(guard_reason "$guard" "${answer#"$guard: "}" "$label" "$cwd" "$sent" "$background" "$OWNER_WHY")"
  done
  drop_owner_file
  if [ -n "$unreadable" ] && [[ "$cmd" =~ $LAND_WORD ]]; then
    deny "$shape" "command-guard: this command names a land, and its folder (${cwd:-none given}) cannot be read, so the kit cannot tell which project it lands. $ASK_OWNER: ${sent:0:SHOWN_CHARS}"
  fi
  # Last, and its outcome changes nothing: a note that failed is no reason to refuse.
  [ "$subagent" = true ] || bash "$HERE/$RECORDER_REL" "$TOOL" "$session" "$cwd" <<<"$cmd" >/dev/null 2>&1 || true
}

main() {
  TOOL="${1:-}"
  export PATH="$PATH:$EXTRA_PATH"
  tool_shape || return 0
  guard_read
  [ -n "$GUARD_PAYLOAD" ] || return 0
  if ! command -v jq >/dev/null 2>&1 || ! command -v perl >/dev/null 2>&1; then
    # Nothing can be checked. What names a landing or a push, or is too long to look at, waits; the rest goes on.
    # PowerShell text cannot be read at all without them.
    ! reads_powershell && [ -z "$GUARD_LONG" ] && ! [[ "$GUARD_PAYLOAD" =~ $LANDING_TEXT ]] || deny_unchecked "$NO_PROGRAM"
    return 0
  fi
  guard_deadline "$DEADLINE_S"
  # The name of the file is chosen here, because the deadline kills the check with no chance to clean up.
  OWNER_PATH="${TMPDIR:-/tmp}/command-guard.$$.$RANDOM$RANDOM"
  trap '[ ! -e "$OWNER_PATH" ] || rm -f "$OWNER_PATH"' EXIT
  guard_run check || deny_unchecked "command-guard: $GUARD_FAILED"
}

main "$@" 2>/dev/null
exit 0
