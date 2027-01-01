#!/usr/bin/env bash
# trackers/github.sh: an example tracker adapter: the tracker commands the kit's stages use, over plain GitHub issues, with the `gh` command.
# Copy it into your project and point the `tracker.*` keys in agent-kit.json at it. The contract it follows is `project-adapter.md`.
#
# What it does
#   Run it with `bash` from inside your project's git repository. `gh` acts on that repository.
#   It reads and writes issues through labels: `size:XS size:S size:M size:L size:XL`, `status:backlog status:to-do status:planning
#   status:in-progress status:review status:dev-testing status:ready-for-release status:done`,
#   `severity:bug severity:critical`, and `slice` on every slice it opens.
#
# Commands (N is the issue number: GitHub numbers its issues, so this adapter takes digits only)
#   new [SIZE]        for the owner: read the item from stdin (first line the title, the rest the body) and open an issue
#                     labelled `status:backlog`, and `size:SIZE` when SIZE (XS S M L XL) is given. The body is kept as
#                     written, with no `Part of` line. Prints the new URL, then, on the last line, the new issue's number.
#                     Needs the labels: run `setup-labels` first.
#   show N            print the issue: its title on the first line, then its number, state, `author:`, `written-by:`, a blank
#                     line and the body. `written-by` is `owner` only when the signed-in account wrote the issue and nobody else
#                     edited its title or body, `other` for another author, else `unknown`. It reads them over the API
#                     (GraphQL), from the host of the issue's own link. Needs `jq`.
#   size N            print the size (XS, S, M, L or XL) from the issue's `size:*` label.
#   create-slice N    read a slice from stdin (first line the title, the rest the brief) and open a new issue
#                     for it, labelled `slice`. The brief is kept as written and a last line `Part of #N` is added. With
#                     gh 2.94 or later it also links the new issue as a sub-issue of N; a failed link only warns.
#                     Prints the new URL, then, on the last line, the new issue's number.
#   create-slice N item  the same for a child item of an XL, without the `slice` label: it is an item of its own.
#   children N        one line per subtask: `<number>\t<open|closed>\t<blockers>\t<title>`. Subtasks are N's sub-issues, in
#                     their order, then every other issue whose body's last line is `Part of #N`, by number. It reads every
#                     page of both (the second over every issue of the repository). The blockers are the numbers of the
#                     body's `After:` line, or `-`. A sub-issue in another repository fails the command.
#   file-bug SEV      SEV is `Bug` or `Critical`. Read a bug from stdin (first line the title, the rest the description)
#                     and open an issue labelled `severity:bug` or `severity:critical`. Prints the new URL, then the number.
#   move N STATUS [--close]
#                     STATUS is one of the repository's `status:*` labels without the prefix, as `statuses` prints them. An
#                     unknown one exits 2 and lists the known ones. Adds `status:STATUS` and removes the issue's old `status:*`
#                     label. `--close` also closes the issue. Without it nothing is closed and a closed issue is reopened,
#                     so the status and GitHub's open or closed state never disagree. `--close` is refused while an open
#                     issue's last `Part of #P` line names N (a slice or a child item); move those first. It reads up to
#                     1000 open issues.
#   statuses          print the `status:*` labels that exist in the repository, one per line, without the prefix. It reads up
#                     to 1000 labels. `setup-labels` creates the default eight (backlog, to-do, planning, in-progress,
#                     review, dev-testing, ready-for-release, done); a project may add its own.
#   check [LAST]      find where statuses and GitHub disagree: an open issue labelled `status:LAST`; an issue closed as
#                     completed with another status label (closed as not planned is fine); an open issue whose parent
#                     (its last `Part of #P` line) is closed; a `slice` whose status differs from its open parent's once
#                     the parent is in review or later. LAST is the status that ends an item and defaults to `done`. One
#                     line each; exit 1 when there is any, 0 and nothing when there is none. Reads up to 1000 issues. A
#                     child item of an XL keeps its own status. Point the optional `tracker.check` key at it.
#   setup-labels      create the sixteen labels above in the repository. Safe to run again. Run it once before the
#                     first `new`, `create-slice`, `move` or `file-bug`.
#
# Exit codes
#   0  done.
#   1  `size`: the issue has no size label (nothing is printed). `move N STATUS --close`: an open child (nothing changes).
#      `check`: it found a disagreement. `new`: the labels are missing (run `setup-labels`). Or a
#      `gh` command failed (its own message is shown).
#   2  it could not decide: no command or an unknown one, N missing or not digits, an unknown status or severity, a
#      `create-slice` second argument other than `item`, a `new` size outside XS S M L XL, an empty
#      title on stdin, two or more size labels on one issue, `gh` not installed.
#      These are all refused before `gh` is called, except two size labels, which are found by reading the issue.
#
# Refuses
#   An N that is not digits, an unknown status, severity or command, a bad `new` size, and an empty item, slice or bug, before
#   any `gh` call.
#
# Never
#   Deletes an issue, a label or anything else. Edits a title or a body. Closes an issue except on `move N STATUS --close`. Reopens an issue except on a `move` without `--close`.
#   Merges or closes a pull request (opening one is `code-hosts/github.sh`). Targets another repository (it never passes
#   `--repo`, and it unsets `GH_REPO` before any `gh` call). Puts text from stdin or an argument into a shell command:
#   the title is one argument and the body goes in through `--body-file -`.
set -eu

