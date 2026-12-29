# shellcheck shell=bash
# What sweep and the GitHub driver share when a merged short-lived branch is deleted. Sourced after ../lib.sh and
# removal-setting.sh, never run. bash 3.2. Needs git, jq and perl.
#   bc_allowed NAME           exit 0 when the machine settings let merged branches be deleted (`remove_merged_branches`).
#   bc_long_lived NAME [DEFAULT]
#                             exit 0 when NAME is a branch that is never deleted: a long-lived name, the dev branch, a
#                             branch named in `environments`, the remote's default branch (origin/HEAD, or DEFAULT).
#   bc_log_ready              exit 0 when a line can be written to <git common dir>/agent-kit/deleted-branches.tsv.
#   bc_log KIND BRANCH SHA    one line there: ISO date, `local` or `remote`, branch, full sha.
#   bc_remote_sha BRANCH      prints the commit of BRANCH on origin, nothing when origin lacks it; exit 1 when unreachable.
#   bc_delete_remote BRANCH SHA
#                             deletes BRANCH on origin only while it is at SHA, and logs it; on failure prints git's first
#                             line and exits 1.
readonly BC_STATE_DIR=agent-kit
readonly BC_LOG_FILE=deleted-branches.tsv
readonly BC_LONG_NAMES="main master develop dev release production prod staging"
readonly BC_RELEASE_PREFIX=release/
readonly BC_KEY_ENVIRONMENTS='.environments[]?.branch'
readonly BC_ORIGIN_HEAD=refs/remotes/origin/HEAD
readonly BC_REMOTE_SECONDS=30
# shellcheck disable=SC2034  # the local kind is sweep's
readonly BC_KIND_LOCAL=local BC_KIND_REMOTE=remote
readonly BC_DATE_FORMAT=+%Y-%m-%dT%H:%M:%SZ
readonly BC_KEPT_TEXT="merged branches stay"

bc_allowed() { machine_setting_allows "$BRANCH_SETTING_KEY" "$1" "$BC_KEPT_TEXT"; }

bc_long_lived() {
  local head dev
  case " $BC_LONG_NAMES " in *" $1 "*) return 0 ;; esac
  case "$1" in "$BC_RELEASE_PREFIX"*) return 0 ;; esac
  [ -z "${2:-}" ] || [ "$1" != "$2" ] || return 0
  head="$(git symbolic-ref -q "$BC_ORIGIN_HEAD" 2>/dev/null)" && [ "$1" = "${head#"$LIB_ORIGIN_REFS"}" ] && return 0
  dev="$(project_key "$LIB_KEY_DEV_BRANCH")"
  [ "$1" != "${dev:-$LIB_DEFAULT_BRANCH}" ] || return 0
  grep -qxF -- "$1" <<<"$(project_key "$BC_KEY_ENVIRONMENTS")"
}

bc_log_file() { echo "$(git rev-parse --path-format=absolute --git-common-dir)/$BC_STATE_DIR/$BC_LOG_FILE"; }

bc_log_ready() {
  local f
  f="$(bc_log_file)"
  mkdir -p "$(dirname "$f")" 2>/dev/null && { : >>"$f"; } 2>/dev/null
}

bc_log() { printf '%s\t%s\t%s\t%s\n' "$(date -u "$BC_DATE_FORMAT")" "$1" "$2" "$3" >>"$(bc_log_file)"; }

# bc_git ARGS...: git on the network, with no prompt; perl ends a command that hangs.
bc_git() { GIT_TERMINAL_PROMPT=0 perl -e 'alarm shift; exec @ARGV' "$BC_REMOTE_SECONDS" git "$@" </dev/null; }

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
