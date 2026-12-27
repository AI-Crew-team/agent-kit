#!/usr/bin/env bash
# watch: a log-only hook. Registered on PreToolUse, PostToolUse and PostToolUseFailure.
# Reads the hook JSON on stdin; when a tool call matches a rule below, appends one JSON line to
# $AGENT_KIT_WATCH_LOG (default ~/.local/state/agent-kit/watch.jsonl, mode 600). Never blocks,
# never prints, always exits 0: it measures what a block would hit before anything is blocked.
#
# A PreToolUse line means "attempted": deny rules are checked after it. PostToolUse means it ran,
# PostToolUseFailure that it ran and failed; a denied call has neither. Join on tool_use_id.
#
# Owner paths (one glob per line, ~ allowed, ! excludes, # comments) come from
# $AGENT_KIT_WATCH_PATHS, else $BRAIN_DIR/hooks/watch-paths.txt (it may be missing). The kit itself names no paths.
# A pattern check, not a wall: a command built in a variable gets past it.
# Works with macOS's bash 3.2.

readonly EXTRA_PATH=/opt/homebrew/bin:/usr/local/bin
readonly LOG_DEFAULT_REL=.local/state/agent-kit/watch.jsonl
readonly WATCH_PATHS_REL=hooks/watch-paths.txt
readonly TOOL_BASH=Bash
readonly LOG_UMASK=077
readonly LOG_MODE=600
readonly LOG_INPUT_CHARS=300
readonly FIELD_SEP=$'\x1f'
readonly RM_ARGS_GROUP=2
readonly RM_REST_GROUP=3
readonly RESTORE_ARGS_GROUP=3
readonly RULE_KILL_PATTERN=kill-pattern
readonly RULE_RM_RF=rm-rf
readonly RULE_WORKTREE_LOSS=worktree-loss
readonly RULE_PIPE_TO_SHELL=pipe-to-shell
readonly RULE_DB_DROP=db-drop
readonly RULE_SECRET_PATH=secret-path

