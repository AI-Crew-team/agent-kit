#!/usr/bin/env bash
# code-hosts/gitlab.sh: a code-host adapter over GitLab merge requests, with the `glab` command. Copy it into your project as
# scripts/code-host.sh and point the `code_host.*` keys in agent-kit.json at it. The contract is `project-adapter.md`.
#
# What it does
#   Run it with `bash` from inside your project's git repository. `glab` acts on that repository (its `origin` remote, gitlab.com
#   or a self-managed host). Merge requests and the protected branches go through `glab api` and the project path `:fullpath`.
#   The dev and production branches come from `environments.dev.branch` and `environments.prod.branch` in the adapter.
#
# The title and the description
#   `open-item` and `open` read them from stdin: the title on the first line, then the description
#   (`kit-docs/change-requests.md`). With no request open, both are required: otherwise exit 2, nothing pushed or created.
#   With one open, text on stdin replaces its title and description, and no text leaves them. When they were written,
#   a line `text: written` comes before the link.
#
# Commands (the same as github.sh, over merge requests)
#   open-item     run from the item's branch: push it to `origin` (never forced) and open a merge request from it into the dev
#                 branch, then print its URL. If one is open, the push updates it: write the new text over its old, print its URL.
#                 Refuses the dev and the production branch. Needs a remote `origin`.
#   open          open a merge request from the dev branch into the production branch and print its URL. If one is open, write
#                 the new text over its old and print its URL.
#   merge ID --expected-head SHA
#                 merge the open merge request from the dev branch into the production branch as a merge commit (`squash=false`).
#                 Fails when none is open.
#   revert SHA    SHA is the merge commit of a release on the production branch. Pushes a new branch `revert-<short sha>-<UTC time>`
#                 holding one commit that undoes SHA (built with `git merge-tree`, so no checkout changes), and opens a merge
#                 request from it into the production branch. Needs git 2.40 or newer. Refuses (exit 2, before any push) a SHA that
#                 is not on the production branch and a revert that would change nothing.
#   create NAME ACCOUNT VISIBILITY
#                 `glab repo create NAME --group ACCOUNT --private|--public --defaultBranch main`, and `origin` is left set on the
#                 repository you run it in. ACCOUNT is the group (subgroups as group/subgroup), or the word `me` for the signed-in
#                 personal namespace. VISIBILITY is `private` or `public` (never `internal`). It does not push. Refuses when
#                 `origin` already exists.
#   protect BRANCH...
#                 protect each branch through the protected branches API: nobody force pushes it (allow_force_push=false), pushes
#                 and merges need the Maintainer role (access level 40). Prints `protected: BRANCH` for each. A branch that is
#                 already protected is not an error (GitLab protects a project's default branch itself); one that allows force
#                 pushes gets allow_force_push=false. No BRANCH is exit 2. Exit 1 when the host refuses.
#
# What was confirmed from the docs (19 Dec 2026), and what was not
#   Confirmed. `glab repo create [path]`: -g/--group sets the namespace, -p/--private, -P/--public, --internal, --defaultBranch,
#   --remoteName (default origin), -n/--name. https://docs.gitlab.com/cli/repo/create/
#   Confirmed. `glab api ENDPOINT`: -X/--method (POST when parameters are given), -f/--raw-field, -F/--field (typed: true, false,
#   numbers), --input FILE|- (raw JSON body), placeholder `:fullpath` for the current project. https://docs.gitlab.com/cli/api/
#   Confirmed. POST /projects/:id/protected_branches takes name, push_access_level, merge_access_level (0 none, 30 developer,
#   40 maintainer), allow_force_push (default false); success 201, already protected 409. GET .../protected_branches/:name
#   returns allow_force_push. PATCH .../protected_branches/:name takes allow_force_push. https://docs.gitlab.com/api/protected_branches/
#   Confirmed. A project's default branch is protected by default (maintainers push and merge, no force push).
#   https://docs.gitlab.com/user/project/repository/branches/default/
#   NOT confirmed. Whether `glab repo create` adds `origin` when run inside an existing repository (the docs are silent; the
#   `--remoteName` text suggests it does, so this script checks and, if `origin` is missing, adds it from the project's ssh_url_to_repo).
#   Whether `glab repo create` prompts without a terminal. Whether `[path]` takes GROUP/NAME (this script uses --group). Whether
#   `:fullpath` is URL-encoded inside a path (the glab docs use it that way: `projects/:fullpath/releases`). The exit code of
#   `glab api` on an HTTP error (this script treats any non-zero exit as a failure and the GET of an unprotected branch as "not
#   protected yet"). The 409 message text (the script does not read it).
#
# The adapter (agent-kit.json)
#   `$AGENT_KIT_PROJECT` when it names a file, else `agent-kit.json` at the git toplevel, else `private/agent-kit.json`
#   in the main worktree (the folder holding the git common dir). Needs `jq`.
#
# Exit codes
#   0  done.
#   1  `create`: the repository already has a remote `origin`, or `glab` failed. `open-item`: no remote `origin`, or the push was
#      rejected. `merge`: no open merge request. `revert`: SHA is not a commit, the revert conflicts, git is too old, or the push
#      failed. `protect`: the host refused. Or a `glab` command failed (its own message is shown).
#   2  it could not decide: no command or an unknown one, a title or a description missing from stdin, `open-item` from a detached
#      HEAD or the dev or production branch, SHA missing or not hex, `create` with other than three arguments, a NAME or ACCOUNT with
#      characters a name cannot hold, a VISIBILITY other than `private` or `public`, `protect` with no branch, `glab` or `jq`
#      missing, a missing key in the adapter, `revert` of a SHA that is not on the production branch or whose undo changes nothing.
#
# Never
#   Squashes, rebases or forces. Deletes a branch or any other ref. Closes a merge request. Pushes the dev or the production
#   branch (`revert` pushes only its new branch, `open-item` only the item's branch, `create` and `protect` nothing). Changes the
#   caller's checkout, branches or files; the one change is that `create` adds `origin` to the repository's own git config.
#   Targets another project: it never names one, and it unsets `GITLAB_REPO` before any `glab` call.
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
readonly NEED_GLAB="glab"
readonly REMOTE="origin"
readonly ENV_DEV="dev"
readonly ENV_PROD="prod"
readonly FIELD_URL="web_url"
readonly FIELD_IID="iid"
readonly STATE_OPEN="opened"
readonly PROJECT_API="projects/:fullpath"
readonly DEFAULT_BRANCH="main"
readonly ACCESS_MAINTAINER=40
readonly CMD_PROTECT="protect"
readonly ACCOUNT_ME="me"
readonly VISIBILITY_PRIVATE="private"
readonly VISIBILITY_PUBLIC="public"
readonly REPO_NAME_PATTERN='^[A-Za-z0-9._][A-Za-z0-9._-]*$'
readonly ACCOUNT_PATTERN='^[A-Za-z0-9][A-Za-z0-9._-]*(/[A-Za-z0-9][A-Za-z0-9._-]*)*$'
readonly REVERT_BRANCH_PREFIX="revert-"
readonly UTC_STAMP="+%Y%m%d%H%M%S"
readonly CMD_OPEN_ITEM="open-item"
readonly CMD_OPEN="open"
readonly CMD_MERGE="merge"
readonly CMD_REVERT="revert"
readonly CMD_CREATE="create"

