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
#                             name (bc_load_names), or DEFAULT, the remote's default branch.
#   bc_origin_default         prints the default branch of origin, asked now (never origin/HEAD); nothing when there is no
#                             origin; exit 1 when origin does not answer or names none.
#   bc_same_push              exit 0 when origin pushes to the repository it fetches from, as git rewrites both
#                             (insteadOf, pushInsteadOf): the same URL, or two network URLs with one host and path (https
#                             and ssh forms alike). Several push URLs, or a URL it cannot read, are another repository.
#                             What is read is the fetch side, so otherwise nothing is deleted on origin.
#   bc_held_by NAME [FREED]   prints the folder of a worktree that has NAME checked out, or is rebasing or bisecting it;
#                             exit 1 when none. FREED is a file of worktree folders to leave out.
# The log, <git common dir>/agent-kit/deleted-branches.tsv, one line each: ISO date, `local` or `remote`, branch, full sha,
# and on a `remote` line `copy` or `no-copy`: whether a local branch was at that commit when the remote one was deleted, or
# first found gone. `failed-local` and `failed-remote` take back the line written before a deletion that then failed.
#   bc_log_usable             exit 0 when the log can be read and written. Without it nothing is deleted.
#   bc_log KIND BRANCH SHA [COPY]
#                             writes one line; exit 1 when it cannot, and then nothing may be deleted.
#   bc_blocked BRANCH SHA KIND
#                             exit 0 when the log says BRANCH at SHA must stay, or cannot be read. KIND `local`: it was deleted
#                             here before, or on origin with no local copy. `remote`: it was deleted on origin before. `any`:
#                             either of the two.
#   bc_copy BRANCH SHA        prints `copy` when the local BRANCH is at SHA, else `no-copy`.
#   bc_keep BRANCH SHA        a ref keeps SHA, so the commit that brings a branch back is never collected.
#   bc_remote_sha BRANCH      prints the commit of BRANCH on origin, nothing when origin lacks it, `alias` when it is a
#                             symbolic ref there (deleting it would delete what it names); exit 1 when unreachable.
#   bc_note_gone BRANCH SHA COPY
#                             logs, once, that origin no longer has BRANCH, last seen merged at SHA.
#   bc_delete_remote BRANCH SHA COPY
#                             deletes BRANCH on origin only while it is at SHA, and logs it; on failure prints one line and
#                             exits 1.
#   bc_say_deleted KIND BRANCH SHA
#                             the line for one deletion: the branch, the full commit and the command that brings it back.
readonly BC_STATE_DIR=agent-kit
readonly BC_LOG_FILE=deleted-branches.tsv
readonly BC_LONG_NAMES="main master develop dev release production prod staging"
readonly BC_RELEASE_PREFIX=release/
readonly BC_KEPT_REFS=refs/agent-kit/deleted/
readonly BC_HEAD=HEAD
readonly BC_PROTOCOL=protocol.version=2   # the older one names no symbolic ref but HEAD
readonly BC_REMOTE_SECONDS=30
readonly BC_ALIAS=alias
readonly BC_FREE=3
# shellcheck disable=SC2034  # the local kind is sweep's, the any kind the drivers'
readonly BC_KIND_LOCAL=local BC_KIND_REMOTE=remote BC_KIND_ANY=any
readonly BC_KIND_FAILED=failed-
readonly BC_COPY=copy BC_NO_COPY=no-copy
readonly BC_TAB=$'\t'
readonly BC_SAY_LOCAL="deleted branch" BC_SAY_REMOTE="deleted remote branch" BC_SAY_BACK="to bring it back:"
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

# shellcheck disable=SC2034  # read by sweep and both drivers
readonly BC_WHY_PUSH="origin does not push to the repository it fetches from"
# A network URL as `scheme://[user@]host[:port]/path`, or as ssh's `[user@]host:path`. A one-letter host is a Windows drive,
# and `helper::address` names no host at all.
readonly BC_URL_RE='^(https?|ssh|git)://([^@/]+@)?([^]@/:[]+)(:([0-9]+))?/(.+)$'
readonly BC_URL_SCHEME=1 BC_URL_HOST=3 BC_URL_PORT=5 BC_URL_PATH=6
readonly BC_SCP_RE='^([^@/:]+@)?([^]@/:[]{2,}):(.+)$'
readonly BC_SCP_HOST=2 BC_SCP_PATH=3
readonly BC_SCP_SCHEME=ssh BC_HELPER_MARK='::' BC_SCHEME_MARK='://' BC_GIT_SUFFIX=.git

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
  for ref in "$LIB_HEADS_PREFIX$LIB_DEFAULT_BRANCH" "$LIB_ORIGIN_REFS$LIB_DEFAULT_BRANCH" \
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
  case " $BC_LONG_NAMES " in *" $1 "*) return 0 ;; esac
  case "$1" in "$BC_RELEASE_PREFIX"*) return 0 ;; esac
  [ -z "${2:-}" ] || [ "$1" != "$2" ] || return 0
  bc_load_names
  grep -qxF -- "$1" <<<"$BC_NAMES"
}

