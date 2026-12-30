# shellcheck shell=bash
# Sourced by code-literals.sh, vue-template.sh and folder-structure.sh: is a call of a copied check run by a file that runs
# things, or by the `check` of the project's adapter? A text search, line by line: a call built in code, or reached through
# `cd`, is not seen and the check reports it missing. Exit codes as ../../README.md.
readonly EXIT_DONE=0
readonly EXIT_MISSING=1
readonly EXIT_NOT_APPLICABLE=2
readonly KIT_REPO_MARKER=kit/project-checks/comment-limit.sh
readonly PACKAGE_JSON=package.json
# the adapters whose `check` runs things, relative to the project
readonly ADAPTERS=('agent-kit.json' 'private/agent-kit.json')
readonly ADAPTER_NAME=agent-kit.json
# root and two levels down
readonly MARKER_PATTERN='^([^/]+/){0,2}[^/]+$'
# globs, expanded inside the project
readonly RUNNER_FILES=('Makefile' '.gitlab-ci.yml' 'Taskfile*.yml' 'Taskfile*.yaml' 'lefthook*.yml' 'lefthook*.yaml'
  '.pre-commit-config.yaml' '.husky/*' '.github/workflows/*' 'scripts/*.sh')
# files a .gitlab-ci.yml may include, at any depth
readonly INCLUDED_CI='^\.gitlab/.*\.yml$'
readonly GITLAB_FILES='(^|/)(\.gitlab-ci\.yml$|\.gitlab/)'
# a command that only prints its words
readonly PRINTS='^[[:space:]]*(-[[:space:]]+)?((run|script|entry|cmd):[[:space:]]*)?((then|else|do)[[:space:]]+)?["'"'"']?[@-]?(echo|printf)([[:space:]]|$)'
# what follows a call and throws its failure away: `||`, or a `;` before a command that succeeds
readonly THROWN_AWAY='^[^;]*(\|\||;[[:space:]]*(exit[[:space:]]+0|true|:|echo|printf)([^[:alnum:]_]|$))'
# or a pipe on the call itself: one after `&&` belongs to the next command
readonly PIPED='^[^;]*\|'
# the length of a two-character shell operator, such as && or ||
readonly OPERATOR_LENGTH=2
readonly LINE_BREAK=$'\n'
# a call with more chained behind it
readonly CHAINED='^[^;|]*&&'
# `|| exit` with a failing status keeps the failure
readonly FAILS_AGAIN='^[^;|]*\|\|[[:space:]]*exit([[:space:]]+([1-9][0-9]*|\$\?|"\$\?"))?[[:space:]"'"'"')}]*($|[;&])'
# the group of the call's pattern that holds what ends the call
readonly ENDING_GROUP=2
readonly IGNORED_RECIPE='^[[:space:]]+[@+]*-'
readonly GITHUB_FILES='(^|/)\.github/workflows/'
# how a call of the private layout names the main worktree, the only one that holds private/, from any linked one
# the words stand in a check command as they are, and its shell expands them
# shellcheck disable=SC2016
readonly MAIN_WORKTREE='$(git rev-parse --path-format=absolute --git-common-dir)/..'
readonly MAIN_MARK=@main
# options with which a call checks nothing
readonly NOT_A_CHECK='--(update-baseline|list)'

# project_files DIR: tracked and untracked files git does not ignore, without dependencies
project_files() { git -C "$1" ls-files --cached --others --exclude-standard 2>/dev/null | grep -vE '(^|/)node_modules/'; }