die() { echo "code-host gitlab.sh: $1" >&2; exit "${2:-$EXIT_USAGE}"; }

usage() {
  echo "usage: gitlab.sh open-item | open | merge ID --expected-head SHA | revert SHA | create NAME ACCOUNT VISIBILITY | protect BRANCH..." >&2
  exit "$EXIT_USAGE"
}

unset GITLAB_REPO

need_glab() { command -v "$NEED_GLAB" >/dev/null 2>&1 || die "glab (the GitLab command line) is not installed"; }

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

mr_list() {   # mr_list DEV PROD: the open merge requests from SRC into TGT, as JSON
  glab api -X GET "$PROJECT_API/merge_requests" -f state="$STATE_OPEN" -f source_branch="$1" -f target_branch="$2"
}

open_number() {   # open_number FIELD SRC TGT: FIELD of the first open merge request from SRC into TGT, or nothing
  local list
  list="$(mr_list "$2" "$3")" || die "glab could not list merge requests" "$EXIT_FAILED"
  jq -r --arg f "$1" '.[0][$f] // empty' <<<"$list"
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

publish() {   # publish BASE HEAD IID URL: open the request, or write the new text over the one open (IID); print its link
  local iid="$3" url="$4" made
  if [ -z "$iid" ]; then
    made="$(glab api -X POST "$PROJECT_API/merge_requests" -f source_branch="$2" -f target_branch="$1" -f title="$title" -f description="$body")" ||
      die "glab could not open the merge request" "$EXIT_FAILED"
    url="$(jq -r --arg f "$FIELD_URL" '.[$f] // empty' <<<"$made")"
  elif [ -n "$title" ]; then
    glab api -X PUT "$PROJECT_API/merge_requests/$iid" -f title="$title" -f description="$body" >/dev/null ||
      die "glab could not update the merge request" "$EXIT_FAILED"
  fi
  [ -z "$title" ] || echo "text: written"
  printf '%s\n' "$url"
}

protect_branch() {   # protect_branch BRANCH: no force push, push and merge for maintainers only; already protected is fine
  local path="$PROJECT_API/protected_branches" current
  if current="$(glab api -X GET "$path/$1" 2>/dev/null)"; then
    if [ "$(jq -r '.allow_force_push // false' <<<"$current")" = true ]; then
      glab api -X PATCH "$path/$1" -F allow_force_push=false >/dev/null || die "glab could not protect $1" "$EXIT_FAILED"
    fi
    return 0
  fi
  glab api -X POST "$path" -f name="$1" -F allow_force_push=false -F push_access_level="$ACCESS_MAINTAINER" \
    -F merge_access_level="$ACCESS_MAINTAINER" >/dev/null || die "glab could not protect $1" "$EXIT_FAILED"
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
    need_glab
    git remote get-url "$REMOTE" >/dev/null 2>&1 || die "the project has no remote named origin" "$EXIT_FAILED"
    read_text
    existing="$(open_number "$FIELD_IID" "$branch" "$dev")"
    [ -n "$existing$title" ] || die "$need_text"
    git push -q "$REMOTE" "HEAD:refs/heads/$branch" || die "could not push $branch to origin" "$EXIT_FAILED"
    publish "$dev" "$branch" "$existing" "$(open_number "$FIELD_URL" "$branch" "$dev")"
    ;;

  "$CMD_OPEN")
    dev="$(config "$ENV_DEV")"; prod="$(config "$ENV_PROD")"
    need_glab
    read_text
    existing="$(open_number "$FIELD_IID" "$dev" "$prod")"
    [ -n "$existing$title" ] || die "$need_text"
    publish "$prod" "$dev" "$existing" "$(open_number "$FIELD_URL" "$dev" "$prod")"
    ;;

  "$CMD_MERGE")
    [ "$#" -eq "$MERGE_ARG_COUNT" ] && [[ "$1" =~ ^[1-9][0-9]*$ ]] && [ "$2" = --expected-head ] &&
      [[ "$3" =~ $FULL_COMMIT_SHA ]] || die "usage: gitlab.sh merge ID --expected-head SHA"
    number="$1"; expected="$3"
    dev="$(config "$ENV_DEV")"; prod="$(config "$ENV_PROD")"
    need_glab
    requests="$(mr_list "$dev" "$prod")" || die "glab could not list merge requests" "$EXIT_FAILED"
    jq -e --argjson id "$number" --arg head "$expected" \
      -s 'length == 1 and any(.[0][]; .iid == $id and .sha == $head)' <<<"$requests" >/dev/null ||
      die "request !$number is not open from $dev into $prod at the reviewed head" "$EXIT_FAILED"
    done_json="$(glab api -X PUT "$PROJECT_API/merge_requests/$number/merge" -F squash=false -f sha="$expected")" ||
      die "glab could not merge request !$number" "$EXIT_FAILED"
    jq -er --arg sha_pattern "$FULL_COMMIT_SHA" -s 'select(length == 1) | .[0] | select(.state == "merged") | .merge_commit_sha |
      select(type == "string" and test($sha_pattern)) | "merged " + .' <<<"$done_json" ||
      die "request !$number has no confirmed merge commit for the reviewed head" "$EXIT_FAILED"
    ;;

  "$CMD_REVERT")
    sha="${1:-}"
    case "$sha" in '' | *[!0-9a-fA-F]*) die "revert needs the release merge commit as a hex sha, got '$sha'" ;; esac
    prod="$(config "$ENV_PROD")"
    need_glab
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
    made="$(glab api -X POST "$PROJECT_API/merge_requests" -f source_branch="$branch" -f target_branch="$prod" \
      -f title="revert: release $short" -f description="Undoes the release merge $commit on $prod.")" ||
      die "glab could not open the merge request" "$EXIT_FAILED"
    jq -r --arg f "$FIELD_URL" '.[$f] // empty' <<<"$made"
    ;;

  "$CMD_CREATE")
    [ $# -eq "$CREATE_ARGS" ] || die "create takes NAME ACCOUNT VISIBILITY, got $# arguments"
    name="$1"; account="$2"; visibility="$3"
    case "$visibility" in "$VISIBILITY_PRIVATE" | "$VISIBILITY_PUBLIC") ;; *) die "visibility must be private or public, got '$visibility'" ;; esac
    [[ "$name" =~ $REPO_NAME_PATTERN ]] || die "create: '$name' is not a repository name (letters, digits, '.', '_' and '-')"
    [[ "$account" =~ $ACCOUNT_PATTERN || "$account" = "$ACCOUNT_ME" ]] || die "create: '$account' is not a group name (letters, digits, '.', '_' and '-', subgroups as group/subgroup, or me)"
    need_glab
    top="$(git rev-parse --show-toplevel 2>/dev/null)" || die "not inside a git repository"
    ! git remote get-url "$REMOTE" >/dev/null 2>&1 || die "this repository already has a remote named origin; create does not replace it" "$EXIT_FAILED"
    group=(); [ "$account" = "$ACCOUNT_ME" ] || group=(--group "$account")
    (cd "$top" && glab repo create "$name" ${group[@]+"${group[@]}"} "--$visibility" --defaultBranch "$DEFAULT_BRANCH" --remoteName "$REMOTE") || exit "$EXIT_FAILED"
    if ! git remote get-url "$REMOTE" >/dev/null 2>&1; then   # glab did not add it: take the project's own address
      owner="$account"; [ "$account" != "$ACCOUNT_ME" ] || owner="$(glab api user --jq .username)" || exit "$EXIT_FAILED"
      address="$(glab api "projects/$(jq -rn --arg p "$owner/$name" '$p | @uri')" --jq .ssh_url_to_repo)" || exit "$EXIT_FAILED"
      git remote add "$REMOTE" "$address"
    fi
    ;;

  "$CMD_PROTECT")
    [ $# -ge 1 ] || die "protect needs at least one branch name"
    need_glab
    for branch in "$@"; do
      protect_branch "$branch"
      echo "protected: $branch"
    done
    ;;

  *) usage ;;
esac
