#!/usr/bin/env bash
# empty-search: when a Bash search comes back empty, say what it may have skipped.
# Registered on PostToolUse and PostToolUseFailure for Bash. An empty grep or rg exits 1, so it
# arrives as PostToolUseFailure with error "Exit code 1"; an empty find or a search piped into head
# arrives as PostToolUse with empty stdout.
#
# For each search in the command (grep, egrep, fgrep, rg, ag, fd, find, tree, ls -R) it checks the
# paths searched (or cwd) for the three silent causes of a false "not found":
#   - a symlinked start folder that /usr/bin/grep -r and find don't enter (no trailing slash)
#   - symlinks inside, which every tool skips without its follow flag
#   - gitignored files (plain grep, rg, fd, ag skip them) and hidden ones (rg, fd, ag, tree)
# When one applies, it prints one line of additionalContext with the fix and appends a line to
# $AGENT_KIT_EMPTY_SEARCH_LOG (default ~/.local/state/agent-kit/empty-search.jsonl).
# It never blocks and fails open: any error means no output, exit 0.
# Plain grep and find in Claude Code's Bash tool are its own ugrep and bfs; /usr/bin/grep,
# command grep, egrep and fgrep are BSD grep.
# Off: AGENT_KIT_EMPTY_SEARCH=off. Works with macOS's bash 3.2.

readonly SWITCH_OFF=off
readonly SWITCH_ON=on
readonly TOOL_BASH=Bash
readonly EVENT_POST=PostToolUse
readonly EVENT_POST_FAILURE=PostToolUseFailure
readonly LOG_DEFAULT_REL=.local/state/agent-kit/empty-search.jsonl
readonly EXTRA_PATH=/opt/homebrew/bin:/usr/local/bin
readonly MAX_PATHS=4
readonly LINK_SCAN_DEPTH=3
readonly LINK_SCAN_LIMIT=50
readonly HIDDEN_SCAN_DEPTH=2
readonly LOG_UMASK=077
readonly LOG_COMMAND_CHARS=300
readonly FIELD_SEP=$'\x1f'

causes=()
add_cause() {
  local c
  for c in ${causes[@]+"${causes[@]}"}; do [ "$c" = "$1" ] && return; done
  causes+=("$1")
}

