#!/usr/bin/env bash
# audit.sh: the existing-project audit of /scaffold. It reads manifests and file names only, two folder levels deep, and
# prints one line per finding. The rules are in references/adapt.md, "Audit"; the end-of-life data is references/eol.json.
# Usage: audit.sh scan DIR [--track technical|non-technical] | fix DIR --check CMD | layout DIR | --help
set -eu
readonly EXIT_OK=0
readonly EXIT_USAGE=2
readonly TAB=$'\t'
readonly FLAG_ARGS=2 PY_MAJOR=3
readonly SCAN_DEPTH=2
readonly TRACK_TECHNICAL=technical
readonly TRACK_NON_TECHNICAL=non-technical
readonly KIND_CRITICAL=critical
readonly KIND_IMPROVEMENT=improvement
readonly SIZE_SMALL=small
readonly SIZE_LARGE=large
readonly LEAKS_EXIT=7
readonly TRACKER_SIZE=M
readonly LANIFY_WRITE_SWITCH="AGENT_KIT_LANIFY_WRITE=1"
readonly NODE_LOCKFILES="pnpm-lock.yaml package-lock.json npm-shrinkwrap.json yarn.lock bun.lock bun.lockb"
readonly LINTER_PACKAGES="eslint oxlint @biomejs/biome"
readonly FORMATTER_PACKAGES="prettier oxfmt @biomejs/biome dprint"
readonly RUNNER_PACKAGES="vitest jest mocha ava @playwright/test"
readonly REPLACE_PACKAGE=eslint
readonly REPLACE_WITH=oxlint
readonly REPLACE_ID=replace-eslint
readonly REPLACE_TITLE="Replace ESLint with oxlint (the check failed after the swap)"
readonly PENDING_FILE="private/pending-items.txt"
readonly PM_NPM_NAME="npm" PM_PNPM_NAME="pnpm" NPM_LOCKFILE="package-lock.json"
readonly FIX_ADD_FORMAT_PNPM="pnpm add -D %s" FIX_ADD_FORMAT_NPM="npm install -D %s" FIX_LOCKFILE_GO="go mod tidy"
readonly TOOL_LINTER="oxlint" TOOL_FORMATTER="oxfmt" TOOL_RUNNER="vitest"
readonly NODE_MODULES_PATHSPECS=("node_modules" ":(glob)**/node_modules" ":(glob)**/node_modules/**")
readonly MSG_SKIPPED="skipped: $REPLACE_ID (no replace command)"
EOL_FILE="$(cd "$(dirname "$0")" && pwd)/../references/eol.json"
readonly EOL_FILE
readonly PRUNE_DIRS="node_modules .git vendor dist build"
readonly LAYOUT_PARTS="server web site clients contracts services"
readonly LAYOUT_ALLOWED="server web site clients contracts services packages docs scripts private node_modules"
readonly LAYOUT_SHAPE="domain, app and adapters folders"
readonly LAYOUT_SHAPE_DIRS="domain app adapters"

usage() {
  cat <<USAGE
usage: audit.sh scan DIR [--track $TRACK_TECHNICAL|$TRACK_NON_TECHNICAL] | fix DIR --check CMD | layout DIR
  scan DIR   read-only. One line per finding: KIND<TAB>ID<TAB>SIZE<TAB>TEXT. KIND is $KIND_CRITICAL or $KIND_IMPROVEMENT, SIZE is
             $SIZE_SMALL or $SIZE_LARGE. Exit $EXIT_OK with or without findings. The default track is $TRACK_TECHNICAL.
             critical: eol-runtime, vulnerable-dependency, secret-in-repo, no-lockfile, no-check
             improvement: no-linter, no-formatter, no-test-runner, $REPLACE_ID, migrate-framework
  fix DIR --check CMD
             applies the small fixes: $REPLACE_ID (it runs \$AGENT_KIT_AUDIT_REPLACE_CMD in DIR), and the house tools for
             no-linter (oxlint), no-formatter (oxfmt), no-test-runner (vitest) and no-lockfile (the package manager), each then CMD.
             CMD passes: "kept: ID" and the change is committed. CMD fails: the change is reverted, "reverted: ID (check failed)"
             and "item: TITLE", and the title goes to scripts/tracker.sh new $TRACKER_SIZE on stdin, or, with no tracker script or when it refuses, to
             $PENDING_FILE (kept out of git status). A dirty tree or no commit exits $EXIT_USAGE.
  layout DIR read-only, shallow: folder names only, never a source file. Prints "layout${TAB}ok", or one
             "layout${TAB}outside${TAB}FOLDER" per top-level folder outside $LAYOUT_ALLOWED, and
             "layout${TAB}shape${TAB}yes|no" when a server folder exists (yes: a server/internal module has $LAYOUT_SHAPE).
             A project with none of the part folders ($LAYOUT_PARTS) counts as flat and prints ok.
Environment: AGENT_KIT_AUDIT_VULN_CMD replaces the default vulnerability command (sh -c in DIR, non-zero exit is a finding).
Exit $EXIT_USAGE and a message on stderr for a missing DIR, a DIR that is no git repository or a bad flag.
Data: references/eol.json.
USAGE
}
refuse() { printf 'audit.sh: %s\n' "$1" >&2; exit "$EXIT_USAGE"; }

