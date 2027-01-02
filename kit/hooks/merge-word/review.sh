# shellcheck shell=bash
# shellcheck disable=SC2154  # MW_CMD and MW_CWD are run.sh's
# merge-word's second question, after the owner's word or nothing else refused: is what would land the commit the owner was
# shown? run.sh sources it. kit/bin/gates/reviewed keeps that commit and says what it covers; this file only reads the
# command: what pins a merge (lands.pl, the sixth field of a merge), which folder and branch a land command lands, and that a
# merge of a request is one of this repository.
#   - A merge on the host must pin the commit (`--match-head-commit`, `--sha`, a `sha` field, `--expected-head`), and the
#     pinned commit must be covered. What cannot be pinned is refused with the pinned form. The project's own merge command
#     with a pin and no request (/release in plain git) may name the commit of any recorded branch.
#   - `code-host merge --record`: the record's `Head:` was committed no later than the word.
#   - `auto-land --now`: there is an entry for the request; the tool compares the head.
#   - A land command: the branch checked out in its folder. The kit's `catch-up` holds its own commit, so where the hook
#     cannot tell the branch it passes; a project's own command is refused there.

readonly REVIEWED_REL=gates/reviewed
readonly OTHER_COMMIT="the owner approved commit"
readonly PIN_SHA=sha:
readonly PIN_RECORD=record:
readonly PIN_TOOL=tool
readonly PIN_NONE=none:
readonly NO_PROJECT_FOLDER='!'
readonly LAND_TOOL=tool
readonly KIND_OWN=own
readonly RECORD_HEAD_RE='^Head: ([0-9a-f]{40})$'
readonly SHA_PLACE='<sha>'
readonly REQUEST_PLACE='<number>'
readonly REPO_HOW="run it from the repository's folder"
readonly OWN_HOW="Run it on its own from the branch's folder, as a separate call."
readonly REPO_VALUE_RE='(^|[[:space:];&|(])(GH_REPO|GITLAB_REPO)=["'\'']?([^"'\''[:space:];&|)]+)'
readonly REPO_VALUE_GROUP=3

# The commits the owner named in the approval, split by spaces: what merges has to be each of them. Set by review_reason for
# the latest message and by grants.sh for an earlier one.
REVIEW_COMMITS=""
readonly COMMIT_RE='[0-9a-fA-F]{7}'
readonly COMMITS_OPT=--commits
# Set by grants.sh for an approval of an earlier message that holds only the commit recorded by then (reviewed --strict).
REVIEW_STRICT=""
# Set by grants.sh for every approval of an earlier message: what would merge is held to the commit covered then.
REVIEW_GRANT=""
# shellcheck disable=SC2086  # an empty REVIEW_STRICT is no argument
reviewed_in() { local dir="$1"; shift; (cd "$dir" && "$HERE/$KIT_BIN_REL/$REVIEWED_REL" "$@" $REVIEW_STRICT); }   # reviewed_in DIR ARGS...
in_repository() { [ -d "$1" ] && git -C "$1" rev-parse --git-dir >/dev/null 2>&1; }
branch_of() { git -C "$1" symbolic-ref --short -q HEAD; }

# Exit 0 when the repository NAMED by the command (or by a link in REF) is not one request NUMBER of folder DIR is known
# in (other_repo, in request.sh).
foreign_request() {   # foreign_request DIR REF NUMBER NAMED
  local named="$4" name
  if [ "$named" = "$UNKNOWN" ]; then
    [[ "$MW_CMD" =~ $REPO_VALUE_RE ]] || return 1
    named="${BASH_REMATCH[$REPO_VALUE_GROUP]}"
    case "$named" in *'$'*|*'`'*) return 0 ;; esac
  fi
  # A program that fails here leaves no name, which would read as the folder's own repository: the whole check ends instead.
  name="$(link_repo "$2")" || exit 1
  [ -n "$name" ] || name="$(repo_name "$named")" || exit 1
  [ -n "$name" ] || return 1
  other_repo "$1" "$3" "$name"
}

# Prints why commit SHA is not the one the owner named, nothing when it is or they named none. An empty SHA is a
# commit the hook cannot tell.
other_commit() {   # other_commit SHA
  local named
  [ -n "$REVIEW_COMMITS" ] || return 0
  if [ -z "$1" ]; then printf '%s %s, and the hook cannot tell which commit this merges. Next step, you (the agent): %s' "$OTHER_COMMIT" "$REVIEW_COMMITS" "$OWN_HOW"; return 0; fi
  for named in $REVIEW_COMMITS; do
    [ "${1#"$named"}" = "$1" ] || continue
    printf '%s %s, and this merges %s. %s %s' "$OTHER_COMMIT" "$named" "$1" "$NEXT_AGENT" "$ASK_ONCE"
    return 0
  done
}

# The commits the owner's latest message of TRANSCRIPT approves. Exit 1 when it cannot be read.
latest_commits() {   # latest_commits TRANSCRIPT
  local message commits
  message="$(owner_last_message "$1")"
  [[ "$message" =~ $COMMIT_RE ]] || return 0
  commits="$(LP="$LINK_PERL" perl "$HERE/$WORDS_READER" "$COMMITS_OPT" <<<"$message")" || return 1
  printf '%s' "${commits//$'\n'/ }"
}

# How to name the merged commit, per what pins nothing.
pinned_form() {   # pinned_form WHAT REF SHA
  local what="$1" ref="${2:-}" sha="$3"
  [ "$ref" != "$UNKNOWN" ] || ref="$REQUEST_PLACE"
  case "$what" in
    gh) printf 'name the commit: gh pr merge %s--match-head-commit %s' "${ref:+$ref }" "$sha" ;;
    gh-auto) printf -- '--auto merges whatever arrives later: wait for the checks and run gh pr merge %s--match-head-commit %s' "${ref:+$ref }" "$sha" ;;
    glab) printf 'name the commit: glab mr merge %s--sha %s' "${ref:+$ref }" "$sha" ;;
    glab-auto) printf 'auto-merge set this way takes whatever arrives later: run glab mr merge %s--sha %s' "${ref:+$ref }" "$sha" ;;
    push) printf 'a push option that merges cannot name a commit: push without it, then run glab mr merge %s --sha %s' "$REQUEST_PLACE" "$sha" ;;
    api) printf 'send the commit with the call, not in an --input file: add -f sha=%s' "$sha" ;;
    graphql) printf 'write the commit into the query itself, for each mutation: expectedHeadOid: "%s" (GitLab: sha)' "$sha" ;;
    http) printf 'send the commit in the body of the call: "sha": "%s"' "$sha" ;;
    record) printf 'the --record file is written or named again in this line: write it in one call, then run the merge in the next' ;;
    xargs) printf 'xargs adds arguments the hook cannot read: run the merge on its own, with --match-head-commit %s (gh) or --sha %s (glab)' "$sha" "$sha" ;;
    front) printf 'name what was reviewed: --record <playtest.md>, or --outside-workflow --expected-head %s' "$sha" ;;
    *) printf 'name the commit: --expected-head %s' "$sha" ;;
  esac
}