readonly EXIT_FAILED=1
readonly EXIT_USAGE=2
readonly MOVE_MAX_ARGS=3
readonly LIST_LIMIT=1000
readonly GH_MIN_MAJOR=2
readonly GH_MIN_MINOR=94
readonly NEED_GH="gh"
readonly STATUS_PREFIX="status:"
readonly SIZE_PREFIX="size:"
readonly SEVERITY_PREFIX="severity:"
readonly SLICE_LABEL="slice"
readonly SLICE_KIND_ITEM="item"
readonly STATUS_NEW="backlog"
readonly DEFAULT_LAST_STATUS="done"
readonly STATE_CLOSED="CLOSED"
readonly STATE_OPEN="open"
readonly STATE_ALL="all"
readonly FLAG_CLOSE="--close"
readonly CHECK_STATUS=1
readonly SIZE_PATTERN='^(XS|S|M|L|XL)$'
readonly SEVERITY_BUG="Bug"
readonly SEVERITY_CRITICAL="Critical"
readonly SEVERITY_LABEL_BUG="bug"
readonly SEVERITY_LABEL_CRITICAL="critical"
readonly CMD_NEW="new"
readonly CMD_SHOW="show"
readonly CMD_SIZE="size"
readonly CMD_CREATE_SLICE="create-slice"
readonly CMD_FILE_BUG="file-bug"
readonly CMD_CHILDREN="children"
readonly PAGE_SIZE=100
readonly CMD_MOVE="move"
readonly CMD_STATUSES="statuses"
readonly CMD_CHECK="check"
readonly CMD_SETUP_LABELS="setup-labels"

die() { echo "tracker github.sh: $1" >&2; exit "${2:-$EXIT_USAGE}"; }

usage() {
  [ -z "${cmd:-}" ] || echo "tracker github.sh: unknown command" >&2
  echo "usage: github.sh new [SIZE] | show N | size N | create-slice N [item] | children N | file-bug Bug|Critical | move N STATUS [--close] | statuses | check [LAST] | setup-labels" >&2
  exit "$EXIT_USAGE"
}

unset GH_REPO

need_gh() { command -v "$NEED_GH" >/dev/null 2>&1 || die "gh (the GitHub command line) is not installed"; }

need_n() {   # need_n VALUE: digits only
  case "${1:-}" in
    '' | *[!0-9]*) die "this adapter takes the issue number (digits only), got '${1:-}'" ;;
  esac
}

# Who wrote the current text: `editor` names the last edit alone and `userContentEdits` every one; a title is renamed apart
# from the body. History cut off counts as not shown.
readonly SHOW_QUERY='query($owner: String!, $name: String!, $number: Int!) {
  viewer { login }
  repository(owner: $owner, name: $name) { issue(number: $number) {
    number title body state author { login } editor { login } lastEditedAt
    userContentEdits(first: 100) { pageInfo { hasNextPage } nodes { editor { login } } }
    timelineItems(first: 100, itemTypes: [RENAMED_TITLE_EVENT]) { pageInfo { hasNextPage } nodes { ... on RenamedTitleEvent { actor { login } } } }
  } } }'
