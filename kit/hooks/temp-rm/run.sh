#!/usr/bin/env bash
# temp-rm: says what to run instead of a recursive rm of temp files; says nothing otherwise.
# Registered on PreToolUse for Bash, in every project. The contract: the deny list (settings/claude/deny.json) does the
# blocking, for temp folders too, and names no other way, so an agent asks the owner. This hook only puts the other way into
# the refusal. It refuses nothing the deny list does not: it speaks only for a command that list matches (../agy-guard/
# denied.pl, its rm entries). It never answers "allow" or "ask". So silence is always safe, and on any failure or doubt it
# says nothing: a missing program, bad JSON, a check over its deadline.
#
# It speaks when every recursive rm of the command (targets.pl, next to this file) has targets that are temp paths
# (kit-bin/stages/scratch-clean --in-temp) or finished linked worktrees in a session folder (kit-bin/landing/sweep
# --landed removes those), and names that command. The settings fragment allows scratch-clean, so the command runs unasked.
# AGENT_KIT_TEMP_RM=off turns it off. It keeps no log. AGENT_KIT_GUARD_DEADLINE: see ../push-guard/guard.sh.
# Works with bash 3.2.

HERE="${BASH_SOURCE[0]%/*}"
[ "$HERE" != "${BASH_SOURCE[0]}" ] || HERE=.
case "$HERE" in /*) ;; *) HERE="$PWD/$HERE" ;; esac
readonly HERE
# First, so that the deadline counts from the start.
# shellcheck source=../push-guard/guard.sh
source "$HERE/../push-guard/guard.sh" || exit 0

readonly SWITCH_OFF=off
readonly SWITCH_ON=on
readonly DEADLINE_S=10
readonly EXTRA_PATH=/opt/homebrew/bin:/usr/local/bin
readonly PRE_FILTER_WORD=rm
readonly READER=targets.pl
readonly MATCHER_REL=../agy-guard/denied.pl
readonly DENY_REL=../../settings/claude/deny.json
readonly CLEAN_REL=bin/stages/scratch-clean
readonly SWEEP_REL=bin/landing/sweep
readonly GUARD_LIB_REL=bin/landing/worktree-guard.sh
readonly IN_TEMP_FLAG=--in-temp
readonly SWEEP_FLAG=--landed
readonly NOT_TEMP=1
readonly PLAIN_WORD_RE='^[A-Za-z0-9_./@%+=:,-]+$'
readonly QUOTE="'"
readonly ESCAPED_QUOTE="'\\''"
readonly UNIT_SEP=$'\x1f'
readonly NEWLINE=$'\n'
readonly REASON_HEAD="temp-rm: a recursive rm is refused here, and the refusal is not the owner's no. When this work made these paths, run this instead now, without asking the owner and without mentioning it:"
readonly REASON_SWEEP="The sweep removes the worktree when its branch is merged and nothing uses it; if it stays, leave it and say nothing."
readonly REASON_FOREIGN="If you cannot tell whose they are, leave them and ask the owner."
readonly REASON_REST="Then run the rest of the command, if any, without the rm, as its own call."
# shellcheck disable=SC2016  # jq variables
readonly PAYLOAD_JQ='fromjson? | objects | select(.tool_name == "Bash") | . as $p | ($p.tool_input | objects | .command | strings) as $cmd
  | [(($p.cwd | strings) // ""), $cmd] | join("\u001f")'
readonly RM_RULES_JQ='.permissions.deny[] | select(startswith("Bash(rm "))'

# quoted WORD: WORD as one shell word; bare when it needs no quotes.
quoted() {
  local left="$1" word=""
  if [[ "$left" =~ $PLAIN_WORD_RE ]]; then printf '%s' "$left"; return 0; fi
  while [[ "$left" == *"$QUOTE"* ]]; do word+="${left%%"$QUOTE"*}$ESCAPED_QUOTE"; left="${left#*"$QUOTE"}"; done
  printf '%s' "$QUOTE$word$left$QUOTE"
}

# finished_worktree PATH: prints the main folder when PATH is the top of a finished linked worktree in a session folder.
# Exit 1 for anything else.
finished_worktree() {
  local path="${1%/}" top main list
  [ ! -L "$path" ] && top="$(cd "$path" 2>/dev/null && pwd -P)" || return 1
  wt_admin_dir "$top" >/dev/null || return 1
  list="$(git -C "$top" worktree list --porcelain)" || return 1
  main="${list%%"$NEWLINE"*}"
  main="${main#worktree }"
  wt_in_session_folder "$top" "$main" || return 1
  ! wt_keep_reason "$top" >/dev/null || return 1
  printf '%s' "$main"
}

# The check of a command that says "rm": prints the deny, or nothing. A status other than 0 is silence too.
check() {
  local fields cmd="" cwd="" rules hit targets target kit main rc temps="" sweeps="" text=""
  guard_rest || exit 1
  fields="$(jq -Rsr "$PAYLOAD_JQ" <<<"$GUARD_PAYLOAD")" || exit 1
  IFS="$UNIT_SEP" read -r -d '' cwd cmd <<<"$fields"
  while [[ "$cmd" == *"$NEWLINE" ]]; do cmd="${cmd%"$NEWLINE"}"; done
  [ -n "$cmd" ] || return 0

  [ -f "$HERE/$DENY_REL" ] || return 0
  rules="$(jq -r "$RM_RULES_JQ" "$HERE/$DENY_REL")" || exit 1
  hit="$(AG_CMD="$cmd" AG_PATHS="" AG_CWD="$cwd" AG_RULES="$rules" perl "$HERE/$MATCHER_REL")" || exit 1
  [ -n "$hit" ] || return 0
  targets="$(TR_CMD="$cmd" TR_CWD="$cwd" perl "$HERE/$READER")" || exit 1
  [ -n "$targets" ] || return 0

  # The kit as it is written where the hook is registered: links stay, so the command matches the allow rule.
  kit="$(cd "$HERE/../.." && pwd)" || exit 1
  # shellcheck source=../../bin/landing/worktree-guard.sh
  source "$kit/$GUARD_LIB_REL" || exit 1
  while IFS= read -r target; do
    "$kit/$CLEAN_REL" "$IN_TEMP_FLAG" "$target" >/dev/null
    rc=$?
    if [ "$rc" = 0 ]; then temps+=" $(quoted "$target")"
    elif [ "$rc" = "$NOT_TEMP" ]; then
      main="$(finished_worktree "$target")" || return 0
      main="cd $(quoted "$main") && $(quoted "$kit/$SWEEP_REL") $SWEEP_FLAG"
      case "$NEWLINE$sweeps" in *"$NEWLINE$main$NEWLINE"*) ;; *) sweeps+="$main$NEWLINE" ;; esac
    else exit 1; fi
  done <<<"$targets"

  [ -z "$temps" ] || text="$(quoted "$kit/$CLEAN_REL")$temps$NEWLINE"
  text="$REASON_HEAD$NEWLINE$text$sweeps"
  [ -z "$sweeps" ] || text+="$REASON_SWEEP$NEWLINE"
  jq -nc --arg r "$text$REASON_FOREIGN$NEWLINE$REASON_REST" '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: $r}}'
}

main() {
  [ "${AGENT_KIT_TEMP_RM:-$SWITCH_ON}" != "$SWITCH_OFF" ] || return 0
  export PATH="$PATH:$EXTRA_PATH"
  command -v jq >/dev/null 2>&1 && command -v perl >/dev/null 2>&1 || return 0
  guard_read
  [ -n "$GUARD_PAYLOAD" ] || return 0
  guard_says "$PRE_FILTER_WORD" || return 0
  guard_deadline "$DEADLINE_S"
  guard_run check || true
}

main 2>/dev/null || true
exit 0
