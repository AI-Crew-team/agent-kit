# shellcheck shell=bash
# Sourced by code-literals.sh, vue-template.sh and folder-structure.sh: is a call of a copied check run by a file that runs
# things, or by the `check` of the project's adapter? A text search, line by line, the lines of a YAML block scalar taken
# together (separate items of a `script:` list are not): a call built in code, or reached through `cd`, is not seen and the
# check reports it missing. Exit codes as ../../README.md.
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
# the call of the folder structure wrapper; the first group is the script, the second what ends the call
readonly STRUCTURE_CALL="([^[:space:]\"'=\`(;&|]*check-structure\\.sh)[\"']?([[:space:]\"'),};&|]|\$)"
# what may stand before a command on its line: indent, a YAML list item or key, a quote, a Makefile prefix, a bracket
readonly LEAD='^[[:space:]]*(-[[:space:]]+)?((run|script|entry|cmd):[[:space:]]*)?["'"'"']?[@-]?[({[:space:]]*'
# the call stands in the condition of an if or of a loop; the group after LEAD's and the word before is the keyword
readonly CONDITION="${LEAD}((then|else|do)[[:space:]]+)?(if|elif|while|until)[[:space:]]"
# the keyword's group in CONDITION
readonly KEYWORD_GROUP=6
# the call is negated
readonly NEGATED="${LEAD}((then|else|do|if|elif|while|until)[[:space:]]+)?![[:space:]]"
readonly END_OF_IF='(^|[;[:space:]])fi([;&|)}[:space:]]|$)'
readonly OTHER_BRANCH='(^|[;[:space:]])(else|elif)([;[:space:]]|$)'
# an exit that fails whatever ran before it: `$?` is 0 after a negated call
readonly EXITS_FAILING='(^|[;{[:space:]])(exit|return)[[:space:]]+([1-9][0-9]*|"?\$[A-Za-z_{])'
# the shell files whose lines are one program, so that what an earlier line does holds for a later one
readonly SHELL_FILES='(\.sh$|(^|/)\.husky/)'
readonly YAML_FILES='\.ya?ml$'
# the line that opens a YAML block scalar, `KEY: |`, `- KEY: |` or `- |`; the groups are what stands before the key, the key,
# and the indentation the header names
readonly BLOCK_HEADER='^( *(-[[:space:]]+)?)([^[:space:]:#]+:[[:space:]]+)?[|>][-+]?([0-9]*)[-+]?[[:space:]]*$'
readonly BEFORE_KEY_GROUP=1 KEY_GROUP=3 INDENT_GROUP=4
readonly BLANK_LINE='^[[:space:]]*$'
# a script that is about to be copied counts as there
coming_script=""
# the words that stand for the project's own command in a printed step
readonly OWN_COMMAND='<the command that is there>'
# adopting a check changes the adapter, or what CI runs
readonly PERSON_MERGES="A person merges the change request that adopts the check."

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

# wrap_form CALL: CALL in front of the project's own command, as the text of a JSON string. The line break before the closing
# bracket keeps it closed after a command that ends in a comment.
wrap_form() {
  local call
  call="$(jq -rn --arg c "$1" '$c | tojson[1:-1]')"
  printf '%s && (\\n%s\\n)' "$call" "$OWN_COMMAND"
}

