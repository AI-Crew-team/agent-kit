#!/usr/bin/env bash
# check-tests.sh: keep the test rule true in a git repo. Copy it into your project and call it from your check or
# from a commit-msg hook. It only reads: it never changes the repo.
#
# The rule it checks
#   1. A commit that adds, changes or deletes a test file needs the trailer `Stage: test`. The test author's
#      commits carry it; the builder's never do, so the builder cannot change tests.
#   2. A commit that deletes a test file, or leaves one with fewer lines than before, also needs a trailer
#      `Tests-removed: <reason>`, even with `Stage: test`.
#   3. A commit with `Stage: test` may change only test files. Any other file in it is a failure.
#   A revert that git made (its message has the line `This reverts commit <sha>.`) is exempt from all three, as
#   long as it changes only paths the reverted commit changed: `kit-bin/outcomes/revert` makes such commits.
#   A trailer is a `Key: value` line in the last paragraph of the message (read with `git interpret-trailers
#   --parse`). A `Stage: test` line higher up in the message does not count.
#
# Setting for your project
#   `test_paths` in the project adapter: an array of globs for your test files, matched against paths relative to
#   the repo root and anchored there. `**` matches any depth, `*` matches within one path segment, `?` one
#   character. Example: {"test_paths": ["tests/**", "**/*.test.ts", "src/*.spec.js"]}
#   The adapter is `$AGENT_KIT_PROJECT` when it names a file, else `agent-kit.json` at the git toplevel, else
#   `private/agent-kit.json` in the main folder (the one holding the git common dir). It may also hold `base`,
#   the ref the range check starts from, and `environments.dev.branch`. Needs `jq`.
#
# How to run it (with `bash`, inside the repo)
#   check-tests.sh [--base REF]
#       Checks every non-merge commit in `REF..HEAD`. REF is `--base`, else the adapter's `base`, else
#       `origin/<environments.dev.branch>` when that key is set, else `origin/main`. A repo with no `origin` remote
#       and no `refs/remotes/origin/*` ref has no origin to compare with: there REF is the local branch
#       (`<environments.dev.branch>` or `main`). Put this line in your project's check.
#       In CI (the variable `CI` is set), a REF that does not resolve (the dev branch is not fetched) falls back to the
#       merge-base of HEAD with `origin/main`, else to `HEAD~1`; outside CI it is a setup error.
#   check-tests.sh --commit-msg FILE
#       Checks the staged changes (`git diff --cached`) against the message in FILE. It looks at no commits and
#       ignores `--base`. It exits 0 at once while a merge is in progress (the merged commits were checked on
#       their own). It ignores the scissors line `# ------------------------ >8 ------------------------` and
#       everything below it (the diff `git commit -v` appends). Wire it as a hook: save `.git/hooks/commit-msg` (mode 755) as
#           #!/bin/sh
#           exec bash path/to/check-tests.sh --commit-msg "$1"
#       Hooks live in one clone only; the range form in your check covers everyone.
#
# Output and exit codes
#   0  nothing to report.
#   1  one line per offending commit, `<short sha> <reasons>`, even when a commit breaks several rules. The
#      commit-msg form prints one line that starts with `staged`.
#   2  usage or setup error, with a one-line reason: no `test_paths` (or no adapter), an unknown flag, a flag
#      without its value, a missing message FILE, a base ref that does not resolve, no `jq`, not a git repo.

readonly EXIT_FOUND=1
readonly EXIT_USAGE=2
readonly SHA_LENGTH=40
readonly FLAG_BASE="--base"
readonly FLAG_COMMIT_MSG="--commit-msg"
readonly FLAG_WITH_VALUE=2
readonly MODE_RANGE="range"
readonly MODE_MSG="msg"
readonly NEED_JQ="jq"
readonly ADAPTER_NAME="agent-kit.json"
readonly PRIVATE_DIR="private"
readonly REMOTE="origin"
readonly DEFAULT_BRANCH="main"
readonly MERGE_HEAD_REF="MERGE_HEAD"
readonly STATUS_DELETED="D"
readonly STAGED_LABEL="staged"
readonly SCISSORS='# ------------------------ >8 ------------------------'
readonly REVERTED_PATHS="reverted-paths"
readonly NAME_STATUS="name-status"
readonly NUMSTAT="numstat"

die() { echo "check-tests: $*" >&2; exit "$EXIT_USAGE"; }

base_flag="" msg_file="" mode="$MODE_RANGE"
while [ $# -gt 0 ]; do
  case "$1" in
    "$FLAG_BASE") [ $# -ge "$FLAG_WITH_VALUE" ] || die "--base needs a ref"; base_flag="$2"; shift "$FLAG_WITH_VALUE" ;;
    "$FLAG_COMMIT_MSG") [ $# -ge "$FLAG_WITH_VALUE" ] || die "--commit-msg needs a message file"; mode="$MODE_MSG"; msg_file="$2"; shift "$FLAG_WITH_VALUE" ;;
    *) die "unknown argument: $1 (use --base REF or --commit-msg FILE)" ;;
  esac
