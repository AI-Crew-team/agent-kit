# shellcheck shell=bash
# hook-scope.sh: sourced by the kit's git hooks (commit-msg, pre-push) next to it. Defines `applies`, which says
# whether the kit's rules apply to the repo git runs the hook in.
#
# Where they apply: in a repo with an adapter (agent-kit.json, or private/agent-kit.json in the main folder), in a repo
# with no remote, and in a repo whose remote is owned by an account listed in the owners file. Anywhere else the hooks
# exit 0, so a clone of someone else's repo keeps its own rules. A repo inside the system temp folders ($TMPDIR, /tmp,
# /var/folders) is skipped too: test suites make fixture repos there with messages and branches of their own.
# AGENT_KIT_COMMIT_HOOK=on treats a temp folder like any other place (the hooks' own tests use it).
# Owners file: $AGENT_KIT_COMMIT_OWNERS, else ~/.config/agent-kit/commit-owners.txt. One account per line, compared
# without case; `#` starts a comment. The owner is the first path segment of the remote URL (`owner` in
# git@github.com:owner/repo.git or https://github.com/owner/repo).
readonly ADAPTER_NAME=agent-kit.json
readonly PRIVATE_DIR=private
readonly DEFAULT_OWNERS="$HOME/.config/agent-kit/commit-owners.txt"
readonly FORCE_ON=on
readonly TEMP_ROOTS="/tmp /private/tmp /var/folders /private/var/folders"

# in_temp DIR: 0 when DIR is inside a system temp folder.
in_temp() {
  local d root t
  d="$(cd "$1" 2>/dev/null && pwd -P)" || return 1
  for root in "${TMPDIR:-}" $TEMP_ROOTS; do
    [ -n "$root" ] || continue
    t="$(cd "$root" 2>/dev/null && pwd -P)" || t="${root%/}"
    case "$d/" in "${t%/}/"*) return 0 ;; esac
  done
  return 1
}

applies() {
  local top common url path owner owners
  top="$(git rev-parse --show-toplevel 2>/dev/null)" || return 1   # a bare repo: nothing to check
  if [ "${AGENT_KIT_COMMIT_HOOK:-}" != "$FORCE_ON" ] && in_temp "$top"; then return 1; fi
  [ ! -f "$top/$ADAPTER_NAME" ] || return 0
  common="$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null)" || common=""
  [ -z "$common" ] || [ ! -f "$(dirname "$common")/$PRIVATE_DIR/$ADAPTER_NAME" ] || return 0
  [ -n "$(git remote)" ] || return 0
  owners="${AGENT_KIT_COMMIT_OWNERS:-$DEFAULT_OWNERS}"
  [ -f "$owners" ] || return 1
  while IFS= read -r url; do
    path="${url#*://}"          # scheme://[user@]host[:port]/owner/repo
    case "$url" in
      *://*) path="${path#*/}" ;;
      *:*) path="${url#*:}" ;;  # [user@]host:owner/repo
      *) continue ;;            # a local path has no owner
    esac
    owner="${path%%/*}"
    [ -n "$owner" ] || continue
    sed 's/#.*//; s/[[:space:]]//g' "$owners" | grep -Fixq -- "$owner" && return 0
  done <<EOF
$(git remote | while IFS= read -r r; do git remote get-url "$r" 2>/dev/null; done)
EOF
  return 1
}