# without_allowed_failures: a GitLab file without the jobs that say `allow_failure: true` as a key of their own, at the
# indent of the job's first key (under `rules:` it is deeper)
without_allowed_failures() {
  awk 'function flush() { if (!allowed) printf "%s", block; block = ""; allowed = 0; key = 0 }
    /^[^[:space:]#-]/ { flush() }
    { block = block $0 "\n" }
    /^[[:space:]]+[^[:space:]#]/ { match($0, /^[[:space:]]+/); indent = RLENGTH; if (!key) key = indent }
    /^[[:space:]]+allow_failure:[[:space:]]*true([[:space:]]|$)/ { if (indent == key) allowed = 1 }
    END { flush() }'
}

# without_tolerated_jobs: a GitHub workflow without the jobs that say `continue-on-error: true` as a key of their own
without_tolerated_jobs() {
  awk 'function flush() { if (!tolerated) printf "%s", block; block = ""; tolerated = 0; key = 0 }
    /^[^[:space:]#]/ { flush(); jobs = /^jobs:[[:space:]]*(#.*)?$/; level = 0; print; next }
    !jobs { print; next }
    !/^[[:space:]]*(#|$)/ {
      match($0, /^[[:space:]]*/); indent = RLENGTH
      if (!level) level = indent
      if (indent <= level) flush(); else if (!key) key = indent
    }
    { block = block $0 "\n" }
    /^[[:space:]]+continue-on-error:[[:space:]]*true([[:space:]]|$)/ { if (indent == key) tolerated = 1 }
    END { flush() }'
}

# without_tolerated_steps: a GitHub workflow without the list items (steps) that say `continue-on-error: true`
without_tolerated_steps() {
  awk 'function flush() { if (!tolerated) printf "%s", block; block = ""; tolerated = 0; inside = 0 }
    { match($0, /^[[:space:]]*/); indent = RLENGTH }
    inside && !/^[[:space:]]*(#|$)/ && indent <= depth { flush() }
    !inside && /^[[:space:]]*-[[:space:]]/ { inside = 1; depth = indent }
    !inside { print; next }
    { block = block $0 "\n" }
    /^[[:space:]]*(-[[:space:]]+)?continue-on-error:[[:space:]]*true([[:space:]]|$)/ { tolerated = 1 }
    END { flush() }'
}

# commands FILE: the lines of a file that runs things, a command that goes on to the next line joined to it, without
# comments and without the Makefile lines whose `-` prefix ignores a failure
commands() {
  local ignored='^$'
  [ "${1##*/}" != Makefile ] || ignored="$IGNORED_RECIPE"
  if [ "${1##*/}" = "$PACKAGE_JSON" ]; then jq -r '.scripts // {} | .[] | strings' "$1" 2>/dev/null
  elif [ "${1##*/}" = "$ADAPTER_NAME" ]; then jq -r '.check // "" | strings' "$1" 2>/dev/null
  elif [[ "$1" =~ $GITLAB_FILES ]]; then without_allowed_failures <"$1"
  elif [[ "$1" =~ $GITHUB_FILES ]]; then without_tolerated_jobs <"$1" | without_tolerated_steps
  else cat "$1"; fi |
    sed -E -e 's/^[[:space:]]*#.*//' -e ':join' -e '/(\\|\|\|)[[:space:]]*$/{N;s/\\\n/ /;s/\n/ /;b join' -e '}' \
      -e 's/[[:space:]]#.*//' -e 's/[0-9]*>&[0-9-]//g' |
    grep -vE "$ignored"
}

# code_call NAME: the pattern of a call of `code-checks.mjs NAME`; the first group is the script, the second what ends the call
code_call() {
  printf '%s' "([^[:space:]\"'=\`(;&|]*code-checks\\.mjs)[\"']?[[:space:]]+$1([[:space:]\"'),};&|]|\$)"
}

# main_of DIR: the main worktree of the repository DIR is in
main_of() { printf '%s/..' "$(git -C "$1" rev-parse --path-format=absolute --git-common-dir 2>/dev/null)"; }

# lost AFTER STRICT: 0 when AFTER, what follows a call in its command line or check, loses the call's failure: a pipe right
# after it, `||` with no failing exit, `&`, or another command behind `;` or a new line. A group in ( ) or { } counts as one
# command. STRICT empty: a file whose shell may stop at a failure, so only a call chained with `&&` is followed this far.
lost() {
  [ -n "$2" ] || [[ "$1" =~ $CHAINED ]] || return 1
  printf '%s' "$1" | AGAIN="$FAILS_AGAIN" awk -v pair="$OPERATOR_LENGTH" '
    { s = s (NR > 1 ? "\n" : "") $0 }
    END {
      n = length(s); depth = 0; quote = ""; chained = 0; ended = 0
      for (i = 1; i <= n; i++) {
        c = substr(s, i, 1); two = substr(s, i, pair)
        if (quote != "") { if (c == "\\" && quote == "\"") i++; else if (c == quote) quote = ""; continue }
        if (ended && c !~ /[ \t\n;)}]/) exit (substr(s, i) ~ /^(then|do|fi|done|esac)([ \t\n;]|$)/)
        if (c == "\\") { i++; continue }
        if (c == "\"" || c == "\047") { quote = c; continue }
        if (c == "(" || (c == "{" && substr(s, i + 1, 1) ~ /[ \t\n]/)) { depth++; continue }
        if (c == ")" || (c == "}" && substr(s, i - 1, 1) ~ /[ \t\n;]/)) { if (depth > 0) depth--; continue }
        if (depth > 0) continue
        if (two == "&&") { chained = 1; i++; while (substr(s, i + 1, 1) ~ /[ \t\n]/) i++; continue }
        if (two == "||") exit (substr(s, i) ~ ENVIRON["AGAIN"])
        if (c == "|") { if (!chained) exit 0; continue }
        if (c == "&") exit 0
        if (c == ";" || c == "\n") ended = 1
      }
      exit 1
    }'
}

# runs FILE BASE CALL_PATTERN: FILE makes the call, the script it names exists, seen from BASE, and its failure is kept
runs() {
  local line rest script call="$3" words before after command strict=""
  local -a texts=()
  case "${1##*/}" in
    # the adapter's check is one command for `sh -c`: its lines belong together
    "$ADAPTER_NAME") strict=1; line="$(commands "$1")"; texts=("$line") ;;
    *)
      [ "${1##*/}" != "$PACKAGE_JSON" ] || strict=1
      while IFS= read -r line || [ -n "$line" ]; do texts+=("$line"); done < <(commands "$1") ;;
  esac
  for line in ${texts[@]+"${texts[@]}"}; do
    line="${line//"$MAIN_WORKTREE"/$MAIN_MARK}"
    rest="$line"
    while [[ "$rest" =~ $call ]]; do
      words="${BASH_REMATCH[0]}" script="${BASH_REMATCH[1]}"
      before="${line%"$rest"}${rest%%"$words"*}"
      after="${BASH_REMATCH[ENDING_GROUP]}${rest#*"$words"}"
      rest="$after"
      command="${before##*[;&|$LINE_BREAK]}$words${after%%[;&|$LINE_BREAK]*}"
      [[ "$command" =~ $PRINTS ]] && continue
      [[ "$command" =~ $NOT_A_CHECK ]] && continue
      if [ -z "$strict" ] && [[ "$after" =~ $THROWN_AWAY || "${after%%&&*}" =~ $PIPED ]] && ! [[ "$after" =~ $FAILS_AGAIN ]]; then continue; fi
      lost "$after" "$strict" && continue
      case "$script" in
        /*) [ -f "$script" ] && return 0 ;;
        "$MAIN_MARK"/*) [ -f "$(main_of "$2")/${script#*/}" ] && return 0 ;;
        *) [ -f "$2/$script" ] && return 0 ;;
      esac
    done
  done
  return 1
}