# Prints why the merge of one request is refused, nothing when it may run.
merge_review() {   # merge_review KIND REF REPO RUNS_IN PIN WORD
  local kind="$1" ref="$2" repo="$3" dir="$4" pin="$5" word="$6" number="" branch="" sha pins out head file
  local -a select
  [ -n "$dir" ] || dir="$MW_CWD"
  [ "$pin" != "$PIN_TOOL" ] || [ "$dir" != "$UNKNOWN" ] || { other_commit ""; return 0; }
  [ "$dir" != "$NO_PROJECT_FOLDER" ] || { printf -- 'auto-land --project names no project folder here. Next step, you (the agent): %s' "$REPO_HOW"; return 0; }
  in_repository "$dir" || { printf 'the hook cannot tell which repository the request is in. Next step, you (the agent): %s' "$REPO_HOW"; return 0; }
  [ -z "$ref" ] || number="$(request_number "$ref")"
  ! foreign_request "$dir" "$ref" "$number" "$repo" || { printf 'the request is in another repository than this folder. Next step, you (the agent): %s' "$REPO_HOW"; return 0; }
  # The project's own merge command with a pin and no request (/release in plain git): whichever branch was recorded.
  if [ -z "$ref" ] && [ "$kind" = "$KIND_OWN" ] && [ "${pin#"$PIN_SHA"}" != "$pin" ]; then select=(--any)
  elif [ -z "$ref" ]; then
    if branch="$(branch_of "$dir")"; then select=(--branch "$branch"); else select=(--any); fi
  elif [ "$ref" = "$UNKNOWN" ]; then select=(--any)
  elif [ -n "$number" ]; then select=(--cr "$number")
  else
    select=(--branch "$ref")
    # A branch with no record of its own, such as a remote one: the record of its item.
    if ! reviewed_in "$dir" show "${select[@]}" >/dev/null 2>&1 && branch="$(item_from_name "$ref")"; then select=(--item "$branch"); fi
  fi
  case "$pin" in
    "$PIN_TOOL")
      [ "$ref" != "$UNKNOWN" ] || { [ -z "$REVIEW_GRANT" ] || printf 'the hook cannot tell which request this merges. Next step, you (the agent): write its number out and run it again'; [ -n "$REVIEW_GRANT" ] || other_commit ""; return 0; }
      sha="$(reviewed_in "$dir" show "${select[@]}" --word "$word" --head 2>/dev/null)" || {
        printf 'no reviewed commit is recorded for request %s. Next step, you (the agent): record the commit with kit-bin/gates/reviewed set --branch <branch> --cr %s and run the same command again. Do not ask the owner: their word still holds when the commit is older than it' "$ref" "$ref"; return 0; }
      if [ -n "$REVIEW_COMMITS" ]; then
        sha="$(REVIEW_STRICT=""; reviewed_in "$dir" show "${select[@]}" --head 2>/dev/null)" || sha=""
        out="$(other_commit "$sha")"
        [ -z "$out" ] || { printf '%s' "$out"; return 0; }
      fi
      # The tool merges the newest recorded commit: an earlier approval covers it only when that is the one it was given for.
      # The tool itself compares with the latest message's time, which is later than this approval.
      if [ -n "$REVIEW_GRANT$GRANT_WORD_AT" ] && ! { sha="$(REVIEW_STRICT=""; reviewed_in "$dir" show "${select[@]}" --head 2>/dev/null)" &&
          reviewed_in "$dir" check --rev "$sha" "${select[@]}" --word "$word" >/dev/null 2>&1; }; then
        printf 'request %s holds another commit than the one the owner approved. Next step, you (the agent): ask once more for this request, with the question kit-bin/host/code-host ask prints' "$ref"
      fi ;;
    "$PIN_RECORD"*)
      file="${pin#"$PIN_RECORD"}"
      head=""
      if [ -r "$file" ]; then while IFS= read -r out; do [[ "$out" =~ $RECORD_HEAD_RE ]] && head="${BASH_REMATCH[1]}"; done <"$file"; fi
      [ -n "$head" ] || { printf 'the --record file cannot be read, or has no Head: line. Next step, you (the agent): write it first, in its own call'; return 0; }
      out="$(other_commit "$head")"
      [ -z "$out" ] || { printf '%s' "$out"; return 0; }
      if [ -n "$REVIEW_GRANT" ]; then
        out="$(reviewed_in "$dir" check --rev "$head" "${select[@]}" --word "$word" 2>&1)" || printf '%s' "$out"
      else out="$(REVIEW_STRICT=""; reviewed_in "$dir" made-before --rev "$head" --word "$word" 2>&1)" || printf '%s' "$out"; fi ;;
    "$PIN_SHA"*)
      # Split without a program: one that could not start would leave no commit to compare, and the merge would pass.
      pins="${pin#"$PIN_SHA"},"
      while [ -n "$pins" ]; do
        sha="${pins%%,*}" pins="${pins#*,}"
        out="$(other_commit "$sha")"
        [ -z "$out" ] || { printf '%s' "$out"; return 0; }
        out="$(reviewed_in "$dir" check --rev "$sha" "${select[@]}" --word "$word" 2>&1)" && continue
        printf '%s' "${out:-kit-bin/gates/reviewed could not check the pinned commit}"; return 0
      done ;;
    *)
      sha=""
      [ "$ref" = "$UNKNOWN" ] || sha="$(reviewed_in "$dir" show "${select[@]}" --word "$word" --head 2>/dev/null)"
      printf 'the merge names no commit. Next step, you (the agent): '
      pinned_form "${pin#"$PIN_NONE"}" "$ref" "${sha:-$SHA_PLACE}"
      [ -n "$sha" ] || printf ' (the commit you showed the owner, recorded with kit-bin/gates/reviewed set)'
      printf '. Do not ask the owner: their word still holds' ;;
  esac
}

