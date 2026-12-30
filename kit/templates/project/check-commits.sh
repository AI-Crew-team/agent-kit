#!/usr/bin/env bash
# check-commits.sh: refuse a commit message that is not Conventional Commits 1.0.0
# (https://www.conventionalcommits.org/en/v1.0.0/). It only reads: it never changes the repo. It needs bash and git;
# jq only when the repo has an adapter (agent-kit.json). The kit's commit-msg hook runs it (kit-bin/checks/commit-hooks), and
# catch-up runs its range form before every landing.
#
# The rule it checks, on each message
#   1. The header is `type(scope)!: description`: a type from the list below in lowercase, an optional scope in
#      parentheses, an optional `!` for a breaking change, then a colon, one space and the description.
#      Types: build, chore, ci, docs, feat, fix, perf, refactor, revert, style, test.
#   2. A scope is lowercase letters, digits, `.`, `_`, `/` and `-`, starting with a letter or digit. When the adapter
#      has `commit_scopes` (an array of strings), the scope must be one of them.
#   3. The header has at most 100 characters, and the description does not end with a period.
#   4. A second line, when there is one, is blank.
#   5. A breaking-change footer is written `BREAKING-CHANGE: <text>`. The spec also allows `BREAKING CHANGE:`, but git
#      does not read a token with a space as a trailer, and then loses every trailer in that paragraph (`Stage: test`,
#      `Refs:`) that the kit's tools read. Any other spelling or case of the token is refused too.
#   6. A commit whose trailers hold `Stage: test` has the type `test`.
#   A revert git made (header `Revert "..."` and the line `This reverts commit <full sha>.`, or `<full sha>, reversing`
#   for a merge) is exempt. Merge commits are skipped. Lines starting with `#` and everything from the scissors line
#   (`# ------------------------ >8 ------------------------`) down are not part of the message, as git strips them.
#
# Settings, from the adapter when there is one
#   `commit_scopes`  the allowed scopes. Absent: any scope that matches rule 2.
#   `commits_since`  an ISO 8601 time. The range form skips commits whose committer time is older, so history from
#                    before the project took up the rule is never checked. catch-up runs the range form only when the
#                    key is set.
#   `base`, `environments.dev.branch`  where the range starts, as below.
#   The adapter is `$AGENT_KIT_PROJECT` when it names a file, else `agent-kit.json` at the git toplevel, else
#   `private/agent-kit.json` in the main folder (the one holding the git common dir). No adapter: no scope list and no
#   time limit.
#
# How to run it (with `bash`, inside the repo)
#   check-commits.sh --commit-msg FILE
#       Checks the message in FILE. Exits 0 at once while a merge is in progress.
#   check-commits.sh [--base REF] [--since TIME]
#       Checks every non-merge commit in `REF..HEAD`. `--since` beats the adapter's `commits_since`. REF is `--base`, else the adapter's `base`, else
#       `origin/<environments.dev.branch>` when that key is set, else `origin/main`. A repo with no `origin` remote and no
#       `refs/remotes/origin/*` ref uses the local branch (`<environments.dev.branch>` or `main`).
#
# Output and exit codes
#   0  nothing to report.
#   1  one line per refused message, `<short sha> <reasons>` (`message` in the --commit-msg form), then on stderr one line
#      with the format and the link to the spec.
#   2  usage or setup error, with a one-line reason: an unknown flag, a flag without its value, a missing FILE, a base ref
#      that does not resolve, an adapter jq cannot read, a `commit_scopes` that is not an array of strings, a
#      `commits_since` that is not an ISO 8601 time, no jq when there is an adapter, not a git repo.