# bc_git ARGS...: git on the network, with no prompt; perl ends a command that hangs.
bc_git() { GIT_TERMINAL_PROMPT=0 perl -e 'alarm shift; exec @ARGV' "$BC_REMOTE_SECONDS" git "$@" </dev/null; }

bc_origin_default() {
  local head out
  git remote get-url "$LIB_ORIGIN" >/dev/null 2>&1 || return 0
  out="$(bc_git ls-remote --symref "$LIB_ORIGIN" "$BC_HEAD" 2>/dev/null)" || return 1
  head="$(env WANT="$BC_HEAD" awk -F'\t' '$2 == ENVIRON["WANT"] && sub(/^ref: /, "", $1) { print $1 }' <<<"$out")"
  [ -n "$head" ] || return 1
  echo "${head#"$LIB_HEADS_PREFIX"}"
}

# bc_url_parts URL: `host/path TAB scheme TAB port` of a network URL; exit 1 for anything else.
bc_url_parts() {
  local scheme host path port=""
  case "$1" in *"$BC_HELPER_MARK"*) return 1 ;; esac
  if [[ "$1" =~ $BC_URL_RE ]]; then
    scheme="${BASH_REMATCH[$BC_URL_SCHEME]}" host="${BASH_REMATCH[$BC_URL_HOST]}"
    port="${BASH_REMATCH[$BC_URL_PORT]}" path="${BASH_REMATCH[$BC_URL_PATH]}"
  elif [[ "$1" != *"$BC_SCHEME_MARK"* && "$1" =~ $BC_SCP_RE ]]; then
    scheme="$BC_SCP_SCHEME" host="${BASH_REMATCH[$BC_SCP_HOST]}" path="${BASH_REMATCH[$BC_SCP_PATH]}"
  else return 1; fi
  path="${path#/}"; path="${path%/}"; path="${path%"$BC_GIT_SUFFIX"}"
  [ -n "$path" ] || return 1
  printf '%s/%s\t%s\t%s\n' "$(tr '[:upper:]' '[:lower:]' <<<"$host")" "$path" "$scheme" "$port"
}

bc_same_push() {
  local from to a b
  from="$(git remote get-url "$LIB_ORIGIN" 2>/dev/null)" && to="$(git remote get-url --push --all "$LIB_ORIGIN" 2>/dev/null)" || return 1
  [ "$from" != "$to" ] || return 0   # several push URLs are several lines, so never equal
  case "$to" in *$'\n'*) return 1 ;; esac
  a="$(bc_url_parts "$from")" && b="$(bc_url_parts "$to")" || return 1
  [ "${a%%"$BC_TAB"*}" = "${b%%"$BC_TAB"*}" ] || return 1
  a="${a#*"$BC_TAB"}" b="${b#*"$BC_TAB"}"
  # Ports of one scheme name two servers; an ssh port beside an https one says nothing.
  [ "${a%"$BC_TAB"*}" != "${b%"$BC_TAB"*}" ] || [ "$a" = "$b" ]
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
  bc_held_list | env WANT="$1" FREED="${2:-/dev/null}" awk -F'\t' '
    BEGIN { while ((getline p < ENVIRON["FREED"]) > 0) freed[p] = 1 }
    $1 == ENVIRON["WANT"] && !($2 in freed) && !found { print $2; found = 1 }
    END { exit found ? 0 : 1 }'
}

bc_log_file() { echo "$(git rev-parse --path-format=absolute --git-common-dir)/$BC_STATE_DIR/$BC_LOG_FILE"; }

bc_log_usable() {
  local f d
  f="$(bc_log_file)"
  if [ -e "$f" ] || [ -L "$f" ]; then [ -f "$f" ] && [ -r "$f" ] && [ -w "$f" ]; return; fi
  d="${f%/*}"; [ -e "$d" ] || d="${d%/*}"
  [ -d "$d" ] && [ -w "$d" ]
}

