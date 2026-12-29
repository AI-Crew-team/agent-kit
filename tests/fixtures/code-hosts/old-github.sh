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
#   merge         merge the open pull request from the dev branch into the production branch as a merge commit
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
#
# The adapter (agent-kit.json)
#   `$AGENT_KIT_PROJECT` when it names a file, else `agent-kit.json` at the git toplevel, else `private/agent-kit.json`
#   in the main worktree (the folder holding the git common dir). Needs `jq`.
#
# Exit codes
#   0  done.
#   1  `create`: the repository already has a remote `origin`. `open-item`: no remote `origin`, or the push was rejected. `merge`: no open pull request. `revert`: SHA is not a commit, the revert conflicts, git is too old, or the push failed. Or a `gh` command
#      failed (its own message is shown).
#   2  it could not decide: no command or an unknown one, a title or a description missing from stdin, `open-item` from a detached HEAD or the dev or production branch, SHA missing or not hex, `create` with other than three arguments, a NAME or ACCOUNT with characters a repository name cannot hold, or a VISIBILITY other than `private` or `public`, `gh` or `jq` missing, a missing key in the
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
readonly FIELD_NUMBER="number"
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

die() { echo "code-host github.sh: $1" >&2; exit "${2:-$EXIT_USAGE}"; }

usage() {
  echo "usage: github.sh open-item | open | merge | revert SHA | create NAME ACCOUNT VISIBILITY" >&2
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
    dev="$(config "$ENV_DEV")"; prod="$(config "$ENV_PROD")"
    need_gh
    number="$(open_number "$FIELD_NUMBER" "$dev" "$prod")"
    [ -n "$number" ] || die "no open pull request from $dev into $prod" "$EXIT_FAILED"
    gh pr merge "$number" --merge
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

  *) usage ;;
esac