done

command -v "$NEED_JQ" >/dev/null 2>&1 || die "jq is needed to read test_paths from the adapter"
top="$(git rev-parse --show-toplevel 2>/dev/null)" || die "not inside a git repo"
[ "$mode" = "$MODE_RANGE" ] || [ -f "$msg_file" ] || die "message file not found: $msg_file"
[ "$mode" = "$MODE_RANGE" ] || ! git rev-parse -q --verify "$MERGE_HEAD_REF" >/dev/null 2>&1 || exit 0

adapter=""
if [ -n "${AGENT_KIT_PROJECT:-}" ] && [ -f "$AGENT_KIT_PROJECT" ]; then
  adapter="$AGENT_KIT_PROJECT"
elif [ -f "$top/$ADAPTER_NAME" ]; then
  adapter="$top/$ADAPTER_NAME"
else
  common="$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null)" || common=""
  [ -z "$common" ] || [ ! -f "$(dirname "$common")/$PRIVATE_DIR/$ADAPTER_NAME" ] || adapter="$(dirname "$common")/$PRIVATE_DIR/$ADAPTER_NAME"
fi
[ -n "$adapter" ] || die "no adapter (agent-kit.json) to read test_paths from"
globs="$(jq -r '.test_paths | if type == "array" then .[] else empty end' "$adapter" 2>/dev/null)" || globs=""
[ -n "$globs" ] || die "no test_paths (an array of globs) in $adapter"

# glob_to_regex GLOB: the glob as an anchored extended regular expression.
glob_to_regex() {
  declare -r GLOB_STAR='*' GLOB_SLASH='/'
  declare -r GLOBSTAR_LEN=2
  declare -r GLOBSTAR_SLASH_LEN=3
  local g="$1" out="" c i=0 n=${#1}
  while [ "$i" -lt "$n" ]; do
    c="${g:$i:1}"
    case "$c" in
      '*')
        if [ "${g:$((i + 1)):1}" = "$GLOB_STAR" ]; then
          if [ "${g:$((i + GLOBSTAR_LEN)):1}" = "$GLOB_SLASH" ]; then out="$out(.*/)?"; i=$((i + GLOBSTAR_SLASH_LEN)); else out="$out.*"; i=$((i + GLOBSTAR_LEN)); fi
          continue
        fi
        out="${out}[^/]*" ;;
      '?') out="${out}[^/]" ;;
      '.' | '[' | ']' | '(' | ')' | '{' | '}' | '+' | '^' | '$' | '|' | '\') out="$out\\$c" ;;
      *) out="$out$c" ;;
    esac
    i=$((i + 1))
  done
  printf '^%s$' "$out"
}

test_regex=""
while IFS= read -r g; do
  [ -n "$g" ] || continue
  r="$(glob_to_regex "$g")"
  test_regex="${test_regex:+$test_regex|}$r"
done <<EOF
$globs
EOF

is_test() { [[ "$1" =~ $test_regex ]]; }

# add_unique LIST_NAME ITEM: append ITEM to the ", "-joined list in the variable LIST_NAME unless it is there.
add_unique() {
  local cur="${!1}"
  case ", $cur, " in *", $2, "*) return 0 ;; esac
  printf -v "$1" '%s' "${cur:+$cur, }$2"
}

work="$(mktemp -d)" || die "cannot make a temp folder"
trap 'rm -rf "$work"' EXIT

# revert_exempt MESSAGE NAME_STATUS_FILE: 0 when the change is a revert git made (its message has the line
# `This reverts commit <full sha>.` (or `<full sha>, reversing` for a merge) of a commit in this repo) and every path it changes is a path that commit
# changed (a merge commit against its first parent). A revert undoes the tests with the code, so rules 1 to 3 do
# not apply to it; a change that reaches any other file is not exempt.
revert_exempt() {
  local rsha rec status="" path
  rsha="$(printf '%s\n' "$1" | sed -n 's/^This reverts commit \([0-9a-f]\{'"$SHA_LENGTH"'\}\)[.,].*$/\1/p' | head -n 1)"
  [ -n "$rsha" ] || return 1
  git rev-parse --verify -q "$rsha^{commit}" >/dev/null 2>&1 || return 1
  git diff-tree -r --root -m --first-parent --no-commit-id --no-renames --name-only -z "$rsha" 2>/dev/null | tr '\0' '\n' >"$work/$REVERTED_PATHS"
  while IFS= read -r -d '' rec; do
    if [ -z "$status" ]; then status="$rec"; continue; fi
    path="$rec"; status=""
    grep -Fxq -- "$path" "$work/$REVERTED_PATHS" || return 1
  done <"$2"
  return 0
}

