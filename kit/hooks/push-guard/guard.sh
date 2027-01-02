# shellcheck shell=bash
# Shared by the guard hooks: merge-word, push-guard, kill-guard, check-guard and command-guard. Source it when the hook starts, before
# anything else runs: the deadline counts from here. Sourcing it runs and starts nothing.
#   - guard_read, guard_command, guard_says: the payload and its command, read with bash builtins only, for the cheap test
#     a hook starts with. A command that cannot concern the hook ends there, with no program started.
#   - guard_deadline, guard_run: the full check, in its own process group and under a deadline. When it does not finish,
#     or ends with a status other than 0, guard_run fails and says why, and the hook answers with a deny.
#   - guard_deny: that deny in Claude Code's shape, made with builtins only.
# A check therefore ends with status 0 only when it reached a verdict: every program it cannot run or that fails must make
# it exit non-zero.
# Works with bash 3.2 and on Linux; no `timeout` program. In bash 3.2 a pattern substitution on a long text takes minutes,
# so text is split with IFS and joined again instead.
# AGENT_KIT_GUARD_DEADLINE=N is for tests: whole seconds, taken only when shorter than the hook's own deadline.

# The seconds the guard hooks give their check; settings/claude/ gives the hooks a longer limit. command-guard has its own.
readonly GUARD_DEADLINE_S=24
# How long the processes of a check get to end after TERM, before KILL.
readonly GUARD_GRACE_S=2
# A payload longer than this, in bytes, is not read here: the full check reads the rest of it and decides, under the
# deadline. The worst a cheap test meets (all backslashes, all quotes) costs bash 3.2 under half a second of processor time
# at this size (0.36 s at 8 KB, 0.8 s at 16 KB, 1.3 s at 24 KB on the Mac this was measured on).
readonly GUARD_TEXT_MAX=8000
readonly GUARD_DEADLINE_RE='^[1-9][0-9]{0,8}$'
readonly GUARD_RC_NONE=1
readonly GUARD_RC_UNSURE=2
readonly GUARD_FD=3
# Two backslashes: an even number of them never changes what the next character is.
readonly GUARD_PAIR='\\'
readonly GUARD_PID_MARK=$'\x01guard-pid '
readonly GUARD_DONE_MARK=$'\x01guard-done '
readonly GUARD_NEWLINE=$'\n'
readonly GUARD_SLOW="the machine was too slow to check this command, so it is refused unchecked. Run the command again by itself, as a separate call."
readonly GUARD_BROKE="the check broke off (a program it needs could not start, or failed), so this command is refused unchecked. Run the command again by itself, as a separate call. If it is refused the same way again, ask the owner."
GUARD_START=$SECONDS
GUARD_PAYLOAD=""
GUARD_LONG=""   # set when standard input holds more than GUARD_PAYLOAD does

# The hook's standard input into GUARD_PAYLOAD, up to the longest payload read here.
guard_read() {
  local LC_ALL=C
  GUARD_PAYLOAD="" GUARD_LONG=""
  IFS= read -r -d '' -n "$((GUARD_TEXT_MAX + 1))" GUARD_PAYLOAD || true
  [ "${#GUARD_PAYLOAD}" -le "$GUARD_TEXT_MAX" ] || GUARD_LONG=1
}

# The first thing a check does: the rest of a long payload, which guard_run leaves on the check's standard input.
guard_rest() {
  local rest
  [ -n "$GUARD_LONG" ] || return 0
  rest="$(cat)" || return 1
  GUARD_PAYLOAD+="$rest"
  GUARD_LONG=""
}

# Exit 0 when TEXT ends in an odd number of backslashes: the quote after it is escaped.
# It takes them off in runs that double and then halve: one at a time, a few thousand backslashes took seconds in bash 3.2.
guard_odd() {
  local text="$1" run="$GUARD_PAIR"
  while [ "${#run}" -le "${#text}" ] && [ "${text: -${#run}}" = "$run" ]; do text="${text:0:${#text}-${#run}}"; run+="$run"; done
  while [ "${#run}" -gt "${#GUARD_PAIR}" ]; do
    run="${run:0:${#run}/2}"
    if [ "${#run}" -le "${#text}" ] && [ "${text: -${#run}}" = "$run" ]; then text="${text:0:${#text}-${#run}}"; fi
  done
  [[ "$text" == *\\ ]]
}