readonly EXIT_FOUND=1
readonly EXIT_USAGE=2
readonly SHA_LENGTH=40
readonly MAX_HEADER=100
readonly FLAG_BASE="--base"
readonly FLAG_COMMIT_MSG="--commit-msg"
readonly FLAG_SINCE="--since"
readonly FLAG_WITH_VALUE=2
readonly MODE_RANGE="range"
readonly MODE_MSG="msg"
readonly NEED_JQ="jq"
readonly ADAPTER_NAME="agent-kit.json"
readonly PRIVATE_DIR="private"
readonly REMOTE="origin"
readonly DEFAULT_BRANCH="main"
readonly MERGE_HEAD_REF="MERGE_HEAD"
readonly MSG_LABEL="message"
readonly SCISSORS='# ------------------------ >8 ------------------------'
readonly TYPES="build chore ci docs feat fix perf refactor revert style test"
readonly TEST_TYPE="test"
readonly BREAKING_TOKEN="BREAKING-CHANGE: "
readonly HEADER_RE='^([A-Za-z]+)(\(([^()]*)\))?(!)?: (.*)$'
readonly SCOPE_RE='^[a-z0-9][a-z0-9._/-]*$'
readonly BREAKING_RE='^[Bb][Rr][Ee][Aa][Kk][Ii][Nn][Gg][ _-][Cc][Hh][Aa][Nn][Gg][Ee]( #|:)'
readonly STAGE_TEST_RE='^stage:[[:space:]]*test[[:space:]]*$'
readonly ISO_TIME_RE='^[0-9]{4}-[0-9]{2}-[0-9]{2}([T ][0-9]{2}:[0-9]{2}(:[0-9]{2})?(Z|[+-][0-9]{2}:?[0-9]{2})?)?$'
readonly RE_TYPE=1
readonly RE_SCOPE_PART=2
readonly RE_SCOPE=3
readonly RE_DESCRIPTION=5
readonly SPEC_URL="https://www.conventionalcommits.org/en/v1.0.0/"

die() { echo "check-commits: $*" >&2; exit "$EXIT_USAGE"; }

base_flag="" since_flag="" msg_file="" mode="$MODE_RANGE"
while [ $# -gt 0 ]; do
  case "$1" in
    "$FLAG_BASE") [ $# -ge "$FLAG_WITH_VALUE" ] || die "--base needs a ref"; base_flag="$2"; shift "$FLAG_WITH_VALUE" ;;
    "$FLAG_SINCE") [ $# -ge "$FLAG_WITH_VALUE" ] || die "--since needs a time"; since_flag="$2"; shift "$FLAG_WITH_VALUE" ;;
    "$FLAG_COMMIT_MSG") [ $# -ge "$FLAG_WITH_VALUE" ] || die "--commit-msg needs a message file"; mode="$MODE_MSG"; msg_file="$2"; shift "$FLAG_WITH_VALUE" ;;
    *) die "unknown argument: $1 (use --base REF, --since TIME or --commit-msg FILE)" ;;
  esac
done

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

scopes="" since="" base_key="" dev=""
if [ -n "$adapter" ]; then
  command -v "$NEED_JQ" >/dev/null 2>&1 || die "jq is needed to read $adapter"
  jq -e -s 'length == 1 and .[0]' "$adapter" >/dev/null 2>&1 || die "jq cannot read $adapter"
  jq -e '(.commit_scopes // []) | type == "array" and all(type == "string")' "$adapter" >/dev/null 2>&1 \
    || die "commit_scopes in $adapter must be an array of strings"
  scopes="$(jq -r '.commit_scopes // [] | .[]' "$adapter")"
  since="$(jq -r '.commits_since // empty' "$adapter")"
  base_key="$(jq -r '.base // empty' "$adapter")"
  dev="$(jq -r '.environments.dev.branch // empty' "$adapter")"
fi
[ -z "$since_flag" ] || since="$since_flag"
if [ -n "$since" ] && ! [[ $since =~ $ISO_TIME_RE ]]; then
  die "commits_since '$since' (--since or ${adapter:-the adapter}) is not an ISO 8601 time such as 2026-12-17T10:00:00Z"
fi

is_type() { case " $TYPES " in *" $1 "*) return 0 ;; esac; return 1; }
scope_allowed() {
  [ -n "$scopes" ] || return 0
  printf '%s\n' "$scopes" | grep -Fxq -- "$1"
}

# is_git_revert MESSAGE: 0 when git wrote this revert (its header and its `This reverts commit <full sha>` line).
is_git_revert() {
  local header="${1%%$'\n'*}"
  case "$header" in 'Revert "'*) ;; *) return 1 ;; esac
  printf '%s\n' "$1" | grep -Eq "^This reverts commit [0-9a-f]{$SHA_LENGTH}[.,]"
}