# shellcheck disable=SC2016  # a jq program
readonly SHOW_PRINT='
  def line: gsub("[\\p{Cc}]+"; " ");
  (if has("data") then .data.viewer.login else null end) as $me
  | (if has("data") then .data.repository.issue else . end)
  | (.author.login // "unknown") as $author
  | (if .author.login == null then "unknown"
     elif .author.login != $me then "other"
     elif (.lastEditedAt != null and .editor.login == null) or (.editor != null and .editor.login != $me)
       or (.userContentEdits.pageInfo.hasNextPage // false) or any(.userContentEdits.nodes[]?; .editor.login != $me)
       or (.timelineItems.pageInfo.hasNextPage // false) or any(.timelineItems.nodes[]?; .actor.login != $me) then "unknown"
     else "owner" end) as $by
  | "\(.title | line)\nissue: \(.number)\nstate: \(.state)\nauthor: \($author | line)\nwritten-by: \($by)\n\n\(.body // "")"'
readonly ISSUE_URL_RE='^https://([^/]+)/([^/]+)/([^/]+)/issues/[0-9]+'
# the groups of ISSUE_URL_RE
readonly URL_HOST=1
readonly URL_OWNER=2
readonly URL_NAME=3

# One line per issue of a REST answer, as JSON: what `children` needs of it.
readonly CHILD_PICK='.[] | select(.pull_request == null) | {number, state, title, body, repository_url} | @json'
# Sub-issues first, then the `Part of` issues by number; each once. Reasons in brackets are not blockers.
# shellcheck disable=SC2016  # a jq program
readonly CHILD_PRINT='
  def unbracket: until(test("\\([^()]*\\)") | not; gsub("\\([^()]*\\)"; ""));
  def after: [(.body // "" | split("\n")[]) | select(startswith("After:"))][0] // ""
    | ltrimstr("After:") | unbracket
    | [splits(",|&|\\sand\\s") | capture("^\\s*#?(?<id>[0-9]+)") | .id];
  def last_line: [(.body // "" | split("\n")[]) | sub("\\s+$"; "") | select(. != "")] | last;
  ($subs + ([$all[] | select(last_line == "Part of #\($n)")] | sort_by(.number)))
  | reduce .[] as $i ([]; if any(.[]; .number == $i.number) then . else . + [$i] end)
  | if any(.[]; .repository_url != null and (.repository_url | endswith("/repos/\($repo)") | not))
    then error("a sub-issue lives in another repository, which this adapter cannot name") else . end
  | .[] | "\(.number)\t\(.state | ascii_downcase)\t\(after | if length == 0 then "-" else join(",") end)\t\(.title | gsub("[\\p{Cc}]+"; " "))"'

list_children() {   # list_children N: every page of the sub-issues and of the issues of the repository
  local n="$1" view host repo subs all
  command -v jq >/dev/null 2>&1 || die "jq is not installed"
  view="$(gh issue view "$n" --json url --jq .url)" || exit "$EXIT_FAILED"
  [[ "$view" =~ $ISSUE_URL_RE ]] || die "gh gave no link for issue $n" "$EXIT_FAILED"
  host="${BASH_REMATCH[$URL_HOST]}"; repo="${BASH_REMATCH[$URL_OWNER]}/${BASH_REMATCH[$URL_NAME]}"
  subs="$(gh api --hostname "$host" --paginate "repos/$repo/issues/$n/sub_issues?per_page=$PAGE_SIZE" --jq "$CHILD_PICK")" || exit "$EXIT_FAILED"
  all="$(gh api --hostname "$host" --paginate "repos/$repo/issues?state=$STATE_ALL&per_page=$PAGE_SIZE" --jq "$CHILD_PICK")" || exit "$EXIT_FAILED"
  # The two lists go in on stdin: a large repository would not fit on a command line.
  view="$(printf '%s\n' "$subs" | jq -s -c . && printf '%s\n' "$all" | jq -s -c .)" || exit "$EXIT_FAILED"
  view="$(printf '%s\n' "$view" | jq -rs --arg n "$n" --arg repo "$repo" ".[0] as \$subs | .[1] as \$all | $CHILD_PRINT")" || exit "$EXIT_FAILED"
  [ -z "$view" ] || printf '%s\n' "$view"
}

readonly STATUSES="backlog to-do planning in-progress review dev-testing ready-for-release done"   # the defaults setup-labels creates
readonly SIZES="XS S M L XL"
readonly SEVERITIES="bug critical"

read_slice() {   # read_slice: stdin into TITLE and BRIEF
  local input
  input="$(cat; printf x)"; input="${input%x}"
  TITLE="${input%%$'\n'*}"
  case "$input" in
    *$'\n'*) BRIEF="${input#*$'\n'}" ;;
    *) BRIEF="" ;;
  esac
  while [ "${BRIEF#$'\n'}" != "$BRIEF" ]; do BRIEF="${BRIEF#$'\n'}"; done
  [ -n "${TITLE//[[:space:]]/}" ] || die "stdin is empty: first line is the title, the rest the brief"
}

new_id() {   # new_id OUTPUT: print gh's output, then the number on the last line of its URL
  local url id
  printf '%s\n' "$1"
  url="$(printf '%s\n' "$1" | tail -n 1)"; id="${url##*/}"
  case "$id" in '' | *[!0-9]*) die "could not read the new issue number from gh's output: $url" "$EXIT_FAILED" ;; esac
  printf '%s\n' "$id"
}

link_parent() {   # link_parent OUTPUT PARENT: make the new issue a sub-issue of PARENT where this gh can (2.94 or later)
  local ver major minor url id
  ver="$(gh --version 2>/dev/null | sed -n '1s/^gh version \([0-9]*\)\.\([0-9]*\)\..*/\1 \2/p')"
  [ -n "$ver" ] || return 0
  major="${ver% *}"; minor="${ver#* }"
  { [ "$major" -gt "$GH_MIN_MAJOR" ] || { [ "$major" -eq "$GH_MIN_MAJOR" ] && [ "$minor" -ge "$GH_MIN_MINOR" ]; }; } || return 0
  url="$(printf '%s\n' "$1" | tail -n 1)"; id="${url##*/}"
  # The label and the `Part of` line stay either way: `check` and `move --close` read them.
  gh issue edit "$id" --parent "$2" >/dev/null || echo "tracker github.sh: could not link #$id as a sub-issue of #$2; the label and the Part of line remain" >&2
}

repo_statuses() {   # the repository's status:* labels without the prefix, one per line
  local all
  all="$(gh label list --limit "$LIST_LIMIT" --json name --jq '.[].name')" || exit "$EXIT_FAILED"
  printf '%s\n' "$all" | sed -n "s/^$STATUS_PREFIX//p"
}

move_issue() {   # move_issue N STATUS CLOSE(1 or empty) CHECK(1: STATUS must be a status:* label of the repository)
  local n="$1" status="$2" close="$3" check="$4" known="" s ok="" view state old args l open_kids kids
  if [ -n "$check" ]; then
    known="$(repo_statuses)" || exit "$EXIT_FAILED"
    while IFS= read -r s; do [ "$s" = "$status" ] && ok=1; done <<EOF_KNOWN
$known
EOF_KNOWN
    [ -n "$ok" ] || die "unknown status '$status'; this repository has: $(printf '%s\n' "$known" | paste -sd, - | sed 's/,/, /g')"
  fi
  if [ -n "$close" ]; then
    # A parent never closes before its children: an open issue whose body has the line `Part of #N` blocks it.
    kids='.[] | select(([.body // "" | split("\n")[] | sub("\\s+$"; "") | capture("^Part of #(?<p>[0-9]+)$") | .p] | last) == "'"$n"'") | "#\(.number)"'
    open_kids="$(gh issue list --state "$STATE_OPEN" --limit "$LIST_LIMIT" --json number,body --jq "$kids")" || exit "$EXIT_FAILED"
    [ -z "$open_kids" ] || die "#$n has open children: $(printf '%s\n' "$open_kids" | paste -sd, - | sed 's/,/, /g'). Move them first." "$EXIT_FAILED"
  fi
  view="$(gh issue view "$n" --json state,labels --jq '.state, (.labels[].name | select(startswith("status:")))')"
  state="${view%%$'\n'*}"
  old=""; case "$view" in *$'\n'*) old="${view#*$'\n'}" ;; esac
  args=(--add-label "$STATUS_PREFIX$status")
  while IFS= read -r l; do
    [ -n "$l" ] || continue
    [ "$l" = "$STATUS_PREFIX$status" ] || args+=(--remove-label "$l")
  done <<EOF_OLD
$old
EOF_OLD
  gh issue edit "$n" "${args[@]}"
  # Status and state move together: --close closes, a move without it reopens a closed issue.
  if [ -n "$close" ]; then
    [ "$state" = "$STATE_CLOSED" ] || gh issue close "$n"
  elif [ "$state" = "$STATE_CLOSED" ]; then
    gh issue reopen "$n"
  fi
}

cmd="${1:-}"
[ $# -eq 0 ] || shift

case "$cmd" in
  "$CMD_NEW")
    size="${1:-}"; labels=(--label "$STATUS_PREFIX$STATUS_NEW")
    if [ -n "$size" ]; then
      [[ "$size" =~ $SIZE_PATTERN ]] || die "bad size '$size' (XS S M L XL)"
      labels+=(--label "$SIZE_PREFIX$size")
    fi
    read_slice
    need_gh
    have="$(gh label list --limit "$LIST_LIMIT" --json name --jq '.[].name')" || exit "$EXIT_FAILED"
    for l in "$STATUS_PREFIX$STATUS_NEW" ${size:+"$SIZE_PREFIX$size"}; do
      printf '%s\n' "$have" | grep -qxF -- "$l" || die "the label '$l' does not exist in this repository: run setup-labels first" "$EXIT_FAILED"
    done
    out="$(gh issue create --title "$TITLE" "${labels[@]}" --body-file - <<EOF_BODY
$BRIEF
EOF_BODY
)" || exit "$EXIT_FAILED"
    new_id "$out"
    ;;

  "$CMD_SHOW")
    need_n "${1:-}"; need_gh
    command -v jq >/dev/null 2>&1 || die "jq is not installed"
    view="$(gh issue view "$1" --json number,title,body,state,url,author)" || exit "$EXIT_FAILED"
    # An issue with no author shows nothing about who wrote it, so there is nothing more to ask.
    if [ -z "$(jq -r '.author.login // empty' <<<"$view")" ]; then
      jq -r "$SHOW_PRINT" <<<"$view"
    else
      [[ "$(jq -r '.url // empty' <<<"$view")" =~ $ISSUE_URL_RE ]] || die "gh gave no link for issue $1" "$EXIT_FAILED"
      # The text printed is the one whose writer was checked: both come from this answer.
      gh api --hostname "${BASH_REMATCH[$URL_HOST]}" graphql -f query="$SHOW_QUERY" -f owner="${BASH_REMATCH[$URL_OWNER]}" -f name="${BASH_REMATCH[$URL_NAME]}" \
        -F number="$1" --jq "$SHOW_PRINT"
    fi
    ;;

  "$CMD_SIZE")
    need_n "${1:-}"; need_gh
    found="$(gh issue view "$1" --json labels --jq '.labels[].name | select(test("^size:(XS|S|M|L|XL)$")) | sub("^size:"; "")')"
    [ -n "$found" ] || exit "$EXIT_FAILED"
    case "$found" in
      *$'\n'*) die "issue #$1 has more than one size label; keep one" ;;
    esac
    printf '%s\n' "$found"
    ;;

  "$CMD_CREATE_SLICE")
    need_n "${1:-}"
    case "${2:-}" in
      '') label=(--label "$SLICE_LABEL") ;;
      "$SLICE_KIND_ITEM") label=() ;;
      *) die "create-slice takes N, then nothing for a slice or 'item' for a child item of an XL, got '$2'" ;;
    esac
    read_slice
    need_gh
    out="$(gh issue create --title "$TITLE" ${label[@]+"${label[@]}"} --body-file - <<EOF_BODY