# Files of DIR two levels deep, relative names, one per line (no node_modules, .git, vendor, dist, build).
list_files() {
  local d="$1" args=() p
  for p in $PRUNE_DIRS; do args+=(-name "$p" -o); done
  unset 'args[${#args[@]}-1]'
  find "$d" -maxdepth "$SCAN_DEPTH" \( "${args[@]}" \) -prune -o -type f -print | sed "s#^$d/##"
}
has_name() { grep -qE "(^|/)($1)\$" <<<"$files"; }   # has_name ERE: a file name matches
first_int() { grep -oE '[0-9]+' <<<"$1" | head -1; }   # the first whole number in a text
in_list() { jq -e --arg k "$1" --argjson n "$2" '.[$k] | index($n) != null' "$EOL_FILE" >/dev/null 2>&1; }

# Every package.json of the scan, one path per line.
package_files() { grep -E '(^|/)package\.json$' <<<"$files" || true; }
# dep_names: the names in dependencies and devDependencies of every package.json.
dep_names() {
  local f
  while IFS= read -r f; do
    [ -n "$f" ] && jq -r '((.dependencies // {}) + (.devDependencies // {})) | keys[]' "$dir/$f" 2>/dev/null
  done <<<"$(package_files)"
}
has_dep_of() { local w n; for w in $1; do for n in $deps; do [ "$n" = "$w" ] && return 0; done; done; return 1; }
has_script() {   # has_script NAME: some package.json defines the script
  local f
  while IFS= read -r f; do
    [ -n "$f" ] && jq -e -s --arg s "$1" 'length == 1 and .[0].scripts[$s]' "$dir/$f" >/dev/null 2>&1 && return 0
  done <<<"$(package_files)"
  return 1
}

# emit KIND ID SIZE TECHNICAL_TEXT PLAIN_TEXT
emit() {
  local text="$4"
  [ "$track" = "$TRACK_NON_TECHNICAL" ] && text="$5"
  printf '%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "$text"
}