# wired DIR CALL_PATTERN: some file that runs things, or an adapter's check, makes the call
wired() {
  local dir="$1" file
  local -a files
  files=()
  while IFS= read -r file; do files+=("$dir/$file"); done < <(
    cd "$dir" && for file in ${RUNNER_FILES[*]}; do [ -f "$file" ] && printf '%s\n' "$file"; done
  )
  while IFS= read -r file; do files+=("$dir/$file"); done < <(
    project_files "$dir" | grep -E "$MARKER_PATTERN" | grep -E "(^|/)$PACKAGE_JSON\$"
    project_files "$dir" | grep -E "$INCLUDED_CI"
  )
  for file in "${files[@]}"; do
    if [ "${file##*/}" = "$PACKAGE_JSON" ]; then runs "$file" "${file%/*}" "$2" && return 0; fi
    runs "$file" "$dir" "$2" && return 0
  done
  for file in "${ADAPTERS[@]}"; do
    [ -f "$dir/$file" ] && runs "$dir/$file" "$dir" "$2" && return 0
  done
  return 1
}

# report DIR NAME APPLIES_PATTERN WHAT_PASSES [FIRST_STEP [NOTE]]: the whole check of a code check; an empty pattern applies to
# any project
report() {
  local dir="$1" name="$2" tracked
  [ ! -f "$dir/$KIT_REPO_MARKER" ] || exit "$EXIT_NOT_APPLICABLE"
  # a captured list: under pipefail, `grep -q` at the end of a pipe turns a match into a failure by SIGPIPE
  tracked="$(git -C "$dir" ls-files --cached 2>/dev/null | grep -vE '(^|/)node_modules/')"
  grep -qE "$3" <<<"$tracked" || exit "$EXIT_NOT_APPLICABLE"
  wired "$dir" "$(code_call "$name")" && exit "$EXIT_DONE"
  echo "Nothing runs the $name code check, so $4 pass unnoticed."
  [ -z "${6:-}" ] || echo "$6"
  [ -z "${5:-}" ] || echo "$5"
  echo "Copy the kit's templates/project/lint/ to scripts/lint/ in the project (see its README.md)."
  echo "Adopt today's cases: node scripts/lint/code-checks.mjs $name . --update-baseline"
  echo "Commit the baseline file it writes."
  echo "Then add this command to CI and the commit hook: node scripts/lint/code-checks.mjs $name ."
  exit "$EXIT_MISSING"
}
