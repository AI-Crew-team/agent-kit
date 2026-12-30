# shellcheck shell=bash
# What sweep and the code-host drivers share when a merged short-lived branch is deleted. Sourced after ../lib.sh and
# removal-setting.sh, never run. bash 3.2. Needs git, jq and perl. In doubt, a branch stays.
#   bc_allowed NAME           exit 0 when the machine settings let merged branches be deleted (`remove_merged_branches`).
#   bc_doubt [DEFAULT]        prints why no branch at all may be deleted here, nothing when the project settings are good:
#                             there is no agent-kit.json (where lib.sh looks), it cannot be read, it names no
#                             `environments.dev.branch` (no fallback to main), or a copy of it committed at main or at
#                             DEFAULT, local or on origin, cannot be read.
#   bc_committed_broken REV   exit 0 when a settings file committed at REV cannot be read.
#   bc_load_names [REV...]    reads, once, every branch the settings name: for an environment, or as `planning.branch`, in
#                             the settings file in use and in the copies committed at the tip of every local and origin
#                             branch, and at each REV.
#   bc_long_lived NAME [DEFAULT]
#                             exit 0 when NAME is a branch that is never deleted: a long-lived name, a branch the settings
#                             name (bc_load_names), the remote's default branch (origin/HEAD, or DEFAULT).
#   bc_origin_default         prints the default branch of origin, from origin/HEAD or by asking; nothing when it has none
#                             or there is no origin; exit 1 when it cannot be known.
#   bc_held_by NAME [FREED]   prints the folder of a worktree that has NAME checked out, or is rebasing or bisecting it;
#                             exit 1 when none. FREED is a file of worktree folders to leave out.
#   bc_log_ready              exit 0 when a line can be written to <git common dir>/agent-kit/deleted-branches.tsv.
#   bc_log KIND BRANCH SHA    one line there: ISO date, `local` or `remote`, branch, full sha.
#   bc_deleted_before BRANCH SHA [KIND]
#                             exit 0 when the log has that deletion, of KIND or of either kind, or cannot be read: the
#                             branch was brought back, and stays.
#   bc_remote_sha BRANCH      prints the commit of BRANCH on origin, nothing when origin lacks it; exit 1 when unreachable.
#   bc_delete_remote BRANCH SHA
#                             deletes BRANCH on origin only while it is at SHA, and logs it; on failure prints git's first
#                             line and exits 1.
readonly BC_STATE_DIR=agent-kit
readonly BC_LOG_FILE=deleted-branches.tsv
readonly BC_LONG_NAMES="main master develop dev release production prod staging"
readonly BC_RELEASE_PREFIX=release/
readonly BC_ORIGIN_HEAD=refs/remotes/origin/HEAD
readonly BC_HEAD=HEAD
readonly BC_REMOTE_SECONDS=30
# shellcheck disable=SC2034  # the local kind is sweep's
readonly BC_KIND_LOCAL=local BC_KIND_REMOTE=remote
readonly BC_DATE_FORMAT=+%Y-%m-%dT%H:%M:%SZ
readonly BC_KEPT_TEXT="merged branches stay"
readonly BC_BLOB=blob
readonly BC_STATE_OK=ok BC_STATE_NO_DEV=nodev BC_STATE_UNREADABLE=unreadable
readonly BC_WHY_MISSING="there is no agent-kit.json"
readonly BC_WHY_NO_DEV="names no environments.dev.branch"
readonly BC_WHY_UNREADABLE="cannot be read"
# What the settings are good for, as one of the BC_STATE words; jq reads the whole file as a list (-s).
readonly BC_STATE_PROGRAM='def text: . == null or type == "string";
  if length != 1 or (.[0] | type) != "object" then $unreadable
  else .[0] | (.environments // {}) as $e | (.planning // {}) as $p
    | if ($e | type) != "object" or ($p | type) != "object" or ($p.branch | text | not)
        or ([$e[] | . == null or (type == "object" and (.branch | text))] | all | not) then $unreadable
      elif ($e.dev.branch // "") == "" then $nodev else $ok end
  end'
readonly BC_NAMES_PROGRAM='(.environments? | .[]? | .branch?), (.planning? | .branch?) | strings'

BC_NAMES=""
BC_NAMES_READ=""

bc_allowed() { machine_setting_allows "$BRANCH_SETTING_KEY" "$1" "$BC_KEPT_TEXT"; }

# bc_state: the BC_STATE word for the settings on stdin.
bc_state() {
  local state
  state="$(jq -rs --arg ok "$BC_STATE_OK" --arg nodev "$BC_STATE_NO_DEV" --arg unreadable "$BC_STATE_UNREADABLE" "$BC_STATE_PROGRAM" 2>/dev/null)" || state=""
  echo "${state:-$BC_STATE_UNREADABLE}"
}

bc_committed_broken() {
  local path blob
  for path in "$LIB_ADAPTER_FILE" "$LIB_PRIVATE_DIR/$LIB_ADAPTER_FILE"; do
    blob="$(git rev-parse --verify --quiet "$1:$path" 2>/dev/null)" || continue
    [ "$(git cat-file blob "$blob" 2>/dev/null | bc_state)" != "$BC_STATE_UNREADABLE" ] || return 0
  done
  return 1
}

bc_doubt() {
  local f ref default="${1:-}"
  f="$(project_config)"
  [ -n "$f" ] || { echo "$BC_WHY_MISSING"; return 0; }
  case "$(cat "$f" 2>/dev/null | bc_state)" in
    "$BC_STATE_OK") ;;
    "$BC_STATE_NO_DEV") echo "$f $BC_WHY_NO_DEV"; return 0 ;;
    *) echo "$f $BC_WHY_UNREADABLE"; return 0 ;;
  esac
  for ref in "$BC_ORIGIN_HEAD" "$LIB_HEADS_PREFIX$LIB_DEFAULT_BRANCH" "$LIB_ORIGIN_REFS$LIB_DEFAULT_BRANCH" \
      "$LIB_HEADS_PREFIX$default" "$LIB_ORIGIN_REFS$default"; do
    ! bc_committed_broken "$ref" || { echo "$LIB_ADAPTER_FILE committed at $ref $BC_WHY_UNREADABLE"; return 0; }
  done
}

