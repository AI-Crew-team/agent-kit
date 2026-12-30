#!/usr/bin/env bash
# code-hosts/github.sh: an example code-host adapter: the `code_host` commands the kit's /playtest and /release use, over GitHub pull
# requests, with the `gh` command. Copy it into your project and point the `code_host.*` keys in agent-kit.json at it.
# The contract it follows is `project-adapter.md`.
#
# What it does
#   Run it with `bash` from inside your project's git repository. `gh` acts on that repository.
#   The dev and production branches come from `environments.dev.branch` and `environments.prod.branch` in the adapter.
#
# The title and the description
#   `open-item` and `open` read them from stdin: the title on the first line, then the description
#   (`kit-docs/change-requests.md`). With no request open, both are required: otherwise exit 2, nothing pushed or created.
#   With one open, text on stdin replaces its title and description, and no text leaves them. When they were written,
#   a line `text: written` comes before the link.
#
# Commands
#   open-item     run from the item's branch (its integration branch). Push that branch to `origin` (never forced) and
#                 open a pull request from it into the dev branch, then print its URL. If one is already open, the push
#                 updates its commits: write the new text over its old, print its URL and open nothing. Refuses the dev and the production branch. Needs a remote `origin`.
#   open          open a pull request from the dev branch into the production branch and print its URL. If one is
#                 already open, write the new text over its old and print its URL.
#   merge ID --expected-head SHA
#                 merge the open pull request from the dev branch into the production branch as a merge commit
#                 (`gh pr merge --merge`). Fails when none is open.
#   revert SHA    SHA is the merge commit of a release on the production branch. Pushes a new branch
#                 `revert-<short sha>-<UTC time>` to `origin`, holding one commit on top of the production branch that undoes SHA
#                 (like `git revert -m 1`, built with `git merge-tree`, so no checkout changes), and opens a pull request
#                 from it into the production branch. Prints the URL. Needs git 2.40 or newer and a remote `origin`. Fails
#                 when the revert conflicts: then revert by hand. Refuses (exit 2, before any push) a SHA that is not on the
#                 production branch and a revert that would change nothing (the release is already undone there).
#   create NAME ACCOUNT VISIBILITY
#                 make a new repository on GitHub and add it as the `origin` remote of the repository you run it in
#                 (`gh repo create --source`). ACCOUNT is the account or organisation name, or the word `me` for the
#                 signed-in personal account (then the repository is named NAME alone). VISIBILITY is `private` or
#                 `public`. It does not push: the new repository stays empty. Refuses when `origin` already exists.
#   protect BRANCH...
#                 protect each branch with `PUT repos/{owner}/{repo}/branches/BRANCH/protection` (`gh api`): no force push
#                 (allow_force_pushes false) and no deletion (allow_deletions false). Nothing else is required: no review, no
#                 status check, no admin enforcement, so the flow's own landing on the dev branch still works. Prints
#                 `protected: BRANCH` for each. A branch that already has protection with no force push and no deletion is left
#                 as it is, not an error. No BRANCH is exit 2. Exit 1 when GitHub refuses; a private repository on a free personal
#                 account is refused (protected branches there need GitHub Pro, a team plan, or a public repository), and
#                 the message of `gh` says so.
#
# What was confirmed from the docs (19 Dec 2026), and what was not
#   Confirmed. PUT /repos/{owner}/{repo}/branches/{branch}/protection: the body must hold required_status_checks,
#   enforce_admins, required_pull_request_reviews and restrictions (each may be null); allow_force_pushes and allow_deletions are
#   optional booleans that default to false; answers 200, 403, 404, 422. https://docs.github.com/en/rest/branches/branch-protection
#   Confirmed. Protected branches: public repositories on Free, private ones on Pro, Team and Enterprise.
#   https://docs.github.com/en/get-started/learning-about-github/githubs-plans
#   NOT confirmed. That PUT replaces the whole protection (inferred from the docs saying new lists replace old ones), which is why
#   `protect` first reads the protection and leaves a good one alone. That `gh api` fills {owner} and {repo} from the current
#   repository (known `gh` behaviour, not fetched). The exact text of the 403 for a private repository on a free plan.
#
# The adapter (agent-kit.json)
#   `$AGENT_KIT_PROJECT` when it names a file, else `agent-kit.json` at the git toplevel, else `private/agent-kit.json`
#   in the main worktree (the folder holding the git common dir). Needs `jq`.
#
# Exit codes
#   0  done.
#   1  `create`: the repository already has a remote `origin`. `open-item`: no remote `origin`, or the push was rejected. `merge`: no open pull request. `revert`: SHA is not a commit, the revert conflicts, git is too old, or the push failed. Or a `gh` command
#      failed (its own message is shown).
#   2  it could not decide: no command or an unknown one, a title or a description missing from stdin, `open-item` from a detached HEAD or the dev or production branch, SHA missing or not hex, `create` with other than three arguments, `protect` with no branch, a NAME or ACCOUNT with characters a repository name cannot hold, or a VISIBILITY other than `private` or `public`, `gh` or `jq` missing, a missing key in the
#      adapter, `revert` of a SHA that is not on the production branch or whose undo changes nothing. These are all refused
#      before anything is pushed or `gh` opens a request.
#
# Never
#   Squashes, rebases or forces. Deletes a branch or any other ref. Closes a pull request. Pushes
#   the dev or the production branch (`revert` pushes only its new branch, `open-item` only the item's branch, `create` nothing).
#   Changes the caller's checkout, branches or files; the one change is that `create` adds `origin` to the repository's own
#   git config.
#   Targets another repository (it never passes `--repo`, and it unsets `GH_REPO` before any `gh` call).
set -eu

