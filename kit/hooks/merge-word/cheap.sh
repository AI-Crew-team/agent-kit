# shellcheck shell=bash
# merge-word's cheap test: can the command of the payload land or merge at all? run.sh sources it after
# ../push-guard/guard.sh. Bash builtins only, so a harmless command starts no program. It says "maybe" too often and never
# "no" to a command lands.pl would find, so whatever lands.pl learns to read has to be named here too:
#   - the kit's own commands (land.sh, catch-up, auto-land, code-host) and the host tools that merge (gh, glab)
#   - the merges made another way: a `git push` option, a call of the host's API with curl, wget, http or xh
#   - a release or a tag published through gh, glab or the host's API
#   - a variable of the command that forms part of a word, or names the folder it moves to, which lands.pl fills in; a
#     variable added to with `+=`; and a program named by a variable next to a word that lands or merges
#   - in a folder that is gone, any command that says land
#   - a word written with $'...' or $"...", whose text only the full check reads
#   - the land, code_host.merge and code_host.driver strings of each project the command can be in: the agent-kit.json
#     that project_config (../../bin/lib.sh) gives from the cwd and from every folder the command names.
# When it cannot tell (a payload or a file it cannot read this way, GIT_DIR, very many folders), it says "maybe". So it does
# for a long command: bash reads text slowly, and the full check's programs do not. guard.sh reads no payload longer than
# GUARD_TEXT_MAX here; the limits below bound the lookups a short one can still ask for.

# A command that names more folders than this goes to the full check.
readonly CHEAP_FOLDERS_MAX=16
# The most words that could name a folder, the most times a folder is looked at, and the most moves to a folder named by a
# variable, that are read here.
readonly CHEAP_WORDS_MAX=1500
readonly CHEAP_LOOKS_MAX=200
readonly CHEAP_MOVES_MAX=32
# The programs that run the command after them: the names of %WRAPPERS in ../push-guard/shell-reader.pl.
readonly CHEAP_WRAPPERS=" env sudo doas nice gnice exec xargs timeout gtimeout time command caffeinate stdbuf ionice \
taskpolicy arch flock script watch xcrun with-secret mise op direnv uv uvx npx npm pnpm yarn bun bunx poetry bundle \
nohup builtin noglob nocorrect coproc source . setsid chronic unbuffer corepack "
# The HTTP programs, and the words that show a call that could merge.
readonly CHEAP_HTTP_RE='(^|[^A-Za-z0-9_.-])(curl|wget|https?|xhs?)([^A-Za-z0-9_-]|$)'
# A move to a folder: the flag or command, then a word that holds a variable.
readonly CHEAP_MOVE_NAME=4   # the group of CHEAP_MOVE_RE that holds the variable's name
readonly CHEAP_MOVE_RE='(^|[^A-Za-z0-9_-])(cd|pushd|-C|--cd|--chdir|--directory|--dir|--project|--cwd|-D)([ =]+-[-A-Za-z0-9@]*)*[ =]*[^ ;&|<>]*[$][{]?([A-Za-z_][A-Za-z0-9_]*)'
# The longest path a system takes.
readonly CHEAP_PATH_MAX=4096
# A variable's name that only quoting ends, with more of the word after it: "$a"b, $a''b, $a\b. Without the quotes it
# reads as another name.
readonly CHEAP_CUT_RE='[$][A-Za-z_][A-Za-z0-9_]*(["'\''\\]'$'\n''?)+[A-Za-z0-9_]'
# A variable's name, as it stands after a `$`.
readonly CHEAP_VAR_RE='^[{]?([A-Za-z_][A-Za-z0-9_]*)[}]?'
readonly CHEAP_ASSIGN_RE='^[A-Za-z_][A-Za-z0-9_]*[+]?='
# Stands for an escaped space while a text is split into words.
readonly CHEAP_SPACE=$'\x02'
readonly CHEAP_ADAPTER_FILE=agent-kit.json
readonly CHEAP_PRIVATE_DIR=private
readonly CHEAP_GITDIR="gitdir: "
readonly CHEAP_DRIVER_VERB=merge

# Exit 0 when what follows a variable's name (REST, up to the next `$`) or stands before it (BEFORE) glues it to a word.
cheap_glued_at() {   # cheap_glued_at BEFORE REST
  local before=""
  [ -z "$1" ] || before="${1: -1}"
  case "$before" in ''|[[:space:]]|';'|'&'|'|'|'<'|'>'|'('|')'|'='|'/') ;; *) return 0 ;; esac
  # Nothing left of the field means another `$` follows.
  case "${2:0:1}" in [[:space:]]|';'|'&'|'|'|'<'|'>'|'('|')'|'='|'/') return 1 ;; esac
  return 0
}