# check_segment WORDS...: one simple command from the pipeline.
check_segment() {
  local words=("$@") i=0 first base kind="" via_command=0
  while [ "$i" -lt "${#words[@]}" ]; do
    case "${words[$i]}" in
      command) via_command=1; i=$((i + 1)) ;;
      *=*|nice|time|then|do|else|"!"|"{") i=$((i + 1)) ;;
      *) break ;;
    esac
  done
  [ "$i" -lt "${#words[@]}" ] || return 0
  first="${words[$i]}"; base="${first##*/}"
  case "$base" in
    grep) if [ "$first" = grep ] && [ "$via_command" = 0 ]; then kind=ugrep; else kind=bsdgrep; fi ;;
    egrep|fgrep) kind=bsdgrep ;;
    rg|ag|fd|find|tree) kind="$base" ;;
    ls) kind="ls" ;;
    *) return 0 ;;
  esac

  local shorts="" longs=" " w paths=() j
  for ((j = i + 1; j < ${#words[@]}; j++)); do
    w="${words[$j]}"
    case "$w" in
      --*) longs="$longs${w%%=*} " ;;
      -[A-Za-z]*) shorts="$shorts${w#-}"; longs="$longs$w " ;;
      *) paths+=("$w") ;;
    esac
  done
  has() { case "$shorts" in *["$1"]*) return 0 ;; esac; return 1; }
  long() { case "$longs" in *" $1 "*) return 0 ;; esac; return 1; }

  local recursive=1
  case "$kind" in
    ugrep|bsdgrep) has rR || long --recursive || long --dereference-recursive || recursive=0 ;;
    ls) has R || recursive=0 ;;
  esac
  [ "$recursive" = 1 ] || return 0

  local follow_all=0 follow_start=0 no_ignore=0 hidden=0
  case "$kind" in
    ugrep) { has R || long --dereference-recursive; } && follow_all=1 ;;
    bsdgrep) has S && follow_all=1; has O && follow_start=1 ;;
    rg) { has L || long --follow; } && follow_all=1
        case "$shorts" in *uu*) no_ignore=1; hidden=1 ;; *u*) no_ignore=1 ;; esac
        long --no-ignore && no_ignore=1; long --no-ignore-vcs && no_ignore=1; long --hidden && hidden=1 ;;
    fd) { has L || long --follow; } && follow_all=1
        has uI && no_ignore=1; long --no-ignore && no_ignore=1; long --no-ignore-vcs && no_ignore=1
        has uH && hidden=1; long --hidden && hidden=1; long --unrestricted && { no_ignore=1; hidden=1; } ;;
    ag) long --follow && follow_all=1; has f && follow_all=1
        has uU && no_ignore=1; long --skip-vcs-ignores && no_ignore=1; long --unrestricted && no_ignore=1
        long --hidden && hidden=1; has u && hidden=1 ;;
    find) long -L && follow_all=1; long -follow && follow_all=1; long -H && follow_start=1 ;;
    tree) has l && follow_all=1; has a && hidden=1 ;;
    ls) has L && follow_all=1; has aA && hidden=1 ;;
  esac
  [ "$follow_all" = 1 ] && follow_start=1

  # Paths: words that exist on disk, else cwd.
  local cand=() p
  for w in ${paths[@]+"${paths[@]}"}; do
    p="$w"
    # shellcheck disable=SC2088  # a literal ~ from the command text
    case "$p" in "~") p="$HOME" ;; "~/"*) p="$HOME/${p#\~/}" ;; esac
    case "$p" in /*) ;; *) p="$cwd/$p" ;; esac
    if [ -e "$p" ] || [ -L "$p" ]; then cand+=("$w$FIELD_SEP$p"); fi
    [ "${#cand[@]}" -lt "$MAX_PATHS" ] || break
  done
  [ "${#cand[@]}" -gt 0 ] || cand=(".$FIELD_SEP$cwd")

  local c shown full trimmed slash links n ex ign hid
  for c in "${cand[@]}"; do
    shown="${c%%"$FIELD_SEP"*}"; full="${c#*"$FIELD_SEP"}"
    trimmed="$full"; while [ "${#trimmed}" -gt 1 ] && [ "${trimmed%/}" != "$trimmed" ]; do trimmed="${trimmed%/}"; done
    slash=0; [ "$trimmed" != "$full" ] && slash=1
    [ -d "$trimmed" ] || continue

    if [ -L "$trimmed" ] && [ "$slash" = 0 ] && [ "$follow_start" = 0 ]; then
      case "$kind" in
        bsdgrep) add_cause "\`$shown\` is a symlink, and $first -r does not enter it: use \`$shown/\` or -S" ;;
        find) add_cause "\`$shown\` is a symlink, and find does not enter it: use \`$shown/\` or find -L" ;;
      esac
    fi

    if [ "$follow_all" = 0 ] && [ "$trimmed" != "$HOME" ] && [ "$trimmed" != / ]; then
      links="$(/usr/bin/find "$trimmed/" -maxdepth "$LINK_SCAN_DEPTH" \( -name node_modules -o -name .git \) -prune \
        -o -type l -print 2>/dev/null | head -n "$LINK_SCAN_LIMIT")"
      n=0; ex=""
      while IFS= read -r l; do
        [ -n "$l" ] && [ -e "$l" ] || continue
        n=$((n + 1)); [ -n "$ex" ] || ex="${l#"$trimmed"/}"
      done <<<"$links"
      if [ "$n" -gt 0 ]; then
        local flag
        case "$kind" in ugrep) flag=-R ;; bsdgrep) flag=-S ;; tree) flag=-l ;; *) flag=-L ;; esac
        [ "$n" -ge "$LINK_SCAN_LIMIT" ] && n="$LINK_SCAN_LIMIT+"
        add_cause "symlinks under \`$shown\` ($n, e.g. $ex) were skipped: add $flag"
      fi
    fi

    if [ "$no_ignore" = 0 ]; then
      case "$kind" in
        ugrep|rg|fd|ag)
          ign="$(cd "$trimmed" 2>/dev/null && env -u GIT_DIR -u GIT_WORK_TREE git ls-files --others --ignored \
            --exclude-standard --directory -- . 2>/dev/null | head -n 1)"
          if [ -n "$ign" ]; then
            local fix
            case "$kind" in ugrep) fix="use /usr/bin/grep -rS or rg -uuL" ;; rg) fix="add -uu" ;; fd) fix="add -u" ;; ag) fix="add -u" ;; esac
            add_cause "gitignored files under \`$shown\` (e.g. ${ign%/}) were skipped: $fix"
          fi ;;
      esac
    fi

    if [ "$hidden" = 0 ]; then
      case "$kind" in
        rg|fd|ag|tree|ls)
          hid="$(/usr/bin/find "$trimmed/" -mindepth 1 -maxdepth "$HIDDEN_SCAN_DEPTH" -name '.*' ! -name .git ! -name .DS_Store \
            -print 2>/dev/null | head -n 1)"
          if [ -n "$hid" ]; then
            local hfix
            case "$kind" in rg) hfix="add --hidden or -uu" ;; fd) hfix="add -H" ;; ag) hfix="add --hidden" ;; *) hfix="add -a" ;; esac
            add_cause "hidden files under \`$shown\` (e.g. ${hid#"$trimmed"/}) were skipped: $hfix"
          fi ;;
      esac
    fi
  done
}

main() {
  [ "${AGENT_KIT_EMPTY_SEARCH:-$SWITCH_ON}" = "$SWITCH_OFF" ] && return 0
  export PATH="$PATH:$EXTRA_PATH"
  command -v jq >/dev/null 2>&1 || return 0
  local input; input="$(cat)"
  [ -n "$input" ] || return 0
  local fields tool event empty command
  fields="$(jq -r '[.tool_name // "", .hook_event_name // "", .cwd // "",
      (if .hook_event_name == "PostToolUseFailure" then ((.error // "") | test("^\\s*Exit code 1\\s*$"))
       else (((.tool_response.stdout? // .tool_response // "") | tostring | test("^\\s*$"))) end | tostring),
      (.tool_input.command // "")]
      | map(gsub("[\u001f]"; " ")) | join("\u001f")' <<<"$input" 2>/dev/null)" || return 0
  IFS="$FIELD_SEP" read -r -d '' tool event cwd empty command <<<"$fields"
  command="${command%$'\n'}"
  [ "$tool" = "$TOOL_BASH" ] && [ "$empty" = true ] || return 0
  case "$event" in "$EVENT_POST"|"$EVENT_POST_FAILURE") ;; *) return 0 ;; esac
  [ -d "$cwd" ] || cwd="$PWD"

  # Split into simple commands, then words. Quotes are dropped, so a quoted path with spaces is
  # missed: the hook stays silent then, which is the safe side.
  local seg words
  while IFS= read -r seg || [ -n "$seg" ]; do
    seg="${seg//\"/}"; seg="${seg//\'/}"
    read -r -a words <<<"$seg" || true
    [ "${#words[@]}" -gt 0 ] && check_segment "${words[@]}"
  done < <(printf '%s' "$command" | perl -pe 's/&&|\|\||[;|()`\n]|\$\(/\n/g')
  [ "${#causes[@]}" -gt 0 ] || return 0

  local text="empty-search: this search found nothing, but it may have missed files. ${causes[0]}"
  local k
  for ((k = 1; k < ${#causes[@]}; k++)); do text="$text; ${causes[$k]}"; done
  text="$text. Rerun before saying it does not exist."

  local log="${AGENT_KIT_EMPTY_SEARCH_LOG:-$HOME/$LOG_DEFAULT_REL}"
  if mkdir -p "$(dirname "$log")" 2>/dev/null; then
    (umask "$LOG_UMASK"; jq -nc --arg ts "$(date -u +%Y-%m-%dT%H:%M:%SZ)" --arg cwd "$cwd" --arg cmd "${command:0:LOG_COMMAND_CHARS}" \
      --arg note "$text" '{ts: $ts, cwd: $cwd, command: $cmd, note: $note}' >>"$log") 2>/dev/null || true
  fi
  jq -nc --arg e "$event" --arg t "$text" '{hookSpecificOutput: {hookEventName: $e, additionalContext: $t}}'
}

main 2>/dev/null || true
exit 0