readonly MERGE_ARG_COUNT=3
readonly FULL_COMMIT_SHA='^([0-9a-f]{40}|[0-9a-f]{64})$'
readonly EXIT_FAILED=1
readonly EXIT_USAGE=2
readonly MERGE_TREE_CONFLICT=1
readonly CREATE_ARGS=3
readonly ADAPTER_NAME="agent-kit.json"
readonly PRIVATE_DIR="private"
readonly NEED_JQ="jq"
readonly NEED_GH="gh"
readonly REMOTE="origin"
readonly ENV_DEV="dev"
readonly ENV_PROD="prod"
readonly FIELD_URL="url"
readonly STATE_OPEN="open"
readonly ACCOUNT_ME="me"
readonly VISIBILITY_PRIVATE="private"
readonly VISIBILITY_PUBLIC="public"
readonly REPO_NAME_PATTERN='^[A-Za-z0-9._][A-Za-z0-9._-]*$'
readonly ACCOUNT_PATTERN='^[A-Za-z0-9][A-Za-z0-9-]*$'
readonly REVERT_BRANCH_PREFIX="revert-"
readonly UTC_STAMP="+%Y%m%d%H%M%S"
readonly CMD_OPEN_ITEM="open-item"
readonly CMD_OPEN="open"
readonly CMD_MERGE="merge"
readonly CMD_REVERT="revert"
readonly CMD_CREATE="create"
readonly CMD_PROTECT="protect"
readonly PROTECTION_API="repos/{owner}/{repo}/branches"

die() { echo "code-host github.sh: $1" >&2; exit "${2:-$EXIT_USAGE}"; }

usage() {
  echo "usage: github.sh open-item | open | merge ID --expected-head SHA | revert SHA | create NAME ACCOUNT VISIBILITY | protect BRANCH..." >&2
  exit "$EXIT_USAGE"
}

unset GH_REPO

need_gh() { command -v "$NEED_GH" >/dev/null 2>&1 || die "gh (the GitHub command line) is not installed"; }

config() {   # config KEY: the value of environments.<KEY>.branch from the adapter
  local top common file="" value
  if [ -n "${AGENT_KIT_PROJECT:-}" ] && [ -f "$AGENT_KIT_PROJECT" ]; then
    file="$AGENT_KIT_PROJECT"
  else
    top="$(git rev-parse --show-toplevel 2>/dev/null)" || die "not inside a git repository"
    if [ -f "$top/$ADAPTER_NAME" ]; then
      file="$top/$ADAPTER_NAME"
    else
      common="$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null)" || common=""
      if [ -n "$common" ] && [ -f "$(dirname "$common")/$PRIVATE_DIR/$ADAPTER_NAME" ]; then
        file="$(dirname "$common")/$PRIVATE_DIR/$ADAPTER_NAME"
      fi
    fi
  fi
  [ -n "$file" ] || die "environments.$1.branch: no agent-kit.json (not in AGENT_KIT_PROJECT, the git toplevel or private/)"
  command -v "$NEED_JQ" >/dev/null 2>&1 || die "jq is not installed (this script reads the adapter with it)"
  value="$(jq -r --arg k "$1" '.environments[$k].branch // empty' "$file" 2>/dev/null)" || value=""
  [ -n "$value" ] || die "environments.$1.branch is not set in $file"
  printf '%s\n' "$value"
}

