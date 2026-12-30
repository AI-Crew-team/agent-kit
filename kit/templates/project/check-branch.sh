#!/usr/bin/env bash
# check-branch.sh: refuse a branch name that does not follow the kit's branch rule. It only reads: it never changes the
# repo. It needs bash and git; jq only when the repo has an adapter (agent-kit.json). The kit's pre-push hook runs it
# (kit-bin/checks/commit-hooks), so a badly named branch never reaches the remote.
#
# The rule: `<type>/<id>-<slug>`, or `<type>/<slug>` when the adapter has no `tracker` key (a repo with no agent-kit.json).
#   type  the Conventional Commits type of the work: build, chore, ci, docs, feat, fix, perf, refactor, revert, style,
#         test, the list the commit messages use (check-commits.sh).
#   id    the item or issue id as the tracker writes it: digits (`123`), a key in capitals (`ENG-42`, `PROJ-7`; some
#         trackers link a key only in capitals), or a local slice id (`12.1`).
#   slug  lowercase letters and digits in words joined by single hyphens (`login-page`).
#   Examples: feat/123-login-page, fix/ENG-42-retry-sync, feat/12.1-empty-state, and chore/bump-deps in a repo with no agent-kit.json.
#   When the adapter has a `tracker` key, the id is required.
#   Never checked: main, master, develop, dev, the branches named in the adapter's `environments`, release/<version>
#   (`release/1.2.0`, `release/v1.2`), and the bot branches dependabot/* and renovate/*.
#
# How to run it (with `bash`, inside the repo)
#   check-branch.sh NAME...
#       Checks each NAME.
#   check-branch.sh --pre-push
#       Reads git's pre-push input on stdin (`<local ref> <local sha> <remote ref> <remote sha>` per line) and checks
#       each branch that the push creates on the remote. A branch the remote already has, a deletion and a tag are not
#       checked, so branches pushed before the rule keep working.
#   The adapter is `$AGENT_KIT_PROJECT` when it names a file, else `agent-kit.json` at the git toplevel, else
#   `private/agent-kit.json` in the main folder (the one holding the git common dir).
#
# Output and exit codes
#   0  nothing to report.
#   1  one line per refused name, `branch '<name>': <reason>`, then on stderr one line with the format.
#   2  usage or setup error, with a one-line reason: no name, an unknown flag, an adapter jq cannot read, no jq when
#      there is an adapter, not a git repo.

readonly EXIT_FOUND=1
readonly EXIT_USAGE=2
readonly FLAG_PRE_PUSH="--pre-push"
readonly NEED_JQ="jq"
readonly ADAPTER_NAME="agent-kit.json"
readonly PRIVATE_DIR="private"
readonly HEADS_PREFIX="refs/heads/"
readonly ZERO_SHA_RE='^0+$'
readonly TYPES="build chore ci docs feat fix perf refactor revert style test"
readonly EXEMPT_NAMES="main master develop dev"
readonly EXEMPT_PREFIXES="dependabot/ renovate/"
readonly RELEASE_RE='^release/v?[0-9]+(\.[0-9]+)*([-+][0-9A-Za-z.-]+)?$'
readonly ID_PART='([0-9]+(\.[0-9]+)*|[A-Z][A-Z0-9]*-[0-9]+(\.[0-9]+)*)'
readonly SLUG_PART='[a-z0-9]+(-[a-z0-9]+)*'
readonly WITH_ID_RE="^${ID_PART}-${SLUG_PART}\$"
readonly SLUG_RE="^${SLUG_PART}\$"
readonly FORMAT_HINT="branch names: <type>/<id>-<slug>, as feat/123-login-page or fix/ENG-42-retry-sync; <type>/<slug> only in a project with no tracker. Types: ${TYPES// /, }."

die() { echo "check-branch: $*" >&2; exit "$EXIT_USAGE"; }