bc_log() {
  local f
  f="$(bc_log_file)"
  mkdir -p "${f%/*}" 2>/dev/null || return 1
  { printf '%s\t%s\t%s\t%s%s\n' "$(date -u "$BC_DATE_FORMAT")" "$1" "$2" "$3" "${4:+$BC_TAB$4}" >>"$f"; } 2>/dev/null
}

bc_blocked() {
  local f rc=0
  f="$(bc_log_file)"
  [ -e "$f" ] || return 1
  [ -f "$f" ] && [ -r "$f" ] || return 0
  # env, not a prefix assignment: a caller's readonly variable of that name (a driver's REMOTE) would end the script.
  env NAME="$1" SHA="$2" WANT="$3" LOCAL="$BC_KIND_LOCAL" REMOTE="$BC_KIND_REMOTE" FAILED="$BC_KIND_FAILED" COPY="$BC_COPY" \
    FREE="$BC_FREE" awk -F'\t' '
    $3 == ENVIRON["NAME"] && $4 == ENVIRON["SHA"] {
      kind = $2; n = 1
      if (index(kind, ENVIRON["FAILED"]) == 1) { kind = substr(kind, length(ENVIRON["FAILED"]) + 1); n = -1 }
      if (kind == ENVIRON["LOCAL"]) here += n
      else { there += n; if ($5 != ENVIRON["COPY"]) bare += n }
    }
    END {
      if (ENVIRON["WANT"] == ENVIRON["LOCAL"]) stays = (here > 0 || bare > 0)
      else if (ENVIRON["WANT"] == ENVIRON["REMOTE"]) stays = (there > 0)
      else stays = (here + there > 0)
      exit stays ? 0 : ENVIRON["FREE"]
    }' "$f" || rc=$?
  [ "$rc" -ne "$BC_FREE" ]   # only awk saying "free" frees a branch
}

bc_copy() {
  if [ "$(git rev-parse --verify --quiet "$LIB_HEADS_PREFIX$1" 2>/dev/null)" = "$2" ]; then echo "$BC_COPY"; else echo "$BC_NO_COPY"; fi
}

bc_keep() { git update-ref "$BC_KEPT_REFS$1/$2" "$2" 2>/dev/null; }

bc_remote_sha() {
  local out
  out="$(bc_git -c "$BC_PROTOCOL" ls-remote --symref "$LIB_ORIGIN" "$LIB_HEADS_PREFIX$1" 2>/dev/null)" || return 1
  env WANT="$LIB_HEADS_PREFIX$1" ALIAS="$BC_ALIAS" awk -F'\t' '
    $2 == ENVIRON["WANT"] { if ($1 ~ /^ref: /) alias = 1; else sha = $1 }
    END { if (alias) print ENVIRON["ALIAS"]; else if (sha != "") print sha }' <<<"$out"
}

bc_note_gone() { bc_blocked "$1" "$2" "$BC_KIND_REMOTE" || bc_log "$BC_KIND_REMOTE" "$1" "$2" "$3" || true; }

bc_delete_remote() {
  local err
  # The line comes first: a deletion that cannot be logged does not happen.
  bc_log "$BC_KIND_REMOTE" "$1" "$2" "$3" || { echo "cannot write $(bc_log_file)"; return 1; }
  err="$(bc_git push -q --force-with-lease="$LIB_HEADS_PREFIX$1:$2" "$LIB_ORIGIN" ":$LIB_HEADS_PREFIX$1" 2>&1)" ||
    { bc_log "$BC_KIND_FAILED$BC_KIND_REMOTE" "$1" "$2" "$3"; printf '%s\n' "${err%%$'\n'*}"; return 1; }
}

# %q: a branch name may hold what a shell reads, and the printed command is made to be pasted.
bc_say_deleted() {
  if [ "$1" = "$BC_KIND_REMOTE" ]; then
    printf '%s %s (%s); %s git push %s %q\n' "$BC_SAY_REMOTE" "$2" "$3" "$BC_SAY_BACK" "$LIB_ORIGIN" "$3:$LIB_HEADS_PREFIX$2"
  else
    printf '%s %s (%s); %s git branch %q %s\n' "$BC_SAY_LOCAL" "$2" "$3" "$BC_SAY_BACK" "$2" "$3"
  fi
}
