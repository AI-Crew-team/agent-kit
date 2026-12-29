# shellcheck shell=bash
# Sourced by code-literals.sh and vue-template.sh: is `code-checks.mjs <name>` run by a file that runs things?
# A text search, line by line: a call built in code, or reached through `cd`, is not seen and the check reports it missing.
# Exit codes as ../README.md.
readonly EXIT_DONE=0
readonly EXIT_MISSING=1
readonly EXIT_NOT_APPLICABLE=2
readonly KIT_REPO_MARKER=kit/project-checks/comment-limit.sh
readonly PACKAGE_JSON=package.json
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
# options with which a call checks nothing
readonly NOT_A_CHECK='--(update-baseline|list)'

# project_files DIR: tracked and untracked files git does not ignore, without dependencies
project_files() { git -C "$1" ls-files --cached --others --exclude-standard 2>/dev/null | grep -vE '(^|/)node_modules/'; }

# without_allowed_failures: a GitLab file without the top-level blocks that say `allow_failure: true`
without_allowed_failures() {
  awk 'function flush() { if (!allowed) printf "%s", block; block = ""; allowed = 0 }
    /^[^[:space:]#-]/ { flush() }
    { block = block $0 "\n" }
    /^[[:space:]]+allow_failure:[[:space:]]*true([[:space:]]|$)/ { allowed = 1 }
    END { flush() }'
}

# commands FILE: the lines of a file that runs things, one command per line, without comments, commands whose failure is
# thrown away (`|| true`, `|| :`, `; true`) and commands that only print
commands() {
  if [ "${1##*/}" = "$PACKAGE_JSON" ]; then jq -r '.scripts // {} | .[] | strings' "$1" 2>/dev/null
  elif [[ "$1" =~ $GITLAB_FILES ]]; then without_allowed_failures <"$1"
  else cat "$1"; fi |
    sed -e ':join' -e '/\\$/{N;s/\\\n/ /;b join' -e '}' -e 's/^[[:space:]]*#.*//' -e 's/[[:space:]]#.*//' |
    sed -E -e 's/[0-9]*>&[0-9-]//g' -e 's/[^;|]*(\|\||;)[[:space:]]*(true|:)([[:space:];&|)}"'"'"']|$)/\3/g' |
    tr ';&|' '\n\n\n' | grep -vE "$PRINTS"
}

# runs FILE BASE NAME: FILE calls a `code-checks.mjs NAME` that exists, seen from BASE
runs() {
  local line script call
  call="([^[:space:]\"'=\`(]*code-checks\\.mjs)[\"']?[[:space:]]+$3([[:space:]\"'),}]|\$)"
  while IFS= read -r line || [ -n "$line" ]; do
    [[ "$line" =~ $call ]] || continue
    script="${BASH_REMATCH[1]}"
    [[ "$line" =~ $NOT_A_CHECK ]] && continue
    case "$script" in /*) [ -f "$script" ] && return 0 ;; *) [ -f "$2/$script" ] && return 0 ;; esac
  done < <(commands "$1")
  return 1
}

# wired DIR NAME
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
  return 1
}

# report DIR NAME APPLIES_PATTERN WHAT_PASSES [FIRST_STEP]: the whole check
report() {
  local dir="$1" name="$2"
  [ ! -f "$dir/$KIT_REPO_MARKER" ] || exit "$EXIT_NOT_APPLICABLE"
  git -C "$dir" ls-files --cached 2>/dev/null | grep -vE '(^|/)node_modules/' | grep -qE "$3" || exit "$EXIT_NOT_APPLICABLE"
  wired "$dir" "$name" && exit "$EXIT_DONE"
  echo "Nothing runs the $name code check, so $4 pass unnoticed."
  [ -z "${5:-}" ] || echo "$5"
  echo "Copy the kit's templates/project/lint/ to lint/ in the project (see its README.md)."
  echo "Adopt today's cases: node lint/code-checks.mjs $name . --update-baseline"
  echo "Commit the baseline file it writes."
  echo "Then add this command to CI and the commit hook: node lint/code-checks.mjs $name ."
  exit "$EXIT_MISSING"
}