# guard_strings JSON KEY: GUARD_VALUES becomes the string values of every KEY in JSON, still JSON-escaped.
guard_strings() {
  local LC_ALL=C key="$2" field value="" last="" inside="" wanted=""
  local -a fields
  local IFS='"'
  set -f
  # shellcheck disable=SC2206  # split at the quotes
  fields=($1.)
  set +f
  GUARD_VALUES=()
  for field in "${fields[@]}"; do
    if [ -n "$inside" ]; then
      if [[ "$field" == *\\ ]] && guard_odd "$field"; then value+="$field\""; continue; fi
      value+="$field"; inside=""
      if [ -n "$wanted" ]; then GUARD_VALUES+=("$value"); last=""; else last="$value"; fi
    else
      wanted=""
      if [ "$last" = "$key" ] && [[ "$field" =~ ^[[:space:]]*:[[:space:]]*$ ]]; then wanted=1; fi
      inside=1; value=""
    fi
  done
}

# guard_decode STRING: GUARD_TEXT becomes the JSON string STRING decoded. Exit 1 on a \u escape, which is not decoded here.
guard_decode() {
  local LC_ALL=C field literal=1
  local -a fields out
  # shellcheck disable=SC2141  # the backslash is the separator
  local IFS=$'\\'
  set -f
  # shellcheck disable=SC2206  # split at the backslashes
  fields=($1.)
  set +f
  out=()
  for field in "${fields[@]}"; do
    if [ -n "$literal" ]; then out+=("$field"); literal=""; continue; fi
    case "$field" in
      '') out+=('\'); literal=1 ;;
      n*) out+=("$GUARD_NEWLINE${field#n}") ;;
      t*) out+=($'\t'"${field#t}") ;;
      r*) out+=($'\r'"${field#r}") ;;
      b*|f*) out+=(" ${field#?}") ;;
      u*) return 1 ;;
      *) out+=("$field") ;;
    esac
  done
  IFS=
  GUARD_TEXT="${out[*]}"
  GUARD_TEXT="${GUARD_TEXT%.}"
}

# guard_plain TEXT: GUARD_PLAIN becomes TEXT without continued lines, backslashes and quotes, so a word written as
# mer''ge or m\erge reads as the shell runs it. It drops more than a shell does, which only makes a word easier to find.
guard_plain() {
  local LC_ALL=C field joined first=1
  local -a fields out
  # shellcheck disable=SC2141  # the backslash is the separator
  local IFS=$'\\'
  set -f
  # shellcheck disable=SC2206
  fields=($1.)
  set +f
  out=()
  for field in "${fields[@]}"; do
    [ -n "$first" ] || field="${field#"$GUARD_NEWLINE"}"
    first=""
    out+=("$field")
  done
  IFS=
  joined="${out[*]}"
  joined="${joined%.}"
  IFS=$'\'"'
  set -f
  # shellcheck disable=SC2206
  fields=($joined.)
  set +f
  IFS=
  GUARD_PLAIN="${fields[*]}"
  GUARD_PLAIN="${GUARD_PLAIN%.}"
}

# The command of the payload. Exit 0: GUARD_CMD holds it decoded and GUARD_PLAIN as guard_plain reads it. Exit
# GUARD_RC_NONE: the payload holds no command. Exit GUARD_RC_UNSURE: it cannot be told here, so the full check decides.
guard_command() {
  local LC_ALL=C raw
  [ -z "$GUARD_LONG" ] && [ "${#GUARD_PAYLOAD}" -le "$GUARD_TEXT_MAX" ] || return "$GUARD_RC_UNSURE"
  guard_strings "$GUARD_PAYLOAD" command
  if [ "${#GUARD_VALUES[@]}" -eq 0 ]; then
    [[ "$GUARD_PAYLOAD" != *'\u'* ]] || return "$GUARD_RC_UNSURE"
    return "$GUARD_RC_NONE"
  fi
  local IFS="$GUARD_NEWLINE"
  raw="${GUARD_VALUES[*]}"
  guard_decode "$raw" || return "$GUARD_RC_UNSURE"
  GUARD_CMD="$GUARD_TEXT"
  guard_plain "$GUARD_CMD"
}

# Exit 0 when the command of guard_command holds $'...' or $"...": bash makes another text of it (`$'m\x65rge'` is merge),
# which only the full check reads. A line continued right after a `$` counts too.
guard_dollar_quoted() {
  local LC_ALL=C
  case "$GUARD_CMD" in *"\$'"*|*'$"'*|*"\$\\$GUARD_NEWLINE"*) return 0 ;; *) return 1 ;; esac
}