# evaluate LABEL MESSAGE: print one line starting with LABEL when MESSAGE breaks a rule. Returns 1 then, else 0.
evaluate() {
  local label="$1" message="$2" header second type scope description reasons="" line trailers
  if is_git_revert "$message"; then return 0; fi
  header="${message%%$'\n'*}"
  if [ -z "$header" ]; then
    printf '%s %s\n' "$label" "the message is empty"
    return "$EXIT_FOUND"
  fi
  if [[ $header =~ $HEADER_RE ]]; then
    type="${BASH_REMATCH[$RE_TYPE]}"
    scope="${BASH_REMATCH[$RE_SCOPE]}"
    description="${BASH_REMATCH[$RE_DESCRIPTION]}"
    if ! is_type "$type"; then
      if is_type "$(printf '%s' "$type" | tr '[:upper:]' '[:lower:]')"; then
        reasons="type '$type' must be lowercase"
      else
        reasons="type '$type' is not one of: $TYPES"
      fi
    fi
    if [ -n "${BASH_REMATCH[$RE_SCOPE_PART]}" ]; then
      if ! [[ $scope =~ $SCOPE_RE ]]; then
        reasons="${reasons:+$reasons; }scope '$scope' must be lowercase letters, digits, '.', '_', '/' or '-'"
      elif ! scope_allowed "$scope"; then
        reasons="${reasons:+$reasons; }scope '$scope' is not in commit_scopes: $(printf '%s' "$scopes" | tr '\n' ' ')"
      fi
    fi
    case "$description" in
      '') reasons="${reasons:+$reasons; }the description after ': ' is empty" ;;
      ' '*) reasons="${reasons:+$reasons; }one space after the colon, not more" ;;
      *.) reasons="${reasons:+$reasons; }the description ends with a period" ;;
    esac
  else
    type=""
    reasons="the header is not 'type(scope)!: description'"
  fi
  if [ "${#header}" -gt "$MAX_HEADER" ]; then
    reasons="${reasons:+$reasons; }the header has ${#header} characters, more than $MAX_HEADER"
  fi
  case "$message" in
    *$'\n'*) second="${message#*$'\n'}"; second="${second%%$'\n'*}"
      [ -z "$second" ] || reasons="${reasons:+$reasons; }the second line must be blank" ;;
  esac
  while IFS= read -r line; do
    if [[ $line =~ $BREAKING_RE ]]; then
      case "$line" in
        "$BREAKING_TOKEN"*) ;;
        *) reasons="${reasons:+$reasons; }write the breaking-change footer as 'BREAKING-CHANGE: <text>' (git reads no trailer with a space in its token), or put '!' before the colon in the header"; break ;;
      esac
    fi
  done <<EOF
${message#*$'\n'}
EOF
  trailers="$(printf '%s\n' "$message" | git interpret-trailers --parse 2>/dev/null)"
  if [ -n "$type" ] && [ "$type" != "$TEST_TYPE" ] && printf '%s\n' "$trailers" | grep -Eiq "$STAGE_TEST_RE"; then
    reasons="${reasons:+$reasons; }a commit with 'Stage: test' has the type 'test'"
  fi
  [ -z "$reasons" ] && return 0
  printf '%s %s\n' "$label" "$reasons"
  return "$EXIT_FOUND"
}

# clean_message: the message as git stores it: up to the scissors line, without comment lines, trailing blanks trimmed.
clean_message() { awk -v s="$SCISSORS" '$0 == s { exit } { print }' | git stripspace --strip-comments; }

rc=0
if [ "$mode" = "$MODE_MSG" ]; then
  evaluate "$MSG_LABEL" "$(clean_message <"$msg_file")" || rc="$EXIT_FOUND"
else
  base="$base_flag"
  [ -n "$base" ] || base="$base_key"
  if [ -z "$base" ]; then
    prefix="$REMOTE/"
    if [ -z "$(git remote get-url "$REMOTE" 2>/dev/null)" ] && [ -z "$(git for-each-ref --count=1 "refs/remotes/$REMOTE/" 2>/dev/null)" ]; then
      prefix=
    fi
    base="$prefix${dev:-$DEFAULT_BRANCH}"
  fi
  git rev-parse --verify -q "$base^{commit}" >/dev/null 2>&1 || die "base ref does not resolve: $base"
  since_args=()
  [ -z "$since" ] || since_args=("--since-as-filter=$since")
  while IFS= read -r sha; do
    [ -n "$sha" ] || continue
    evaluate "$(git rev-parse --short "$sha")" "$(git log -1 --format=%B "$sha" | clean_message)" || rc="$EXIT_FOUND"
  done <<EOF
$(git rev-list --no-merges --reverse ${since_args[@]+"${since_args[@]}"} "$base..HEAD")
EOF
fi
if [ "$rc" -ne 0 ]; then
  echo "check-commits: write 'type(scope)!: description' with a type from: $TYPES. Spec: $SPEC_URL" >&2
fi
exit "$rc"