open_number() {   # open_number FIELD DEV PROD: FIELD of the first open request from DEV into PROD, or nothing
  gh pr list --head "$2" --base "$3" --state "$STATE_OPEN" --json "$1" --jq ".[0].$1 // empty"
}

need_text="stdin needs the title on the first line and the description after it (kit-docs/change-requests.md)"

# read_text: the change request's title and description from stdin into `title` and `body`, both empty when stdin gives
# nothing. Text without a title on its first line, or without a description after it, is exit 2.
read_text() {
  local raw=""
  [ -t 0 ] || raw="$(cat)"
  raw="${raw//$'\r'/}"
  title=""; body=""
  [[ "$raw" =~ [^[:space:]] ]] || return 0
  title="${raw%%$'\n'*}"
  [ "$title" = "$raw" ] || body="$(printf '%s\n' "${raw#*$'\n'}" | sed '/[^[:space:]]/,$!d')"
  [[ "$title" =~ [^[:space:]] && "$body" =~ [^[:space:]] ]] || die "$need_text"
}

publish() {   # publish BASE HEAD URL: open the request, or write the new text over the one open at URL; print its link
  local url="$3"
  if [ -z "$url" ]; then
    url="$(printf '%s\n' "$body" | gh pr create --base "$1" --head "$2" --title "$title" --body-file -)"
  elif [ -n "$title" ]; then
    printf '%s\n' "$body" | gh pr edit "$url" --title "$title" --body-file - >/dev/null
  fi
  [ -z "$title" ] || echo "text: written"
  printf '%s\n' "$url"
}

# The protection to set. The four fields GitHub requires are null or false, so no review or check is demanded.
readonly PROTECTION_BODY='{"required_status_checks":null,"enforce_admins":false,"required_pull_request_reviews":null,"restrictions":null,"allow_force_pushes":false,"allow_deletions":false}'
readonly PROTECTION_OK='(.allow_force_pushes.enabled // false) == false and (.allow_deletions.enabled // false) == false'

protect_branch() {   # protect_branch BRANCH: no force push, no deletion; a good protection already there is kept
  local current
  if current="$(gh api "$PROTECTION_API/$1/protection" 2>/dev/null)" && jq -e -s "length == 1 and (.[0] | $PROTECTION_OK)" <<<"$current" >/dev/null 2>&1; then return 0; fi
  printf '%s\n' "$PROTECTION_BODY" | gh api -X PUT "$PROTECTION_API/$1/protection" --input - >/dev/null ||
    die "gh could not protect $1 (a private repository on a free personal account needs GitHub Pro, a team plan, or to be public)" "$EXIT_FAILED"
}

# A landing in a headless loop is refused. In a Codex, Grok or Antigravity session the kit's owner-word reads whether the owner
# typed the word there; without the kit it is refused too. Every kit found is asked and each has to agree: a folder that the
# command names in a variable adds a check and takes none away. The tool is found by its process as well as its variables.
# account_home: the account's own folder, whatever HOME and PATH say. ~ alone follows HOME in some versions of bash, ~NAME in none.
account_home() {
  local id=/usr/bin/id name account=""
  [ -x "$id" ] || id=id
  name="$("$id" -un 2>/dev/null)" || name=""
  case "$name" in ''|*[!A-Za-z0-9._-]*) ;; *) eval "account=~$name" ;; esac
  case "$account" in /*) printf '%s' "$account" ;; *) printf '%s' "$HOME" ;; esac
}
agent_above() {
  local p="$$" line name
  while [ "$p" -gt 1 ]; do
    line="$(ps -o ppid=,args= -p "$p" 2>/dev/null)" && [ -n "$line" ] || return 0   # cannot tell: as if there is one
    read -r p name <<<"$line"
    set -f
    # shellcheck disable=SC2086  # the words of the command line
    set -- $name
    set +f
    case "${1:-}" in */claude/versions/*) return 1 ;; esac
    for name in "${1:-}" "${2:-}"; do
      case "${name##*/}" in claude) return 1 ;; codex|codex.js|grok|agy) return 0 ;; esac   # Claude Code has its own hook
    done
  done
  return 1
}
owner_word() {   # owner_word COMMAND [ARGS...]
  local home account dir seen=" "
  account="$(account_home)"
  for home in "$account/.claude" "$account/.codex" "$account/.grok" "$account/.gemini/config" "${CLAUDE_CONFIG_DIR:-}" \
      "${CODEX_HOME:-$HOME/.codex}" "${GROK_HOME:-$HOME/.grok}" "$HOME/.claude" "$HOME/.gemini/config"; do
    [ -n "$home" ] && [ -x "$home/kit-bin/landing/owner-word" ] || continue
    dir="$(cd -P "$home/kit-bin/landing" && pwd -P)" || continue
    case "$seen" in *" $dir "*) continue ;; esac
    seen="$seen$dir "
    "$home/kit-bin/landing/owner-word" "$@" || return 1
  done
  [ "$seen" = " " ] || return 0
  [ "${AGENT_KIT_LOOP:-}" = 1 ] || [ "${GROK_AGENT:-}" = 1 ] || [ -n "${CODEX_THREAD_ID:-}${CODEX_SANDBOX:-}${GROK_SESSION_ID:-}${ANTIGRAVITY_CONVERSATION_ID:-}" ] || agent_above || return 0
  echo "the owner must land outside Codex, Grok, Antigravity and the headless loop (no kit here that can read the owner's word, and an agent runs this or ps cannot show that none does)" >&2
  return 1
}
if [ "${1:-}" = merge ] && ! why="$(owner_word code-host "$@" 2>&1)"; then
  printf '%s: %s\n' "${0##*/}" "${why:-the owner must land}" >&2
  exit 1