# evaluate LABEL MESSAGE NAME_STATUS_FILE NUMSTAT_FILE: print one line starting with LABEL when the change breaks a
# rule. The files hold git's `--name-status -z` and `--numstat -z` output: paths NUL-separated, so one with a quote,
# a backslash, a tab or a newline arrives as it is on disk. Returns 1 then, else 0.
evaluate() {
  local label="$1" message="$2" name_status="$3" numstat="$4"
  local rec rest trailers stage_test=0 removed_trailer=0 tests="" others="" removed="" status path added gone reasons=""
  if revert_exempt "$message" "$name_status"; then return 0; fi
  trailers="$(printf '%s\n' "$message" | git stripspace --strip-comments | git interpret-trailers --parse 2>/dev/null)"
  printf '%s\n' "$trailers" | grep -Eiq '^stage:[[:space:]]*test[[:space:]]*$' && stage_test=1
  printf '%s\n' "$trailers" | grep -Eiq '^tests-removed:[[:space:]]*[^[:space:]]' && removed_trailer=1
  status=""
  while IFS= read -r -d '' rec; do
    if [ -z "$status" ]; then status="$rec"; continue; fi
    path="$rec"
    if is_test "$path"; then
      add_unique tests "$path"
      [ "${status:0:1}" != "$STATUS_DELETED" ] || add_unique removed "$path"
    else
      add_unique others "$path"
    fi
    status=""
  done <"$name_status"
  while IFS= read -r -d '' rec; do
    added="${rec%%$'\t'*}"; rest="${rec#*$'\t'}"
    gone="${rest%%$'\t'*}"; path="${rest#*$'\t'}"
    case "$added$gone" in '' | *[!0-9]*) continue ;; esac
    if is_test "$path" && [ "$gone" -gt "$added" ]; then add_unique removed "$path"; fi
  done <"$numstat"
  if [ -n "$tests" ] && [ "$stage_test" -eq 0 ]; then
    reasons="changes test files without a 'Stage: test' trailer ($tests)"
  fi
  if [ -n "$removed" ] && [ "$removed_trailer" -eq 0 ]; then
    reasons="${reasons:+$reasons; }removes tests without a 'Tests-removed: <reason>' trailer ($removed)"
  fi
  if [ "$stage_test" -eq 1 ] && [ -n "$others" ]; then
    reasons="${reasons:+$reasons; }'Stage: test' commit changes non-test files ($others)"
  fi
  [ -z "$reasons" ] && return 0
  printf '%s %s\n' "$label" "$reasons"
  return "$EXIT_FOUND"
}

rc=0
ns="$work/$NAME_STATUS" nu="$work/$NUMSTAT"
if [ "$mode" = "$MODE_MSG" ]; then
  git diff --cached --no-renames --name-status -z >"$ns"
  git diff --cached --no-renames --numstat -z >"$nu"
  evaluate "$STAGED_LABEL" "$(awk -v s="$SCISSORS" '$0 == s { exit } { print }' "$msg_file")" \
    "$ns" "$nu" || rc="$EXIT_FOUND"
else
  base="$base_flag"
  [ -n "$base" ] || base="$(jq -r '.base // empty' "$adapter" 2>/dev/null)" || base=""
  if [ -z "$base" ]; then
    dev="$(jq -r '.environments.dev.branch // empty' "$adapter" 2>/dev/null)" || dev=""
    prefix="$REMOTE/"
    if [ -z "$(git remote get-url "$REMOTE" 2>/dev/null)" ] && [ -z "$(git for-each-ref --count=1 "refs/remotes/$REMOTE/" 2>/dev/null)" ]; then
      prefix=
    fi
    base="$prefix${dev:-$DEFAULT_BRANCH}"
  fi
  if ! git rev-parse --verify -q "$base^{commit}" >/dev/null 2>&1 && [ -n "${CI:-}" ]; then
    # In CI the dev branch may not be fetched: use where this history leaves the target branch, else the commit before HEAD.
    fallback="$(git merge-base HEAD "$REMOTE/$DEFAULT_BRANCH" 2>/dev/null)" || fallback=""
    if [ -z "$fallback" ] || [ "$fallback" = "$(git rev-parse HEAD)" ]; then fallback="$(git rev-parse -q --verify "HEAD~1^{commit}" 2>/dev/null)" || fallback=""; fi
    [ -z "$fallback" ] || base="$fallback"
  fi
  git rev-parse --verify -q "$base^{commit}" >/dev/null 2>&1 || die "base ref does not resolve: $base"
  while IFS= read -r sha; do
    [ -n "$sha" ] || continue
    git diff-tree -r --root --no-commit-id --no-renames --name-status -z "$sha" >"$ns"
    git diff-tree -r --root --no-commit-id --no-renames --numstat -z "$sha" >"$nu"
    evaluate "$(git rev-parse --short "$sha")" "$(git log -1 --format=%B "$sha")" "$ns" "$nu" || rc="$EXIT_FOUND"
  done <<EOF
$(git rev-list --no-merges --reverse "$base..HEAD")
EOF
fi
exit "$rc"