# bc_named_in_commits [REV...]: the names in the settings committed at every branch tip and at each REV.
bc_named_in_commits() {
  local ref blob
  { git for-each-ref --format='%(refname)' "$LIB_HEADS_PREFIX" "$LIB_ORIGIN_REFS"; [ $# -eq 0 ] || printf '%s\n' "$@"; } |
    while IFS= read -r ref; do printf '%s:%s\n' "$ref" "$LIB_ADAPTER_FILE" "$ref" "$LIB_PRIVATE_DIR/$LIB_ADAPTER_FILE"; done |
    git cat-file --batch-check='%(objecttype) %(objectname)' |
    awk -v want="$BC_BLOB" '$1 == want && !seen[$2]++ { print $2 }' |
    while IFS= read -r blob; do git cat-file blob "$blob" | jq -r "$BC_NAMES_PROGRAM"; done
}

# shellcheck disable=SC2120  # only the GitHub driver passes a REV
bc_load_names() {
  [ -z "$BC_NAMES_READ" ] || return 0
  BC_NAMES_READ=1
  BC_NAMES="$({
    f="$(project_config)"
    [ -z "$f" ] || jq -r "$BC_NAMES_PROGRAM" "$f"
    bc_named_in_commits "$@"
  } 2>/dev/null)"
}

bc_long_lived() {
  local head
  case " $BC_LONG_NAMES " in *" $1 "*) return 0 ;; esac
  case "$1" in "$BC_RELEASE_PREFIX"*) return 0 ;; esac
  [ -z "${2:-}" ] || [ "$1" != "$2" ] || return 0
  head="$(git symbolic-ref -q "$BC_ORIGIN_HEAD" 2>/dev/null)" && [ "$1" = "${head#"$LIB_ORIGIN_REFS"}" ] && return 0
  bc_load_names
  grep -qxF -- "$1" <<<"$BC_NAMES"
}

# bc_git ARGS...: git on the network, with no prompt; perl ends a command that hangs.
bc_git() { GIT_TERMINAL_PROMPT=0 perl -e 'alarm shift; exec @ARGV' "$BC_REMOTE_SECONDS" git "$@" </dev/null; }

bc_origin_default() {
  local head out
  head="$(git symbolic-ref -q "$BC_ORIGIN_HEAD" 2>/dev/null)" && { echo "${head#"$LIB_ORIGIN_REFS"}"; return 0; }
  git remote get-url "$LIB_ORIGIN" >/dev/null 2>&1 || return 0
  out="$(bc_git ls-remote --symref "$LIB_ORIGIN" "$BC_HEAD" 2>/dev/null)" || return 1
  [ -n "$out" ] || return 0
  head="$(WANT="$BC_HEAD" awk -F'\t' '$2 == ENVIRON["WANT"] && sub(/^ref: /, "", $1) { print $1 }' <<<"$out")"
  [ -n "$head" ] || return 1
  echo "${head#"$LIB_HEADS_PREFIX"}"
}