check_runtime() {
  local v n f hit=0
  while IFS= read -r f; do   # Node: .nvmrc, .node-version, engines.node
    [ -n "$f" ] || continue
    v="$(head -1 "$dir/$f" 2>/dev/null || true)"; n="$(first_int "$v")"
    [ -n "$n" ] && in_list node "$n" && hit=1
  done <<<"$(grep -E '(^|/)(\.nvmrc|\.node-version)$' <<<"$files" || true)"
  while IFS= read -r f; do
    [ -n "$f" ] || continue
    v="$(jq -r '.engines.node // empty' "$dir/$f" 2>/dev/null || true)"; n="$(first_int "$v")"
    [ -n "$n" ] && in_list node "$n" && hit=1
  done <<<"$(package_files)"
  while IFS= read -r f; do   # Go: the go line of go.mod
    [ -n "$f" ] || continue
    v="$(sed -n 's/^go 1\.\([0-9][0-9]*\).*/\1/p' "$dir/$f" | head -1)"
    [ -n "$v" ] && in_list go "$v" && hit=1
  done <<<"$(grep -E '(^|/)go\.mod$' <<<"$files" || true)"
  while IFS= read -r f; do   # Python: .python-version, requires-python
    [ -n "$f" ] || continue
    v="$(head -1 "$dir/$f" 2>/dev/null || true)"; n="$(sed -n "s/^[^0-9]*${PY_MAJOR}\.\([0-9][0-9]*\).*/\1/p" <<<"$v")"
    [ -n "$n" ] && in_list python "$n" && hit=1
  done <<<"$(grep -E '(^|/)\.python-version$' <<<"$files" || true)"
  while IFS= read -r f; do
    [ -n "$f" ] || continue
    v="$(grep -m1 'requires-python' "$dir/$f" 2>/dev/null || true)"; n="$(sed -n "s/.*${PY_MAJOR}\.\([0-9][0-9]*\).*/\1/p" <<<"$v")"
    [ -n "$n" ] && in_list python "$n" && hit=1
  done <<<"$(grep -E '(^|/)pyproject\.toml$' <<<"$files" || true)"
  [ "$hit" -eq 0 ] || emit "$KIND_CRITICAL" eol-runtime "$SIZE_LARGE" \
    "The runtime version this project pins is past end of support (see references/eol.json, checked $(jq -r .checked "$EOL_FILE"))." \
    "The programming platform this project runs on is past the end of its support, so it no longer gets security fixes."
}

default_vuln_cmd() {   # the command for the manifest found, or nothing
  if has_name 'pnpm-lock\.yaml'; then echo "pnpm audit --audit-level high"
  elif has_name 'package-lock\.json'; then echo "npm audit --audit-level=high"
  elif has_name 'go\.mod'; then echo "govulncheck ./..."
  fi
}
check_vulnerable() {
  local cmd rc=0
  if [ -n "${AGENT_KIT_AUDIT_VULN_CMD+set}" ]; then cmd="$AGENT_KIT_AUDIT_VULN_CMD"
  else
    cmd="$(default_vuln_cmd)"
    # a missing tool is not a finding, and one that does not answer its version call is missing
    [ -z "$cmd" ] || (cd "$dir" && "${cmd%% *}" --version) >/dev/null 2>&1 || cmd=""
  fi
  [ -n "$cmd" ] || return 0
  (cd "$dir" && sh -c "$cmd") >/dev/null 2>&1 || rc=$?
  [ "$rc" -eq 0 ] || emit "$KIND_CRITICAL" vulnerable-dependency "$SIZE_LARGE" \
    "A dependency has a known vulnerability of high severity ($cmd exits $rc)." \
    "A part this project is built from has a known security hole that others can use."
}

# The gitleaks the kit would run, where this skill sits in the kit (skills/ and bin/ side by side); else the one on PATH.
audit_gitleaks() {
  local lib
  lib="$(cd -P "$(dirname "$0")" && pwd -P)/../../../bin/lib.sh"
  # shellcheck source=/dev/null
  if [ -f "$lib" ]; then (. "$lib"; gitleaks_program); else type -P gitleaks; fi
}

check_secret() {
  local program
  program="$(audit_gitleaks)" || return 0   # a missing tool is not a finding
  local rc_tree=0 rc_hist=0 tree=(dir "$dir") hist=(git "$dir")
  # gitleaks before 8.19 (Debian ships 8.16) has no `dir` and `git` commands: `detect` does both there.
  "$program" dir --help >/dev/null 2>&1 || { tree=(detect --no-git --source "$dir"); hist=(detect --source "$dir"); }
  "$program" "${tree[@]}" --no-banner --redact --exit-code "$LEAKS_EXIT" >/dev/null 2>&1 || rc_tree=$?
  "$program" "${hist[@]}" --no-banner --redact --exit-code "$LEAKS_EXIT" >/dev/null 2>&1 || rc_hist=$?
  if [ "$rc_tree" -eq "$LEAKS_EXIT" ] || [ "$rc_hist" -eq "$LEAKS_EXIT" ]; then
    emit "$KIND_CRITICAL" secret-in-repo "$SIZE_LARGE" \
      "gitleaks finds a secret in the working tree or the history. Rotate it first, then remove it; the value is not printed here." \
      "A password or key is stored inside the project files. It must be replaced with a new one, because anyone with the files can read it."
  fi
}