# guard_says WORD: the cheap test of a hook that needs one word in the command. Exit 1 only when it cannot be there.
guard_says() {
  guard_command
  case $? in "$GUARD_RC_NONE") return 1 ;; "$GUARD_RC_UNSURE") return 0 ;; esac
  ! guard_dollar_quoted || return 0
  local LC_ALL=C
  [[ "$GUARD_PLAIN" == *"$1"* ]]
}

# guard_deadline SECONDS: GUARD_LIMIT becomes the seconds the check may take, counted from the hook's start.
guard_deadline() {
  local asked="${AGENT_KIT_GUARD_DEADLINE:-}"
  GUARD_LIMIT="$1"
  if [[ "$asked" =~ $GUARD_DEADLINE_RE ]] && [ "$asked" -lt "$1" ]; then GUARD_LIMIT="$asked"; fi
}

# Ends the processes of the check's group PGID: TERM first, so that a hook the check runs can end its own, then KILL.
guard_kill() {
  local line
  kill -TERM -- "-$1" 2>/dev/null
  while IFS= read -r -t "$GUARD_GRACE_S" -u "$GUARD_FD" line; do :; done
  kill -KILL -- "-$1" 2>/dev/null
}

# guard_run CHECK: runs function CHECK, which reads GUARD_PAYLOAD (guard_rest first), in its own process group and within GUARD_LIMIT seconds
# (guard_deadline; GUARD_DEADLINE_S when not set). When CHECK ends with status 0, prints what it printed and exits 0. Else
# prints nothing, ends its processes, sets GUARD_FAILED to the reason (GUARD_SLOW or GUARD_BROKE) and exits 1.
# shellcheck disable=SC2034  # GUARD_FAILED is what the hook that sources this reads
guard_run() {
  local check="$1" line pid="" answer="" status="" left
  [ -n "${GUARD_LIMIT:-}" ] || guard_deadline "$GUARD_DEADLINE_S"
  GUARD_FAILED=""
  # The check reads nothing from the hook's input, but for the rest of a long payload.
  if [ -n "$GUARD_LONG" ]; then exec 4<&0; else exec 4</dev/null; fi
  # set -m gives the check a process group of its own; inside the check it is off again, so its children stay in that group.
  exec 3< <(set -m; { set +m; "$check"; } <&4 & set +m; printf '\n%s%s\n' "$GUARD_PID_MARK" "$!"; wait "$!"; printf '\n%s%s\n' "$GUARD_DONE_MARK" "$?")
  trap '[ -z "$pid" ] || guard_kill "$pid"; exit 0' TERM INT HUP
  while :; do
    left=$((GUARD_LIMIT - (SECONDS - GUARD_START)))
    [ "$left" -gt 0 ] || break
    IFS= read -r -t "$left" -u "$GUARD_FD" line || break
    case "$line" in
      "$GUARD_PID_MARK"*) pid="${line#"$GUARD_PID_MARK"}" ;;
      "$GUARD_DONE_MARK"*) status="${line#"$GUARD_DONE_MARK"}"; break ;;
      ?*) answer+="$line$GUARD_NEWLINE" ;;
    esac
  done
  if [ "$status" = 0 ]; then
    trap - TERM INT HUP
    exec 3<&- 4<&-
    printf '%s' "$answer"
    return 0
  fi
  if [ -z "$status" ]; then
    if [ $((SECONDS - GUARD_START)) -ge "$GUARD_LIMIT" ]; then GUARD_FAILED="$GUARD_SLOW"; else GUARD_FAILED="$GUARD_BROKE"; fi
    # The deadline can pass before the line with the group arrives: wait for it, or the check would outlive the hook.
    while [ -z "$pid" ] && IFS= read -r -t "$GUARD_GRACE_S" -u "$GUARD_FD" line; do
      case "$line" in "$GUARD_PID_MARK"*) pid="${line#"$GUARD_PID_MARK"}" ;; esac
    done
    [ -z "$pid" ] || guard_kill "$pid"
  else
    GUARD_FAILED="$GUARD_BROKE"
  fi
  trap - TERM INT HUP
  exec 3<&- 4<&-
  return 1
}

# guard_deny REASON: the PreToolUse deny of Claude Code. REASON is the kit's own text, with no quote and no backslash.
guard_deny() {
  printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"%s"}}\n' "$1"
}