# Exit 0 when a variable this text assigns forms part of a word somewhere in it: the word then reads as neither does.
cheap_glued() {   # cheap_glued TEXT
  local LC_ALL=C text="$1" field before="" first=1 name
  [[ "$text" == *'$'* ]] || return 1
  local -a fields
  local IFS='$'
  set -f
  # shellcheck disable=SC2206  # split at each `$`; the space marks the end of the text
  fields=($text\ )
  set +f
  for field in "${fields[@]}"; do
    if [ -z "$first" ] && [[ "$field" =~ $CHEAP_VAR_RE ]]; then
      name="${BASH_REMATCH[1]}"
      # Whether it is glued first: searching the whole text for each `$` takes long.
      if cheap_glued_at "$before" "${field:${#BASH_REMATCH[0]}}" && [[ "$text" == *"$name="* ]]; then return 0; fi
    fi
    first=""
    before="$field"
  done
  return 1
}

# The adapter project_config would give from folder DIR into CHEAP_ADAPTER (empty for none), DIR's real path into
# CHEAP_DIR. Exit 1 when it cannot be told. It changes the working folder; cheap_project puts it back.
cheap_adapter() {   # cheap_adapter DIR
  local top common line main
  CHEAP_ADAPTER=""
  CHEAP_DIR="$1"
  cd -L -- "$1" 2>/dev/null && cd -P . 2>/dev/null || return 0
  CHEAP_DIR="$PWD"
  if [ -n "${AGENT_KIT_PROJECT:-}" ] && [ -f "$AGENT_KIT_PROJECT" ]; then CHEAP_ADAPTER="$AGENT_KIT_PROJECT"; return 0; fi
  [ -z "${GIT_DIR:-}${GIT_WORK_TREE:-}${GIT_COMMON_DIR:-}" ] || return 1
  top="${PWD%/}"
  while [ -n "$top" ] && [ ! -e "$top/.git" ]; do top="${top%/*}"; done
  [ -n "$top" ] || [ -e /.git ] || return 0
  if [ -f "$top/$CHEAP_ADAPTER_FILE" ]; then CHEAP_ADAPTER="$top/$CHEAP_ADAPTER_FILE"; return 0; fi
  if [ -d "$top/.git" ]; then common="$top/.git"
  else
    # A linked worktree or a submodule: .git names the git folder, and that one may name the shared one.
    line=""
    IFS= read -r line <"$top/.git" || [ -n "$line" ] || return 1
    case "$line" in "$CHEAP_GITDIR"*) common="${line#"$CHEAP_GITDIR"}" ;; *) return 1 ;; esac
    case "$common" in /*) ;; *) common="$top/$common" ;; esac
    if [ -f "$common/commondir" ]; then
      line=""
      IFS= read -r line <"$common/commondir" || [ -n "$line" ] || return 1
      case "$line" in /*) common="$line" ;; *) common="$common/$line" ;; esac
    fi
    cd -P -- "$common" 2>/dev/null || return 1
    common="$PWD"
  fi
  main="${common%/*}"
  [ ! -f "$main/$CHEAP_PRIVATE_DIR/$CHEAP_ADAPTER_FILE" ] || CHEAP_ADAPTER="$main/$CHEAP_PRIVATE_DIR/$CHEAP_ADAPTER_FILE"
  return 0
}

# Exit 0 when the command moves to a folder it names by a variable it sets itself: the full check fills that in.
cheap_moved() {   # cheap_moved TEXT
  local LC_ALL=C text="$1" name moves=0
  [[ "$text" == *'$'* ]] || return 1
  while [[ "$text" =~ $CHEAP_MOVE_RE ]]; do
    name="${BASH_REMATCH[$CHEAP_MOVE_NAME]}"
    case "$1" in *"$name="*|*"for $name "*|*read*" $name"*) return 0 ;; esac
    moves=$((moves + 1))
    [ "$moves" -le "$CHEAP_MOVES_MAX" ] || return 0
    text="${text#*"${BASH_REMATCH[0]}"}"
  done
  return 1
}

# Exit 0 when COMMAND holds every word an adapter's command VALUE needs, and WORD when given: each word's file name, up to
# the first one a shell would not pass on as it stands. A leading assignment or shell is not needed. Of a value that starts
# with a wrapper the full check reads what comes after it too, so only the last word is needed.
cheap_has() {   # cheap_has COMMAND VALUE [WORD]
  local LC_ALL=C command="$1" value="$2" word base started="" shell=""
  local -a words
  local IFS=$' \t\n'
  set -f
  # shellcheck disable=SC2206  # split at blanks
  words=($value)
  set +f
  [ "${#words[@]}" -gt 0 ] || return 1
  for word in "${words[@]}"; do
    [[ "$word" =~ $CHEAP_ASSIGN_RE ]] && continue
    case "$CHEAP_WRAPPERS" in *" ${word##*/} "*) words=("${words[${#words[@]} - 1]}") ;; esac
    break
  done
  for word in "${words[@]}"; do
    if [ -z "$started" ]; then
      [[ "$word" =~ $CHEAP_ASSIGN_RE ]] && continue
      if [ -z "$shell" ] && [ "${#words[@]}" -gt 1 ]; then
        case "${word##*/}" in bash|sh|zsh|dash|ksh) shell=1; continue ;; esac
      fi
      started=1
    fi
    case "$word" in '#'*|*[\<\>\&\|\;\(\)\`]*) break ;; esac
    base="${word##*/}"
    case "$base" in ''|'~'|*'$'*) continue ;; esac
    [[ "$command" == *"$base"* ]] || return 1
  done
  [ -z "${3:-}" ] || [[ "$command" == *"$3"* ]]
}

# Exit 0 when COMMAND could run one of the commands that ADAPTER names, or ADAPTER cannot be read here.
cheap_adapter_names() {   # cheap_adapter_names COMMAND ADAPTER
  local LC_ALL=C command="$1" content="" key value
  [ -r "$2" ] || return 0
  IFS= read -r -d '' content <"$2"
  [[ "$content" != *'\u'* ]] || return 0
  for key in land merge driver; do
    guard_strings "$content" "$key"
    [ "${#GUARD_VALUES[@]}" -gt 0 ] || continue
    for value in "${GUARD_VALUES[@]}"; do
      guard_decode "$value" || return 0
      guard_plain "$GUARD_TEXT"
      if [ "$key" = driver ]; then
        case "$GUARD_PLAIN" in github|gitlab|git) continue ;; esac
        ! cheap_has "$command" "$GUARD_PLAIN" "$CHEAP_DRIVER_VERB" || return 0
      else
        ! cheap_has "$command" "$GUARD_PLAIN" || return 0
      fi
    done
  done
  return 1
}

# Looks at folder DIR: its adapter's commands against COMMAND, and DIR as a base for the relative folders after it.
# Exit 0 for "maybe". Reads and grows CHEAP_BASES, CHEAP_SEEN and CHEAP_ADAPTERS.
cheap_look() {   # cheap_look COMMAND DIR
  CHEAP_LOOKS=$((CHEAP_LOOKS + 1))
  [ "$CHEAP_LOOKS" -le "$CHEAP_LOOKS_MAX" ] || return 0
  cheap_adapter "$2" || return 0
  case "$CHEAP_SEEN" in *"$GUARD_NEWLINE$CHEAP_DIR$GUARD_NEWLINE"*) return 1 ;; esac
  CHEAP_SEEN+="$CHEAP_DIR$GUARD_NEWLINE"
  CHEAP_BASES+=("$CHEAP_DIR")
  [ "${#CHEAP_BASES[@]}" -le "$CHEAP_FOLDERS_MAX" ] || return 0
  [ -n "$CHEAP_ADAPTER" ] || return 1
  case "$CHEAP_ADAPTERS" in *"$GUARD_NEWLINE$CHEAP_ADAPTER$GUARD_NEWLINE"*) return 1 ;; esac
  CHEAP_ADAPTERS+="$CHEAP_ADAPTER$GUARD_NEWLINE"
  cheap_adapter_names "$1" "$CHEAP_ADAPTER"
}

# Looks at the folder WORD names, from any folder found so far; exit 0 for "maybe", 1 when it says nothing.
cheap_word() {   # cheap_word COMMAND WORD
  local word="$2" base
  # shellcheck disable=SC2088  # the command's own text, with its tilde as written
  case "$word" in
    '~') word="$HOME" ;;
    '~/'*) word="$HOME/${word#??}" ;;
    '$HOME'|'${HOME}') word="$HOME" ;;
    '$HOME/'*|'${HOME}/'*) word="$HOME/${word#*/}" ;;
    -[!-]*C*|-C*) word="${word#-*C}" ;;   # env -C with the folder attached
  esac
  case "$word" in
    '') return 1 ;;
    /*) [ -d "$word" ] && cheap_look "$1" "$word" ;;
    *)
      for base in ${CHEAP_BASES[@]+"${CHEAP_BASES[@]}"}; do
        [ -d "$base/$word" ] || continue
        ! cheap_look "$1" "$base/$word" || return 0
      done
      return 1 ;;
  esac
}

# The words of the command in GUARD_CMD that can name a folder, into CHEAP_WORDS: split at blanks and operators, and each
# quoted stretch whole, for a path with spaces.
cheap_words() {
  local LC_ALL=C field spaced first=1
  local -a fields out
  # shellcheck disable=SC2141  # the backslash is the separator
  local IFS=$'\\'
  set -f
  # shellcheck disable=SC2206
  fields=($GUARD_CMD.)
  set +f
  out=()
  for field in "${fields[@]}"; do
    if [ -z "$first" ]; then
      field="${field#"$GUARD_NEWLINE"}"
      [[ "$field" != ' '* ]] || field="$CHEAP_SPACE${field# }"
    fi
    first=""
    out+=("$field")
  done
  IFS=
  spaced="${out[*]}"
  spaced="${spaced%.}"
  set -f
  IFS=$'\'"'
  # shellcheck disable=SC2206
  CHEAP_WORDS=($spaced)
  # shellcheck disable=SC2206
  fields=($GUARD_CMD)
  IFS=$' \t\n;&|()<>=`"\''
  # shellcheck disable=SC2206
  out=($spaced)
  set +f
  CHEAP_WORDS=(${CHEAP_WORDS[@]+"${CHEAP_WORDS[@]}"} ${fields[@]+"${fields[@]}"} ${out[@]+"${out[@]}"})
}

# Exit 0 when a project the command can be in names it.
cheap_projects() {   # cheap_projects COMMAND
  local command="$1" cwd="" word
  guard_strings "$GUARD_PAYLOAD" cwd
  if [ "${#GUARD_VALUES[@]}" -gt 0 ]; then
    guard_decode "${GUARD_VALUES[0]}" || return 0
    cwd="$GUARD_TEXT"
  fi
  # With the folder gone the full check cannot read its project, and takes a command that says land for a landing.
  if [ ! -d "$cwd" ]; then
    [[ "$command" != *land* ]] || return 0
    cwd=/
  fi
  CHEAP_LOOKS=0
  CHEAP_BASES=()
  CHEAP_ADAPTERS="$GUARD_NEWLINE"
  CHEAP_SEEN="$GUARD_NEWLINE"
  ! cheap_look "$command" "$cwd" || return 0
  # `cd` with no folder goes home.
  [[ "$command" != *cd* ]] || ! cheap_look "$command" "$HOME" || return 0
  cheap_words
  [ "${#CHEAP_WORDS[@]}" -le "$CHEAP_WORDS_MAX" ] || return 0
  for word in ${CHEAP_WORDS[@]+"${CHEAP_WORDS[@]}"}; do
    [ "${#word}" -le "$CHEAP_PATH_MAX" ] || continue   # no folder has a longer name
    word="${word//$CHEAP_SPACE/ }"
    ! cheap_word "$command" "$word" || return 0
  done
  return 1
}

cheap_project() {   # cheap_project COMMAND
  local back="$PWD" rc
  cheap_projects "$1"
  rc=$?
  cd -- "$back" 2>/dev/null || true
  return "$rc"
}

# Exit 0 when the command of GUARD_PAYLOAD could land or merge.
cheap_could_land() {
  guard_command
  case $? in "$GUARD_RC_NONE") return 1 ;; "$GUARD_RC_UNSURE") return 0 ;; esac
  ! guard_dollar_quoted || return 0
  local LC_ALL=C command="$GUARD_PLAIN"
  case "$command" in *land.sh*|*catch-up*|*auto-land*) return 0 ;; esac
  [[ "$command" != *code-host* || "$command" != *merge* ]] || return 0
  if [[ "$command" == *gh* || "$command" == *glab* ]]; then
    case "$command" in *merge*|*accept*|*graphql*|*when-pipeline-succeeds*) return 0 ;; esac
    case "$command" in *release*create*|*release*new*|*release*edit*|*api*releases*|*api*git/refs*|*api*git/tags*|*repository/tags*) return 0 ;; esac
  fi
  case "$command" in *auto_merge*|*merge_when_pipeline*) return 0 ;; esac
  # `+=` builds a word out of parts.
  [[ "$command" != *'+='* ]] || return 0
  if [[ "$command" =~ $CHEAP_HTTP_RE ]]; then
    case "$command" in *merge*|*Merge*|*graphql*|*enqueue*|*releases*|*git/refs*|*git/tags*|*repository/tags*) return 0 ;; esac
  fi
  if [[ "$command" == *'$'* || "$command" == *'`'* ]]; then
    case "$command" in *merge*|*accept*|*graphql*|*when-pipeline-succeeds*|*--item*|*--land*|*--keep-worktree*|*--now*) return 0 ;; esac
    [[ ! "$GUARD_CMD" =~ $CHEAP_CUT_RE ]] || return 0
  fi
  ! cheap_moved "$command" || return 0
  ! cheap_glued "$command" || return 0
  cheap_project "$command"
}