check_lockfile() {
  local f lock=0 miss=0
  if [ -n "$(package_files)" ]; then
    for f in $NODE_LOCKFILES; do has_name "$f" && lock=1; done
    [ "$lock" -eq 1 ] || miss=1
  fi
  if has_name 'go\.mod' && ! has_name 'go\.sum'; then
    while IFS= read -r f; do
      [ -n "$f" ] && grep -qE '^[[:space:]]*require\b|^require ' "$dir/$f" && miss=1
    done <<<"$(grep -E '(^|/)go\.mod$' <<<"$files")"
  fi
  [ "$miss" -eq 0 ] || emit "$KIND_CRITICAL" no-lockfile "$SIZE_SMALL" \
    "No lockfile is committed, so installs are not reproducible. Generate one with the package manager and commit it." \
    "The exact versions of the parts this project uses are not written down, so a new install can break without warning."
}

check_check() {
  local has_manifest=0 found=0
  [ -n "$(package_files)" ] && has_manifest=1
  grep -qE '(^|/)(go\.mod|pyproject\.toml|requirements\.txt|setup\.py|Cargo\.toml)$' <<<"$files" && has_manifest=1
  [ "$has_manifest" -eq 1 ] || return 0
  has_script test && found=1
  has_dep_of "$RUNNER_PACKAGES" && found=1
  grep -qE '(\.(test|spec)\.[A-Za-z]+$|_test\.(go|py)$|(^|/)test_[^/]*\.py$|(^|/)(tests?|__tests__|spec)/)' <<<"$files" && found=1
  [ "$found" -eq 1 ] || emit "$KIND_CRITICAL" no-check "$SIZE_SMALL" \
    "No automated check: no test script, test runner, test file or tests folder." \
    "Nothing in this project tests itself, so a change can break it and nobody notices."
}

check_improvements() {
  [ -n "$(package_files)" ] || return 0
  has_dep_of "$LINTER_PACKAGES" || emit "$KIND_IMPROVEMENT" no-linter "$SIZE_SMALL" \
    "No linter in the dependencies; add oxlint." "No tool reads the code for common mistakes; one can be added."
  has_dep_of "$FORMATTER_PACKAGES" || emit "$KIND_IMPROVEMENT" no-formatter "$SIZE_SMALL" \
    "No formatter in the dependencies; add oxfmt or prettier." "Nothing keeps the code's layout the same everywhere; a tool can do it."
  if ! has_script test && ! has_dep_of "$RUNNER_PACKAGES"; then
    emit "$KIND_IMPROVEMENT" no-test-runner "$SIZE_SMALL" \
      "No test runner in the dependencies and no test script; add vitest." "There is no tool to run tests; one can be added."
  fi
  if has_dep_of "$REPLACE_PACKAGE" && ! has_dep_of "$REPLACE_WITH"; then
    emit "$KIND_IMPROVEMENT" "$REPLACE_ID" "$SIZE_SMALL" \
      "ESLint can be replaced with oxlint, the house linter; it counts as small only when the project's check passes after the swap." \
      "The tool that reads the code for mistakes can be swapped for a faster one; it is kept only if the project's checks still pass."
  fi
  local name major cur f v
  while IFS="$TAB" read -r name cur; do
    [ -n "$name" ] || continue
    while IFS= read -r f; do
      [ -n "$f" ] || continue
      v="$(jq -r --arg n "$name" '((.dependencies // {}) + (.devDependencies // {}))[$n] // empty' "$dir/$f" 2>/dev/null || true)"
      major="$(first_int "$v")"
      if [ -n "$major" ] && [ "$major" -lt "$cur" ]; then
        emit "$KIND_IMPROVEMENT" migrate-framework "$SIZE_LARGE" \
          "$name is at major $major; the current major is $cur. Plan the migration as its own item." \
          "The main framework this project is built on is several versions behind. Moving to the current one is a larger piece of work."
        return 0
      fi
    done <<<"$(package_files)"
  done <<<"$(jq -r '.framework_majors | to_entries[] | [.key, .value] | @tsv' "$EOL_FILE")"
}