main() {
  export PATH="$PATH:$EXTRA_PATH"
  command -v jq >/dev/null 2>&1 || return 0
  local input; input="$(cat)"
  [ -n "$input" ] || return 0
  local fields
  fields="$(jq -r '[.tool_name // "", .hook_event_name // "", .session_id // "", .cwd // "",
      .tool_use_id // "", .agent_type // "",
      (.tool_input.command // .tool_input.file_path // .tool_input.notebook_path // .tool_input.path // "")]
      | map(gsub("[\u001f\n]"; " ")) | join("\u001f")' <<<"$input" 2>/dev/null)" || return 0
  local tool event session cwd tuid agent subject
  # A non-whitespace separator: with a tab, read would merge empty fields and shift the rest.
  IFS="$FIELD_SEP" read -r tool event session cwd tuid agent subject <<<"$fields"
  [ -n "$tool" ] && [ -n "$subject" ] || return 0

  rules=()
  if [ "$tool" = "$TOOL_BASH" ]; then bash_rules "$subject"; fi
  path_rules "$tool" "$subject"
  [ "${#rules[@]}" -gt 0 ] || return 0

  local log="${AGENT_KIT_WATCH_LOG:-$HOME/$LOG_DEFAULT_REL}"
  mkdir -p "$(dirname "$log")" 2>/dev/null || return 0
  (umask "$LOG_UMASK"; jq -nc --arg ts "$(date -u +%Y-%m-%dT%H:%M:%SZ)" --arg event "$event" --arg session "$session" \
    --arg cwd "$cwd" --arg tuid "$tuid" --arg agent "$agent" --arg tool "$tool" --arg input "${subject:0:LOG_INPUT_CHARS}" \
    --arg rules "${rules[*]}" \
    '{ts: $ts, event: $event, session: $session, cwd: $cwd, tool_use_id: $tuid, agent_type: $agent,
      tool: $tool, rules: ($rules | split(" ")), input: $input}' >>"$log") 2>/dev/null
  chmod "$LOG_MODE" "$log" 2>/dev/null
  return 0
}

# Start of a command word: line start, a separator, a subshell, a quote, or a space.
B='(^|[;&|(`"'"'"'[:space:]])'
G='git([[:space:]]+-[Cc][[:space:]]+[^[:space:]]+)*[[:space:]]+'   # git with -C DIR options

bash_rules() {
  local c="$1" seg rest flags_r flags_f

  local kill_re="${B}(pkill[[:space:]]+(-[a-zA-Z0-9]+[[:space:]]+)*-[a-zA-Z]*f|killall([[:space:]]|$))"
  [[ $c =~ $kill_re ]] && rules+=("$RULE_KILL_PATTERN")

  # rm: each rm segment, up to the next separator, needs an r flag and an f flag.
  rest="$c"
  local rm_re="${B}rm([[:space:]][^;&|]*)(.*)"
  while [[ $rest =~ $rm_re ]]; do
    seg=" ${BASH_REMATCH[RM_ARGS_GROUP]} "; rest="${BASH_REMATCH[RM_REST_GROUP]}"
    flags_r=0 flags_f=0
    [[ $seg =~ [[:space:]](-[a-zA-Z]*[rR][a-zA-Z]*|--recursive)[[:space:]] ]] && flags_r=1
    [[ $seg =~ [[:space:]](-[a-zA-Z]*f[a-zA-Z]*|--force)[[:space:]] ]] && flags_f=1
    if [ "$flags_r" = 1 ] && [ "$flags_f" = 1 ]; then rules+=("$RULE_RM_RF"); break; fi
  done

  local stash_re="${B}${G}stash([[:space:]]|$)" stash_ok="${B}${G}stash[[:space:]]+(list|show)"
  local restore_re="${B}${G}restore[[:space:]]([^;&|]*)" checkout_re="${B}${G}checkout[[:space:]]+([^;&|]*[[:space:]])?(--|-f|--force)([[:space:]]|$)"
  local loss=0
  if [[ $c =~ $stash_re ]] && ! [[ $c =~ $stash_ok ]]; then loss=1; fi
  if [[ $c =~ $restore_re ]]; then
    seg="${BASH_REMATCH[RESTORE_ARGS_GROUP]}"
    if ! [[ $seg =~ (^|[[:space:]])(--staged|-S)([[:space:]]|$) ]] || [[ $seg =~ (^|[[:space:]])(--worktree|-W)([[:space:]]|$) ]]; then loss=1; fi
  fi
  [[ $c =~ $checkout_re ]] && loss=1
  [ "$loss" = 1 ] && rules+=("$RULE_WORKTREE_LOSS")

  local pipe_re='(curl|wget)[^|;&]*\|[[:space:]]*(sudo[[:space:]]+)?(ba|z|da)?sh([[:space:]]|$)'
  [[ $c =~ $pipe_re ]] && rules+=("$RULE_PIPE_TO_SHELL")

  local db_re="(drop[[:space:]]+(database|schema|table)|truncate[[:space:]]+table|${B}dropdb[[:space:]]|drizzle-kit[[:space:]]+drop)"
  shopt -s nocasematch; [[ $c =~ $db_re ]] && rules+=("$RULE_DB_DROP"); shopt -u nocasematch
  return 0
}

path_rules() {
  local tool="$1" s="$2" hit=0
  local kit_re='\.(pem|key|age)([^A-Za-z0-9_]|$)|(^|[/[:space:]"'"'"'])secrets/'
  [[ $s =~ $kit_re ]] && hit=1

  local lists="${AGENT_KIT_WATCH_PATHS:-}"
  if [ -z "$lists" ]; then
    [ -z "${BRAIN_DIR:-}" ] || lists="$BRAIN_DIR/$WATCH_PATHS_REL"
  fi
  if [ "$hit" = 0 ] && [ -n "$lists" ]; then
    local line pat neg incl=0 excl=0 forms f words=""
    if [ "$tool" = "$TOOL_BASH" ]; then forms=""; words="$(tr -s ' ;&|()"'"'"'<>=' '\n' <<<"$s")"; else forms="$s"; fi
    while IFS= read -r line || [ -n "$line" ]; do
      case "$line" in ''|'#'*) continue ;; esac
      neg=0; case "$line" in '!'*) neg=1; line="${line#!}" ;; esac
      for pat in "$line" "${line/#\~/$HOME}"; do
        if [ "$tool" = "$TOOL_BASH" ]; then
          # Every path-like word in the command, with ~ expanded both ways.
          for f in $words; do
            # shellcheck disable=SC2053  # $pat is a glob on purpose
            if [[ $f == $pat || ${f/#\~/$HOME} == $pat || $f/ == $pat || ${f/#\~/$HOME}/ == $pat ]]; then
              if [ "$neg" = 1 ]; then excl=1; else incl=1; fi
            fi
          done
        else
          # shellcheck disable=SC2053
          if [[ $forms == $pat || $forms/ == $pat ]]; then
            if [ "$neg" = 1 ]; then excl=1; else incl=1; fi
          fi
        fi
      done
    done < <(while IFS= read -r list; do if [ -f "$list" ]; then cat "$list"; echo; fi; done <<<"$lists")
    [ "$incl" = 1 ] && [ "$excl" = 0 ] && hit=1
  fi
  [ "$hit" = 1 ] && rules+=("$RULE_SECRET_PATH")
  return 0
}

set -f   # no filename globbing while splitting words
main 2>/dev/null
exit 0