[ $# -gt 0 ] || die "give branch names, or $FLAG_PRE_PUSH with git's pre-push input on stdin"
pre_push=0
if [ "$1" = "$FLAG_PRE_PUSH" ]; then
  [ $# -eq 1 ] || die "$FLAG_PRE_PUSH takes no other argument"
  pre_push=1
else
  case "$1" in -*) die "unknown flag: $1 (use $FLAG_PRE_PUSH, or give branch names)" ;; esac
fi

top="$(git rev-parse --show-toplevel 2>/dev/null)" || die "not inside a git repo"
adapter=""
if [ -n "${AGENT_KIT_PROJECT:-}" ] && [ -f "$AGENT_KIT_PROJECT" ]; then
  adapter="$AGENT_KIT_PROJECT"
elif [ -f "$top/$ADAPTER_NAME" ]; then
  adapter="$top/$ADAPTER_NAME"
else
  common="$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null)" || common=""
  [ -z "$common" ] || [ ! -f "$(dirname "$common")/$PRIVATE_DIR/$ADAPTER_NAME" ] || adapter="$(dirname "$common")/$PRIVATE_DIR/$ADAPTER_NAME"
fi

# read_adapter: the tracker flag and the environment branches, read once and only when a name is checked, so a push
# that creates no branch (main, a tag) never fails on a broken adapter or a missing jq.
has_tracker=0 env_branches="" adapter_read=0
read_adapter() {
  [ "$adapter_read" -eq 0 ] || return 0
  adapter_read=1
  [ -n "$adapter" ] || return 0
  command -v "$NEED_JQ" >/dev/null 2>&1 || die "jq is needed to read $adapter"
  jq -e -s 'length == 1 and .[0]' "$adapter" >/dev/null 2>&1 || die "jq cannot read $adapter"
  if jq -e '.tracker != null' "$adapter" >/dev/null 2>&1; then has_tracker=1; fi
  env_branches="$(jq -r '.environments // {} | to_entries[] | .value.branch? // empty | strings' "$adapter" 2>/dev/null)"
}

is_type() { case " $TYPES " in *" $1 "*) return 0 ;; esac; return 1; }

exempt() {
  local p
  case " $EXEMPT_NAMES " in *" $1 "*) return 0 ;; esac
  for p in $EXEMPT_PREFIXES; do case "$1" in "$p"*) return 0 ;; esac; done
  [[ $1 =~ $RELEASE_RE ]] && return 0
  [ -n "$env_branches" ] && printf '%s\n' "$env_branches" | grep -Fxq -- "$1"
}

# evaluate NAME: print one line when NAME breaks the rule. Returns 1 then, else 0.
evaluate() {
  local name="$1" type rest reason=""
  read_adapter
  exempt "$name" && return 0
  case "$name" in
    */*) type="${name%%/*}" rest="${name#*/}" ;;
    *) type="" rest="$name" ;;
  esac
  if [ -z "$type" ] || ! is_type "$type"; then
    reason="it does not start with a type and a slash (<type>/), a type from: ${TYPES// /, }"
  elif [[ $rest =~ $WITH_ID_RE ]]; then
    :
  elif [ "$has_tracker" -eq 1 ]; then
    reason="the project has a tracker, so the item id comes after '$type/' (as in $type/123-short-name, or $type/ENG-42-short-name with a key in capitals), then a lowercase slug with single hyphens"
  elif ! [[ $rest =~ $SLUG_RE ]]; then
    reason="after '$type/' comes an optional id (123, ENG-42, 12.1) and a hyphen, then a slug of lowercase letters and digits joined by single hyphens"
  fi
  [ -z "$reason" ] && return 0
  echo "branch '$name': $reason"
  return 1
}

bad=0
if [ "$pre_push" -eq 1 ]; then
  while read -r _lref lsha rref rsha; do
    [ -n "${rref:-}" ] || continue
    case "$rref" in "$HEADS_PREFIX"*) ;; *) continue ;; esac
    [[ $lsha =~ $ZERO_SHA_RE ]] && continue   # a deletion
    [[ $rsha =~ $ZERO_SHA_RE ]] || continue   # the remote has the branch already
    evaluate "${rref#"$HEADS_PREFIX"}" || bad=1
  done
else
  for n in "$@"; do evaluate "$n" || bad=1; done
fi

if [ "$bad" -eq 1 ]; then
  echo "check-branch: $FORMAT_HINT Rename with: git branch -m <new name>" >&2
  exit "$EXIT_FOUND"
fi
exit 0