need_repo() {   # need_repo DIR: set dir (absolute) or refuse
  [ -n "${1:-}" ] || refuse "missing DIR"
  [ -d "$1" ] || refuse "no such folder: $1"
  dir="$(cd "$1" && pwd -P)"
  git -C "$dir" rev-parse --git-dir >/dev/null 2>&1 || refuse "not a git repository: $dir"
}

scan() {
  local d="${1:-}"; shift || true
  track="$TRACK_TECHNICAL"
  while [ "$#" -gt 0 ]; do
    case "$1" in
      --track) [ "$#" -ge "$FLAG_ARGS" ] || refuse "--track needs a value"; track="$2"; shift "$FLAG_ARGS" ;;
      *) refuse "unknown flag: $1" ;;
    esac
  done
  case "$track" in "$TRACK_TECHNICAL"|"$TRACK_NON_TECHNICAL") ;; *) refuse "bad track: $track" ;; esac
  need_repo "$d"
  files="$(list_files "$dir")"
  deps="$(dep_names | sort -u | tr '\n' ' ')"
  check_runtime; check_vulnerable; check_secret; check_lockfile; check_check
  check_improvements
}

# file_item TITLE: hand the title to the project's scripts/tracker.sh, with the write switch the Lanify adapter asks for (other
# adapters ignore it). With no script, or when it refuses, keep the title in the pending file for adapt to file later. The
# pending file lives in private/, which .git/info/exclude keeps out of git status.
file_item() {
  local title="$1" tr ex
  for tr in scripts/tracker.sh private/scripts/tracker.sh; do
    if [ -f "$dir/$tr" ]; then
      if (cd "$dir" && printf '%s\n' "$title" | env "$LANIFY_WRITE_SWITCH" bash "$tr" new "$TRACKER_SIZE") >&2; then return 0; fi
      printf 'audit.sh: the tracker did not take the item; it is kept in %s\n' "$PENDING_FILE" >&2
      break
    fi
  done
  mkdir -p "$dir/$(dirname "$PENDING_FILE")"
  printf '%s\n' "$title" >>"$dir/$PENDING_FILE"
  ex="$(cd "$dir" && git rev-parse --path-format=absolute --git-path info/exclude)"
  mkdir -p "$(dirname "$ex")"; touch "$ex"
  grep -qxF "$(dirname "$PENDING_FILE")/" "$ex" || printf '%s/\n' "$(dirname "$PENDING_FILE")" >>"$ex"
}

# apply_fix ID COMMIT_SUBJECT TITLE CMD: run the fix command, then the project's check. A pass is committed; a failure puts the
# tree back to HEAD and files TITLE as an item.
apply_fix() {
  local id="$1" subject="$2" title="$3" cmd="$4"
  if (cd "$dir" && sh -c "$cmd") >/dev/null 2>&1 && (cd "$dir" && sh -c "$check_cmd") >/dev/null 2>&1; then
    # An exclude pathspec makes git exit 1 when node_modules is gitignored, so stage everything and put node_modules back to HEAD.
    git -C "$dir" add -A -- .
    git -C "$dir" reset -q -- "${NODE_MODULES_PATHSPECS[@]}"
    git -C "$dir" commit -q -m "$subject" >/dev/null
    echo "kept: $id"; return 0
  fi
  git -C "$dir" restore --source=HEAD --staged --worktree -- .
  git -C "$dir" clean -fdq
  echo "reverted: $id (check failed)"
  echo "item: $title"
  file_item "$title"
}