$BRIEF

Part of #$1
EOF_BODY
)" || exit "$EXIT_FAILED"
    new_id "$out"
    link_parent "$out" "$1"
    ;;

  "$CMD_CHILDREN")
    need_n "${1:-}"; need_gh
    list_children "$1"
    ;;

  "$CMD_FILE_BUG")
    case "${1:-}" in
      "$SEVERITY_BUG") sev="$SEVERITY_LABEL_BUG" ;;
      "$SEVERITY_CRITICAL") sev="$SEVERITY_LABEL_CRITICAL" ;;
      *) die "file-bug takes a severity: Bug or Critical, got '${1:-}'" ;;
    esac
    read_slice
    need_gh
    out="$(gh issue create --title "$TITLE" --label "$SEVERITY_PREFIX$sev" --body-file - <<EOF_BODY
$BRIEF
EOF_BODY
)" || exit "$EXIT_FAILED"
    new_id "$out"
    ;;

  "$CMD_MOVE")
    need_n "${1:-}"
    n="$1"; status="${2:-}"; close=""
    [ -n "$status" ] || die "usage: github.sh move N STATUS [--close]"
    case "${3:-}" in '') ;; "$FLAG_CLOSE") close=1 ;; *) die "usage: github.sh move N STATUS [--close]" ;; esac
    [ $# -le "$MOVE_MAX_ARGS" ] || die "usage: github.sh move N STATUS [--close]"
    need_gh
    move_issue "$n" "$status" "$close" "$CHECK_STATUS"
    ;;

  "$CMD_STATUSES")
    need_gh
    repo_statuses
    ;;

  "$CMD_CHECK")
    last="${1:-$DEFAULT_LAST_STATUS}"
    case "$last" in *[[:cntrl:]]*) die "the last status has a control character" ;; esac
    need_gh
    # LAST goes into the jq program as a string literal: backslash and double quote escaped.
    esc="${last//\\/\\\\}"; esc="${esc//\"/\\\"}"
    # One call over every issue (up to 1000). A slice moves with its parent; a child item has its own status.
    # shellcheck disable=SC2016  # a jq program: $s and $p are jq variables
    drift='
      def st: [.labels[].name | select(startswith("status:")) | sub("^status:"; "")][0] // "";
      def parent: [.body // "" | split("\n")[] | sub("\\s+$"; "") | capture("^Part of #(?<p>[0-9]+)$") | .p] | last;'
    # shellcheck disable=SC2016
    drift="$drift"'
      "'"$esc"'" as $last
      | (map({key: (.number | tostring), value: {s: st, state: .state}}) | from_entries) as $all
      | .[] | st as $s | parent as $p | ($all[$p // ""] // null) as $up
      | (if .state == "OPEN" and $s == $last then "#\(.number) is open but its status is \($s)" else empty end),
        (if .state == "CLOSED" and .stateReason != "NOT_PLANNED" and $s != "" and $s != $last
         then "#\(.number) is closed but its status is \($s)" else empty end),
        (if .state == "OPEN" and $up != null and $up.state == "CLOSED"
         then "#\(.number) is open but its parent #\($p) is closed"
         elif any(.labels[]; .name == "slice") and $up != null and $up.state == "OPEN"
           and ($up.s == "review" or $up.s == "dev-testing" or $up.s == "ready-for-release" or $up.s == $last) and $s != $up.s
         then "#\(.number) is a slice of #\($p) with status \($s), its parent has \($up.s)" else empty end)'
    found="$(gh issue list --state "$STATE_ALL" --limit "$LIST_LIMIT" --json number,state,stateReason,body,labels --jq "$drift")" || exit "$EXIT_FAILED"
    [ -z "$found" ] || { printf '%s\n' "$found"; exit "$EXIT_FAILED"; }
    ;;

  "$CMD_SETUP_LABELS")
    need_gh
    for s in $SIZES; do gh label create "$SIZE_PREFIX$s" --force; done
    for s in $STATUSES; do gh label create "$STATUS_PREFIX$s" --force; done
    for s in $SEVERITIES; do gh label create "$SEVERITY_PREFIX$s" --force; done
    gh label create "$SLICE_LABEL" --force
    ;;

  *) usage ;;
esac