fi

cmd="${1:-}"
[ $# -eq 0 ] || shift

case "$cmd" in
  "$CMD_OPEN_ITEM")
    dev="$(config "$ENV_DEV")"; prod="$(config "$ENV_PROD")"
    branch="$(git symbolic-ref --short -q HEAD)" || die "HEAD is not on a branch; run open-item from the item's branch"
    [ "$branch" != "$dev" ] && [ "$branch" != "$prod" ] ||
      die "you are on '$branch'; run open-item from the item's branch, not the dev or the production branch"
    need_gh
    git remote get-url "$REMOTE" >/dev/null 2>&1 || die "the project has no remote named origin" "$EXIT_FAILED"
    read_text
    existing="$(open_number "$FIELD_URL" "$branch" "$dev")"
    [ -n "$existing$title" ] || die "$need_text"
    git push -q "$REMOTE" "HEAD:refs/heads/$branch" || die "could not push $branch to origin" "$EXIT_FAILED"
    publish "$dev" "$branch" "$existing"
    ;;

  "$CMD_OPEN")
    dev="$(config "$ENV_DEV")"; prod="$(config "$ENV_PROD")"
    need_gh
    read_text
    existing="$(open_number "$FIELD_URL" "$dev" "$prod")"
    [ -n "$existing$title" ] || die "$need_text"
    publish "$prod" "$dev" "$existing"
    ;;

  "$CMD_MERGE")
    [ "$#" -eq "$MERGE_ARG_COUNT" ] && [[ "$1" =~ ^[1-9][0-9]*$ ]] && [ "$2" = --expected-head ] &&
      [[ "$3" =~ $FULL_COMMIT_SHA ]] || die "usage: github.sh merge ID --expected-head SHA"
    number="$1"; expected="$3"
    dev="$(config "$ENV_DEV")"; prod="$(config "$ENV_PROD")"
    need_gh
    requests="$(gh pr list --head "$dev" --base "$prod" --state open --json number,headRefOid,headRefName,baseRefName,state)" ||
      die "gh could not list pull requests" "$EXIT_FAILED"
    jq -e --argjson id "$number" --arg head "$expected" --arg dev "$dev" --arg prod "$prod" \
      -s 'length == 1 and any(.[0][]; .number == $id and .headRefOid == $head and .headRefName == $dev and .baseRefName == $prod and .state == "OPEN")' \
      <<<"$requests" >/dev/null || die "request #$number is not open from $dev into $prod at the reviewed head" "$EXIT_FAILED"
    gh pr merge "$number" --merge --match-head-commit "$expected" >&2 || die "gh could not merge request #$number" "$EXIT_FAILED"
    done_json="$(gh pr view "$number" --json state,mergeCommit,headRefOid)" ||
      die "gh could not read the merged request" "$EXIT_FAILED"
    jq -er --arg sha_pattern "$FULL_COMMIT_SHA" --arg head "$expected" -s 'select(length == 1) | .[0] | select(.state == "MERGED" and .headRefOid == $head) | .mergeCommit.oid |
      select(type == "string" and test($sha_pattern)) | "merged " + .' <<<"$done_json" ||
      die "request #$number has no confirmed merge commit for the reviewed head" "$EXIT_FAILED"
    ;;

  "$CMD_REVERT")
    sha="${1:-}"
    case "$sha" in '' | *[!0-9a-fA-F]*) die "revert needs the release merge commit as a hex sha, got '$sha'" ;; esac
    prod="$(config "$ENV_PROD")"
    need_gh
    git remote get-url "$REMOTE" >/dev/null 2>&1 || die "the project has no remote named origin" "$EXIT_FAILED"
    commit="$(git rev-parse --verify -q "$sha^{commit}")" || die "$sha is not a commit here" "$EXIT_FAILED"
    parent="$(git rev-parse --verify -q "$commit^1")" || die "$sha has no parent to go back to" "$EXIT_FAILED"
    git fetch -q "$REMOTE" "$prod" 2>/dev/null || true
    if tip="$(git rev-parse --verify -q "refs/remotes/$REMOTE/$prod^{commit}")"; then :
    else tip="$(git rev-parse --verify -q "refs/heads/$prod^{commit}")" || die "the production branch '$prod' does not exist here" "$EXIT_FAILED"
    fi
    git merge-base --is-ancestor "$commit" "$tip" || die "$sha is not on $prod; give the merge commit of a release on it"
    rc=0; tree="$(git merge-tree --write-tree --merge-base="$commit" "$tip" "$parent")" || rc=$?
    [ "$rc" -ne "$MERGE_TREE_CONFLICT" ] || die "undoing $sha conflicts with $prod; revert it by hand" "$EXIT_FAILED"
    [ "$rc" -eq 0 ] || die "git merge-tree failed (exit $rc); revert needs git 2.40 or newer" "$EXIT_FAILED"
    tree="${tree%%$'\n'*}"
    [ "$tree" != "$(git rev-parse "$tip^{tree}")" ] || die "undoing $sha changes nothing on $prod (already reverted?)"
    short="$(git rev-parse --short "$commit")"
    branch="$REVERT_BRANCH_PREFIX$short-$(date -u "$UTC_STAMP")"
    new="$(git commit-tree "$tree" -p "$tip" -m "revert: release $short")"
    git push -q "$REMOTE" "$new:refs/heads/$branch" || die "could not push $branch to origin" "$EXIT_FAILED"
    gh pr create --base "$prod" --head "$branch" --title "revert: release $short" \
      --body "Undoes the release merge $commit on $prod."
    ;;

  "$CMD_CREATE")
    [ $# -eq "$CREATE_ARGS" ] || die "create takes NAME ACCOUNT VISIBILITY, got $# arguments"
    name="$1"; account="$2"; visibility="$3"
    case "$visibility" in "$VISIBILITY_PRIVATE" | "$VISIBILITY_PUBLIC") ;; *) die "visibility must be private or public, got '$visibility'" ;; esac
    [[ "$name" =~ $REPO_NAME_PATTERN ]] || die "create: '$name' is not a repository name (letters, digits, '.', '_' and '-')"
    [[ "$account" =~ $ACCOUNT_PATTERN ]] || die "create: '$account' is not an account name (letters, digits and '-', or me)"
    need_gh
    top="$(git rev-parse --show-toplevel 2>/dev/null)" || die "not inside a git repository"
    ! git remote get-url "$REMOTE" >/dev/null 2>&1 || die "this repository already has a remote named origin; create does not replace it" "$EXIT_FAILED"
    repo="$account/$name"
    [ "$account" != "$ACCOUNT_ME" ] || repo="$name"
    gh repo create "$repo" "--$visibility" --source "$top" --remote "$REMOTE" || exit "$EXIT_FAILED"
    ;;

  "$CMD_PROTECT")
    [ $# -ge 1 ] || die "protect needs at least one branch name"
    need_gh
    for branch in "$@"; do
      protect_branch "$branch"
      echo "protected: $branch"
    done
    ;;

  *) usage ;;
esac