bc_real() { ( cd "$1" 2>/dev/null && pwd -P ); }

# bc_held_add GITDIR PATH: the branches that the state files of one worktree name: HEAD, and a rebase or bisect in
# progress, which leave HEAD detached.
bc_held_add() {
  local gd="$1" where="$2" f line
  for f in "$gd/HEAD" "$gd/rebase-merge/head-name" "$gd/rebase-apply/head-name" "$gd/rebase-merge/update-refs" "$gd/BISECT_START"; do
    [ -f "$f" ] || continue
    while IFS= read -r line || [ -n "$line" ]; do
      line="${line#ref: }"
      case "$f:$line" in
        "$gd/BISECT_START:"*) printf '%s\t%s\n' "${line#"$LIB_HEADS_PREFIX"}" "$where" ;;
        *:"$LIB_HEADS_PREFIX"*) printf '%s\t%s\n' "${line#"$LIB_HEADS_PREFIX"}" "$where" ;;
      esac
    done <"$f"
  done
}

# bc_held_list: `branch TAB path` for every branch a worktree has.
bc_held_list() {
  local common line where="" gd back
  common="$(git rev-parse --path-format=absolute --git-common-dir)"
  git worktree list --porcelain | while IFS= read -r line; do
    case "$line" in
      "worktree "*) where="$(bc_real "${line#worktree }")" || where="${line#worktree }" ;;
      "branch $LIB_HEADS_PREFIX"*) printf '%s\t%s\n' "${line#"branch $LIB_HEADS_PREFIX"}" "$where" ;;
    esac
  done
  bc_held_add "$common" "$(bc_real "$(dirname "$common")")"
  for gd in "$common"/worktrees/*; do
    [ -d "$gd" ] || continue
    back=""; [ ! -f "$gd/gitdir" ] || IFS= read -r back <"$gd/gitdir"
    back="${back%/.git}"
    bc_held_add "$gd" "$(bc_real "$back" || echo "$back")"
  done
}

# awk reads it all: an early exit would end the writer with a broken pipe, which pipefail reads as "not held".
bc_held_by() {
  bc_held_list | WANT="$1" FREED="${2:-/dev/null}" awk -F'\t' '
    BEGIN { while ((getline p < ENVIRON["FREED"]) > 0) freed[p] = 1 }
    $1 == ENVIRON["WANT"] && !($2 in freed) && !found { print $2; found = 1 }
    END { exit found ? 0 : 1 }'
}

bc_log_file() { echo "$(git rev-parse --path-format=absolute --git-common-dir)/$BC_STATE_DIR/$BC_LOG_FILE"; }

bc_log_ready() {
  local f
  f="$(bc_log_file)"
  mkdir -p "$(dirname "$f")" 2>/dev/null && { : >>"$f"; } 2>/dev/null
}

bc_log() { printf '%s\t%s\t%s\t%s\n' "$(date -u "$BC_DATE_FORMAT")" "$1" "$2" "$3" >>"$(bc_log_file)"; }

bc_deleted_before() {
  local f
  f="$(bc_log_file)"
  [ -e "$f" ] || return 1
  [ -r "$f" ] || return 0
  KIND="${3:-}" NAME="$1" SHA="$2" awk -F'\t' '
    (ENVIRON["KIND"] == "" || $2 == ENVIRON["KIND"]) && $3 == ENVIRON["NAME"] && $4 == ENVIRON["SHA"] { found = 1 }
    END { exit found ? 0 : 1 }' "$f"
}

bc_remote_sha() {
  local out
  out="$(bc_git ls-remote "$LIB_ORIGIN" "$LIB_HEADS_PREFIX$1" 2>/dev/null)" || return 1
  WANT="$LIB_HEADS_PREFIX$1" awk -F'\t' '$2 == ENVIRON["WANT"] { print $1 }' <<<"$out"
}

bc_delete_remote() {
  local err
  err="$(bc_git push -q --force-with-lease="$LIB_HEADS_PREFIX$1:$2" "$LIB_ORIGIN" ":$LIB_HEADS_PREFIX$1" 2>&1)" ||
    { printf '%s\n' "${err%%$'\n'*}"; return 1; }
  bc_log "$BC_KIND_REMOTE" "$1" "$2"
}