# project_pm: npm when the repository has package-lock.json or its package.json says packageManager npm, else pnpm
project_pm() {
  if [ -f "$dir/$NPM_LOCKFILE" ] || jq -e -s 'length == 1 and (.[0].packageManager // "" | startswith("npm@"))' "$dir/package.json" >/dev/null 2>&1; then
    echo "$PM_NPM_NAME"
  else
    echo "$PM_PNPM_NAME"
  fi
}
# add_cmd TOOL: the command that adds TOOL as a dev dependency with the project's package manager
add_cmd() {
  if [ "$(project_pm)" = "$PM_NPM_NAME" ]; then printf "$FIX_ADD_FORMAT_NPM" "$1"; else printf "$FIX_ADD_FORMAT_PNPM" "$1"; fi
}
# fix_for ID: the fix command of a small finding (house tools: oxlint, oxfmt, vitest, the lockfile through the package manager)
fix_for() {
  case "$1" in
    no-linter) apply_fix "$1" "chore(deps): add oxlint" "Add oxlint (the check failed after adding it)" "$(add_cmd "$TOOL_LINTER")" ;;
    no-formatter) apply_fix "$1" "chore(deps): add oxfmt" "Add oxfmt (the check failed after adding it)" "$(add_cmd "$TOOL_FORMATTER")" ;;
    no-test-runner) apply_fix "$1" "chore(deps): add vitest" "Add vitest (the check failed after adding it)" "$(add_cmd "$TOOL_RUNNER")" ;;
    no-lockfile)
      if [ -n "$(package_files)" ]; then
        apply_fix "$1" "chore(deps): add the lockfile" "Add a lockfile (the check failed after generating it)" "$(project_pm) install"
      else
        apply_fix "$1" "chore(deps): add go.sum" "Add go.sum (the check failed after generating it)" "$FIX_LOCKFILE_GO"
      fi ;;
  esac
}

fix() {
  local d="${1:-}" check_cmd="" dirty small id
  shift || true
  while [ "$#" -gt 0 ]; do
    case "$1" in
      --check) [ "$#" -ge "$FLAG_ARGS" ] || refuse "--check needs a command"; check_cmd="$2"; shift "$FLAG_ARGS" ;;
      *) refuse "unknown flag: $1" ;;
    esac
  done
  need_repo "$d"
  [ -n "$check_cmd" ] || refuse "fix needs --check CMD"
  git -C "$dir" rev-parse --verify -q HEAD >/dev/null || refuse "the repository has no commit"
  dirty="$(git -C "$dir" status --porcelain)"
  [ -z "$dirty" ] || refuse "uncommitted changes, commit or stash them first: $dirty"
  track="$TRACK_TECHNICAL"; files="$(list_files "$dir")"; deps="$(dep_names | sort -u | tr '\n' ' ')"
  # The small findings come from the scan's own rules, read before any fix changes the tree.
  small="$( { check_lockfile; check_improvements; } | awk -F"$TAB" -v s="$SIZE_SMALL" '$3 == s { print $2 }')"
  for id in $small; do
    case "$id" in
      "$REPLACE_ID") fix_replace ;;
      no-linter|no-formatter|no-test-runner|no-lockfile) fix_for "$id" ;;
    esac
  done
}

fix_replace() {
  if [ -z "${AGENT_KIT_AUDIT_REPLACE_CMD:-}" ]; then echo "$MSG_SKIPPED"; return 0; fi
  apply_fix "$REPLACE_ID" "chore(deps): replace eslint with oxlint" "$REPLACE_TITLE" "$AGENT_KIT_AUDIT_REPLACE_CMD"
}

layout() {
  need_repo "${1:-}"
  local d n part=0 out="" shape=""
  shopt -s nullglob
  for part_name in $LAYOUT_PARTS; do [ -d "$dir/$part_name" ] && part=1; done
  if [ "$part" -eq 1 ]; then
    for d in "$dir"/*/; do
      n="$(basename "$d")"
      case " $LAYOUT_ALLOWED " in *" $n "*) ;; *) out="${out}layout${TAB}outside${TAB}${n}"$'\n' ;; esac
    done
  fi
  [ -n "$out" ] && printf '%s' "$out" || printf 'layout%sok\n' "$TAB"
  if [ -d "$dir/server" ]; then
    shape=no
    local m s all
    for m in "$dir"/server/internal/*/; do
      all=1
      for s in $LAYOUT_SHAPE_DIRS; do [ -d "$m$s" ] || all=0; done
      [ "$all" -eq 0 ] || shape=yes
    done
    printf 'layout%sshape%s%s\n' "$TAB" "$TAB" "$shape"
  fi
}

case "${1:-}" in
  --help|-h) usage; exit "$EXIT_OK" ;;
  scan) shift; scan "$@" ;;
  fix) shift; fix "$@" ;;
  layout) shift; layout "$@" ;;
  *) usage >&2; exit "$EXIT_USAGE" ;;
esac