# commands FILE [INDEX]: the lines of a file that runs things, a command that goes on to the next line joined to it, without
# comments and without the Makefile lines whose `-` prefix ignores a failure. Of a package.json, the script number INDEX.
commands() {
  local ignored='^$'
  [ "${1##*/}" != Makefile ] || ignored="$IGNORED_RECIPE"
  if [ "${1##*/}" = "$PACKAGE_JSON" ]; then jq -r --argjson i "$2" '[.scripts // {} | .[] | strings][$i]' "$1" 2>/dev/null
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

# unreached TEXT: 0 when the shell never gets to a command that stands right after TEXT, or only by failing: an `exit` or an
# `exec` of a program that always runs comes first, or a `||` of the same list. What an if, a loop, a case or a group holds
# may not run, so it ends nothing. A here document is text, not commands.
unreached() {
  # the added line break is the one awk takes off, so a TEXT that ends in one still does
  printf '%s\n' "$1" | awk -v pair="$OPERATOR_LENGTH" '
    function fresh() { cond[depth] = 0; ored[depth] = 0; start = 1 }
    function open_group() { depth++; fresh() }
    function close_group() { if (depth > 0) depth--; start = 0 }
    { s = s (NR > 1 ? "\n" : "") $0 }
    END {
      n = length(s); depth = 0; cases = 0; quote = ""; here = ""; joined = 0; fresh()
      for (i = 1; i <= n; i++) {
        c = substr(s, i, 1); two = substr(s, i, pair)
        if (quote != "") { if (c == "\\" && quote == "\"") i++; else if (c == quote) quote = ""; continue }
        if (c == " " || c == "\t") continue
        if (two == "<<" && substr(s, i + pair, 1) != "<") {
          rest = substr(s, i + pair); sub(/^-?[ \t]*["\047\\]?/, "", rest)
          if (match(rest, /^[A-Za-z_][A-Za-z0-9_]*/)) here = substr(rest, 1, RLENGTH)
          i++; start = 0; continue
        }
        if (c == "\n") {
          while (here != "" && i < n) {
            rest = substr(s, i + 1); end = index(rest, "\n")
            line = end ? substr(rest, 1, end - 1) : rest
            i += length(line) + (end ? 1 : 0)
            sub(/^\t+/, "", line)
            if (line == here) here = ""
          }
          if (!joined) fresh()
          continue
        }
        joined = 0
        if (two == "&&" || two == "||") { cond[depth] = 1; if (two == "||") ored[depth] = 1; start = 1; joined = 1; i++; continue }
        if (c == ";" || c == "&") { fresh(); continue }
        if (c == "|") { cond[depth] = 1; start = 1; joined = 1; continue }
        if (c == "(") { if (!cases) open_group(); else start = 1; continue }
        if (c == ")") { if (!cases) close_group(); else start = 1; continue }
        if (c == "{" && substr(s, i + 1, 1) ~ /[ \t\n]/) { open_group(); continue }
        if (c == "}" && substr(s, i - 1, 1) ~ /[ \t\n;]/) { close_group(); continue }
        if (c == "\\") { i++; start = 0; continue }
        if (c == "\"" || c == "\047") { quote = c; start = 0; continue }
        if (!match(substr(s, i), /^[^ \t\n;&|(){}<>"\047\\]+/)) { start = 0; continue }
        word = substr(s, i, RLENGTH); i += RLENGTH - 1
        if (!start) continue
        if (word ~ /^(then|do|else|elif|!)$/) { fresh(); continue }
        if (word ~ /^(if|case|for|while|until|select)$/) { if (word == "case") cases++; open_group(); continue }
        if (word ~ /^(fi|esac|done)$/) { if (word == "esac" && cases) cases--; close_group(); continue }
        start = 0
        if (depth > 0 || cond[depth]) continue
        if (word == "exit") dead = 1
        # an exec with only redirections goes on in the same shell
        if (word == "exec" && substr(s, i + 1) !~ /^[ \t]*([0-9]*[<>]|[;&|\n]|$)/) dead = 1
      }
      for (d = 0; d <= depth; d++) if (ored[d]) dead = 1
      exit !dead
    }'
}

# loses_by_grammar CLAUSE SEGMENT AFTER: the shell drops the failure of the call because of where it stands: `! CALL`, the
# condition of a loop, or of an `if` that does not exit with a failure when the call fails. CLAUSE is what is before the call
# since the last `;` or new line, SEGMENT since the last operator. An `if !` whose `fi` is not in sight counts as kept.
loses_by_grammar() {
  local keyword="" negated="" then_branch
  [[ "$1" =~ $CONDITION ]] && keyword="${BASH_REMATCH[KEYWORD_GROUP]}"
  [[ "$2" =~ $NEGATED ]] && negated=1
  case "$keyword" in
    while | until) return 0 ;;
    "") [ -n "$negated" ]; return ;;
  esac
  [ -n "$negated" ] || return 0
  [[ "$3" =~ $END_OF_IF ]] || return 1
  then_branch="${3%%"${BASH_REMATCH[0]}"*}"
  if [[ "$then_branch" =~ $OTHER_BRANCH ]]; then then_branch="${then_branch%%"${BASH_REMATCH[0]}"*}"; fi
  ! [[ "$then_branch" =~ $EXITS_FAILING ]]
}

# script_there SCRIPT BASE: the script a call names is a file, seen from BASE, or one about to be copied
script_there() {
  case "${1#./}" in "$coming_script" | "$MAIN_MARK/$coming_script") [ -z "$coming_script" ] || return 0 ;; esac
  case "$1" in
    /*) [ -f "$1" ] ;;
    "$MAIN_MARK"/*) [ -f "$(main_of "$2")/${1#*/}" ] ;;
    *) [ -f "$2/$1" ] ;;
  esac
}

# runs FILE BASE CALL_PATTERN: FILE makes the call, the script it names exists, seen from BASE, and its failure is kept
runs() {
  local line rest script call="$3" words before after command strict="" at count earlier="" whole=""
  local yaml="" column="" strip="" indent
  local -a texts=()
  case "${1##*/}" in
    # the adapter's check is one command for `sh -c`: its lines belong together
    "$ADAPTER_NAME") strict=1; line="$(commands "$1")"; texts=("$line") ;;
    # and so is each script of package.json
    "$PACKAGE_JSON")
      strict=1
      count="$(jq -r '[.scripts // {} | .[] | strings] | length' "$1" 2>/dev/null)"
      for ((at = 0; at < ${count:-0}; at++)); do line="$(commands "$1" "$at")"; texts+=("$line"); done ;;
    *)
      while IFS= read -r line || [ -n "$line" ]; do texts+=("$line"); done < <(commands "$1") ;;
  esac
  [[ "$1" =~ $SHELL_FILES ]] && whole=1
  [[ "$1" =~ $YAML_FILES ]] && yaml=1
  for line in ${texts[@]+"${texts[@]}"}; do
    # in a YAML file `column` is set inside a block: its lines are one program, without the block's indentation
    if [ -n "$yaml" ]; then
      [ -n "$column" ] && [[ "$line" =~ $BLANK_LINE ]] && continue
      indent="${line%%[^ ]*}"
      if [ -n "$column" ] && [ "${#indent}" -gt "$column" ]; then
        strip="${strip:-${#indent}}"
        line="${line:$((${#indent} < strip ? ${#indent} : strip))}"
      else
        column="" strip="" earlier="" whole=""
        if [[ "$line" =~ $BLOCK_HEADER ]]; then
          column="${#indent}"
          [ -z "${BASH_REMATCH[KEY_GROUP]}" ] || column="${#BASH_REMATCH[BEFORE_KEY_GROUP]}"
          [ -z "${BASH_REMATCH[INDENT_GROUP]}" ] || strip=$((column + BASH_REMATCH[INDENT_GROUP]))
          whole=1
          continue
        fi
      fi
    fi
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
      unreached "$earlier$before" && continue
      lost "$after" "$strict" && continue
      loses_by_grammar "${before##*[;$LINE_BREAK]}" "${before##*[;&|$LINE_BREAK]}" "$after" && continue
      script_there "$script" "$2" && return 0
    done
    [ -z "$whole" ] || earlier="$earlier$line$LINE_BREAK"
  done
  return 1
}

# makes FILE BASE KIND COMING: runs(), for the call of KIND (structure, or the name of a code check), with the script COMING,
# which is about to be copied, counted as there
makes() {
  local pattern="$STRUCTURE_CALL"
  [ "$3" = structure ] || pattern="$(code_call "$3")"
  coming_script="$4"
  runs "$1" "$2" "$pattern"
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
  for file in ${files[@]+"${files[@]}"}; do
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
  echo "$PERSON_MERGES"
  echo "Copy the kit's templates/project/lint/ to scripts/lint/ in the project (see its README.md)."
  echo "Adopt today's cases: node scripts/lint/code-checks.mjs $name . --update-baseline"
  echo "Commit the baseline file it writes."
  echo "Then add this command to CI and the commit hook: node scripts/lint/code-checks.mjs $name ."
  echo "In front of a command that is there, such as \"check\" in $ADAPTER_NAME, as a JSON string holds it: $(wrap_form "node scripts/lint/code-checks.mjs $name .")"
  exit "$EXIT_MISSING"
}