# Prints why one land command is refused, nothing when it may run.
land_review() {   # land_review KIND FOLDER TARGET REWRITTEN WORD
  local kind="$1" dir="$2" target="$3" rewritten="$4" word="$5" branch="" head out
  local -a base=()
  if [ "$dir" != "$UNKNOWN" ] && [ "$rewritten" != 1 ] && in_repository "$dir"; then branch="$(branch_of "$dir")" || branch=""; fi
  head=""
  [ -z "$branch" ] || head="$(git -C "$dir" rev-parse --verify --quiet 'HEAD^{commit}')" || head=""
  if [ -z "$head" ]; then
    { [ "$kind" = "$LAND_TOOL" ] && [ -z "$REVIEW_STRICT$REVIEW_COMMITS" ]; } || printf 'the hook cannot tell which branch this lands (the folder, or what an earlier command of this line leaves checked out), so it cannot compare the commit the owner was shown. Next step, you (the agent): %s' "$OWN_HOW"
    return 0
  fi
  if [ -n "$target" ] && git -C "$dir" show-ref --verify --quiet "$LIB_HEADS_PREFIX$target"; then
    ! git -C "$dir" merge-base --is-ancestor "$head" "$LIB_HEADS_PREFIX$target" || return 0   # nothing to land
    base=(--base "$target")
  fi
  out="$(other_commit "$head")"
  [ -z "$out" ] || { printf '%s' "$out"; return 0; }
  out="$(reviewed_in "$dir" check --rev "$head" --branch "$branch" ${base[@]+"${base[@]}"} --word "$word" 2>&1)" ||
    printf '%s' "${out:-kit-bin/gates/reviewed could not check the commit of $branch}"
}

