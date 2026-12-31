#!/usr/bin/env bash
# temp-rm: refuses a recursive rm, however its options are written, and says what to do instead; says nothing otherwise.
# Registered on PreToolUse for Bash, in every project. The deny list (settings/claude/deny.json) refuses the common spellings
# by pattern and holds also when this hook cannot run; a pattern that caught the rest (`rm x -rf`) would refuse
# `rm x && ls -r` too. This hook reads the command as bash does (targets.pl, next to this file). It never answers "allow" or
# "ask".
#
# Every target a temp path (kit-bin/stages/scratch-clean --in-temp) or a finished linked worktree in a session folder
# (kit-bin/landing/sweep --landed removes those): the refusal names that command, and the settings fragment allows
# scratch-clean, so it runs unasked. A real path, a mix, or a target that is not certain: list the paths and ask the owner.
# Silent: an rm that is not recursive or whose options cannot be told, and text that only mentions an rm.
# AGENT_KIT_TEMP_RM=off turns it off. It keeps no log. No jq or perl installed, or bad JSON, means no output and exit 0.
# A command without the word rm ends in bash builtins. Else the check has a deadline: when it does not finish, or a program
# in it fails, the answer is a deny that says to run the command again by itself, because the deny list does not know every
# spelling. AGENT_KIT_GUARD_DEADLINE: see ../push-guard/guard.sh. Works with bash 3.2.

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
readonly RM_WORD_RE='(^|[^[:alnum:]_])[gG]?[rR][mM]([^[:alnum:]_]|$)'
readonly READER=targets.pl
readonly SURE=sure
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
readonly ESCAPED_NEWLINE='\n'   # printf 'cd x\nrm -r y' | sh
readonly REASON_HEAD="temp-rm: a recursive rm is refused here, and the refusal is not the owner's no. When this work made these paths, run this instead now, without asking the owner and without mentioning it:"
readonly REASON_SWEEP="The sweep removes the worktree when its branch is merged and nothing uses it; if it stays, leave it and say nothing."
readonly REASON_FOREIGN="If you cannot tell whose they are, leave them and ask the owner."
readonly PLAIN_HEAD="temp-rm: a recursive rm is refused here, however it is written. Do not try another spelling or program for it. For anything that is not a temp path of this work, list the exact paths and ask the owner to run it in their own terminal."
readonly PLAIN_REAL="Not temporary:"
readonly PLAIN_TEMP="For temp paths this work made, run this instead, with each path written out, without asking the owner:"
readonly PLAIN_PATHS="PATH..."
readonly REASON_REST="Then run the rest of the command, if any, without the rm, as its own call."
# shellcheck disable=SC2016  # jq variables
readonly PAYLOAD_JQ='fromjson? | objects | select(.tool_name == "Bash") | . as $p | ($p.tool_input | objects | .command | strings) as $cmd
  | [(($p.cwd | strings) // ""), $cmd] | join("\u001f")'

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

deny() {
  jq -nc --arg r "$1" '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: $r}}'
}

# refuse_plain KIT REAL: the refusal without an exact command; REAL holds the targets known not to be temporary.
refuse_plain() {
  local text="$PLAIN_HEAD$NEWLINE"
  [ -z "$2" ] || text+="$PLAIN_REAL$2$NEWLINE"
  deny "$text$PLAIN_TEMP$NEWLINE$(quoted "$1/$CLEAN_REL") $PLAIN_PATHS$NEWLINE$REASON_REST"
}

# The check of a command that says "rm": prints the deny, or nothing. It ends with status 0 only with a verdict (guard.sh).
# Once the reader has seen a recursive rm, whatever fails after it only costs the exact command.
check() {
  local fields cmd="" cwd="" found target kit main rc temps="" sweeps="" real="" text=""
  guard_rest || exit 1
  fields="$(jq -Rsr "$PAYLOAD_JQ" <<<"$GUARD_PAYLOAD")" || exit 1
  IFS="$UNIT_SEP" read -r -d '' cwd cmd <<<"$fields"
  while [[ "$cmd" == *"$NEWLINE" ]]; do cmd="${cmd%"$NEWLINE"}"; done
  [ -n "$cmd" ] || return 0

  found="$(TR_CMD="$cmd" TR_CWD="$cwd" perl "$HERE/$READER")" || exit 1
  [ -n "$found" ] || return 0
  # The kit as it is written where the hook is registered: links stay, so the command matches the allow rule.
  kit="$(cd "$HERE/../.." && pwd)" || exit 1
  # shellcheck source=../../bin/landing/worktree-guard.sh
  if [ "${found%%"$NEWLINE"*}" != "$SURE" ] || ! source "$kit/$GUARD_LIB_REL"; then refuse_plain "$kit" ""; return; fi
  while IFS= read -r target; do
    "$kit/$CLEAN_REL" "$IN_TEMP_FLAG" "$target" >/dev/null
    rc=$?
    if [ "$rc" = 0 ]; then temps+=" $(quoted "$target")"
    elif [ "$rc" = "$NOT_TEMP" ] && main="$(finished_worktree "$target")"; then
      main="cd $(quoted "$main") && $(quoted "$kit/$SWEEP_REL") $SWEEP_FLAG"
      case "$NEWLINE$sweeps" in *"$NEWLINE$main$NEWLINE"*) ;; *) sweeps+="$main$NEWLINE" ;; esac
    else real+=" $(quoted "$target")"; fi
  done <<<"${found#*"$NEWLINE"}"
  if [ -n "$real" ]; then refuse_plain "$kit" "$real"; return; fi

  [ -z "$temps" ] || text="$(quoted "$kit/$CLEAN_REL")$temps$NEWLINE"
  text="$REASON_HEAD$NEWLINE$text$sweeps"
  [ -z "$sweeps" ] || text+="$REASON_SWEEP$NEWLINE"
  deny "$text$REASON_FOREIGN$NEWLINE$REASON_REST"
}

# Exit 1 only when the command cannot run an rm, told with builtins.
says_rm() {
  guard_command
  case $? in "$GUARD_RC_NONE") return 1 ;; "$GUARD_RC_UNSURE") return 0 ;; esac
  ! guard_dollar_quoted || return 0
  [[ "$GUARD_PLAIN" =~ $RM_WORD_RE || "$GUARD_CMD" == *"$ESCAPED_NEWLINE"[rR][mM]* ]]
}

main() {
  [ "${AGENT_KIT_TEMP_RM:-$SWITCH_ON}" != "$SWITCH_OFF" ] || return 0
  export PATH="$PATH:$EXTRA_PATH"
  command -v jq >/dev/null 2>&1 && command -v perl >/dev/null 2>&1 || return 0
  guard_read
  [ -n "$GUARD_PAYLOAD" ] || return 0
  says_rm || return 0
  guard_deadline "$DEADLINE_S"
  guard_run check || guard_deny "temp-rm: $GUARD_FAILED"
}

main 2>/dev/null || true
exit 0