# review_reason CMD MERGES LANDINGS TRANSCRIPT: the deny for the first merge or land command that is not the reviewed
# commit, or nothing.
review_reason() {
  local cmd="$1" merges="$2" landings="$3" word why="" kind ref repo runs_in pin dir target rewritten REVIEW_COMMITS
  REVIEW_COMMITS="$(latest_commits "$4")" || return 1
  word="${GRANT_WORD_AT:-$(owner_last_time "$4")}"
  while IFS=$'\x1f' read -r kind ref _ repo runs_in pin; do
    [ -n "$kind" ] || continue
    why="$(merge_review "$kind" "$ref" "$repo" "$runs_in" "$pin" "$word")" || return 1
    [ -z "$why" ] || { printf 'merge-word: this merges a pull or merge request (%s) and waits: %s.' "${cmd:0:LOG_COMMAND_CHARS}" "${why%.}"; return 0; }
  done <<<"$merges"
  while IFS=$'\x1f' read -r kind dir target rewritten; do
    [ -n "$kind" ] || continue
    why="$(land_review "$kind" "$dir" "$target" "$rewritten" "$word")" || return 1
    [ -z "$why" ] || { printf 'merge-word: the land command (%s) waits: %s.' "${cmd:0:LOG_COMMAND_CHARS}" "${why%.}"; return 0; }
  done <<<"$landings"
}
