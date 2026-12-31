#!/usr/bin/env bash
# trackers/linear.sh: an example tracker adapter: the tracker commands the kit's stages use, over Linear's GraphQL API, with `curl` and `jq`.
# Copy it into your project as scripts/tracker.sh and point the `tracker.*` keys in agent-kit.json at it. The contract it follows is
# `project-adapter.md`. It installs nothing: it needs `curl` and `jq` (and `git`, to find agent-kit.json).
#
# API: Linear GraphQL, https://api.linear.app/graphql. Linear has no API version number: the schema changes in place and marks removals
# as deprecated. Checked against Linear's developer docs on 11 Dec 2026 (`searchIssues` is the current search; `issueSearch` is
# deprecated and not used).
#
# Environment (the adapter reads no other credential)
#   LINEAR_API_KEY  a personal API key. Every command except an unknown one needs it. The owner supplies it from their own secret store;
#                   the adapter never prints it, never puts it on a command line, and never writes it to a file. It goes to curl through
#                   a config read from stdin.
#   LINEAR_TEAM     the team key as Linear shows it (for example ENG). `new` and `file-bug` need it. `statuses` uses it when set and
#                   otherwise lists the states of every team.
#
# Commands (N is the Linear identifier, for example ENG-12; letters, digits, `.`, `_` and `-`, not starting with `.`)
#   new [SIZE]        for the owner: read the item from stdin (first line the title, the rest the description) and create an issue in
#                     team LINEAR_TEAM. With SIZE (XS S M L XL) it sets the estimate to tracker.sizes[SIZE]. The state is the team's
#                     default. Prints the new issue's link, then, on the last line, its identifier.
#   show N            print the title on the first line, then the identifier, the state name, `author:`, `written-by:`, a blank
#                     line and the description. `written-by` is `owner` only when the key's user created the issue
#                     (`creator`, `viewer`), no bot or outside user did, and nothing changed it since (`updatedAt` is
#                     `createdAt`), `other` for another creator, else `unknown`: an edit by someone else cannot be ruled out.
#   size N            print the size (XS, S, M, L or XL) whose tracker.sizes value is nearest the issue's estimate, the larger size on a
#                     tie. Exit 1, printing nothing, when the issue has no estimate. The map comes from agent-kit.json: $AGENT_KIT_PROJECT,
#                     else <git toplevel>/agent-kit.json, else <main worktree>/private/agent-kit.json.
#   create-slice N    read a slice from stdin (title, then brief) and create a sub-issue of N in N's team. Prints the link, then the
#                     new identifier on the last line.
#   create-slice N item  the same call for a child item of an XL: the new issue is still created under N and is not marked otherwise.
#   children N        one line per sub-issue of N in N's sub-issue order, every page: `<identifier>\t<open|closed>\t<blockers>\t<title>`.
#                     `closed` is a state of type completed, canceled or duplicate. The blockers are the issues of a `blocks`
#                     relation that points at the sub-issue, or `-`.
#   file-bug SEV      SEV is `Bug` or `Critical`. Read a bug from stdin and create an issue in team LINEAR_TEAM with the label named
#                     `Bug`; Critical also sets priority 1 (Urgent). The label must exist already, in the team or the workspace: the
#                     adapter never creates one (exit 1 when it is missing). Prints the link, then the identifier.
#   move N STATUS [--close]
#                     STATUS is the name of one of N's team's workflow states, spelled as `statuses` prints it (case counts). An
#                     unknown name exits 2 and lists the known ones. `--close` is accepted and changes nothing: the state decides
#                     whether an issue is open.
#   statuses          print the workflow state names, one per line, in the team's order, each once.
#   search TEXT       print `<identifier> <title>` for each open issue (state type neither completed nor canceled) that Linear's text
#                     search returns, up to 50. It reads one page only.
#
# Exit codes
#   0  done.
#   1  `size`: the issue has no estimate (nothing is printed). `file-bug`: no label named Bug. A request that failed: an HTTP status of
#      400 or more, a GraphQL `errors` array, `success: false`, or a curl failure (a message is shown, never the key).
#   2  it could not decide: no command or an unknown one, an id, status, severity, size or search text that does not fit, an empty
#      title, an unknown state, a missing LINEAR_API_KEY or LINEAR_TEAM, a missing `tracker.sizes` map where a size is needed, no `curl`
#      or `jq`. These are refused before any request.
#
# Never
#   Deletes or archives anything. Creates labels or states. Edits a title or a description. Prints, logs or stores LINEAR_API_KEY. Puts text
#   from stdin or an argument into a shell command or into a query: titles, descriptions, search text, ids and estimates go in the
#   GraphQL `variables`. It sends nothing to curl with -v, --trace, -i or -D.
set -eu

readonly EXIT_FAILED=1
readonly EXIT_USAGE=2
readonly SLICE_MAX_ARGS=2
readonly MOVE_MAX_ARGS=3
readonly CONNECT_TIMEOUT=10
readonly REQUEST_TIMEOUT=60
readonly NEED_CURL="curl"
readonly NEED_JQ="jq"
readonly SIZES="XS S M L XL"
readonly ENDPOINT="https://api.linear.app/graphql"
readonly HTTP_OK_PATTERN='2??'
readonly METHOD_POST="POST"
readonly BODY_FILE="body.json"
readonly RESP_FILE="resp.json"
readonly WORK_TEMPLATE="tracker-linear.XXXXXX"
readonly DEFAULT_TMPDIR="/tmp"
readonly ADAPTER_NAME="agent-kit.json"
readonly PRIVATE_DIR="private"
readonly ID_PATTERN='^[A-Za-z0-9._-]+$'
readonly NO_VARIABLES='{}'
readonly SLICE_KIND_ITEM="item"
readonly FLAG_CLOSE="--close"
readonly SEVERITY_BUG="Bug"
readonly SEVERITY_CRITICAL="Critical"
readonly CMD_NEW="new"
readonly CMD_SHOW="show"
readonly CMD_SIZE="size"
readonly CMD_CREATE_SLICE="create-slice"
readonly CMD_FILE_BUG="file-bug"
readonly CMD_CHILDREN="children"
readonly CMD_MOVE="move"
readonly CMD_STATUSES="statuses"
readonly CMD_SEARCH="search"
readonly STATES_PAGE_SIZE=250
readonly SEARCH_PAGE_SIZE=50
readonly CHILD_PAGE_SIZE=50
readonly RELATION_PAGE_SIZE=20

die() { echo "tracker linear.sh: $1" >&2; exit "${2:-$EXIT_USAGE}"; }

usage() {
  echo "usage: linear.sh new [SIZE] | show N | size N | create-slice N [item] | children N | file-bug Bug|Critical | move N STATUS [--close] | statuses | search TEXT" >&2
  exit "$EXIT_USAGE"
}

WORK=""
trap '[ -z "$WORK" ] || rm -rf "$WORK"' EXIT

need_tools() {
  command -v "$NEED_CURL" >/dev/null 2>&1 || die "curl is not installed"
  command -v "$NEED_JQ" >/dev/null 2>&1 || die "jq is not installed"
}

need_key() {
  [ -n "${LINEAR_API_KEY:-}" ] || die "LINEAR_API_KEY is not set: export your Linear API key from your own secret store"
  case "$LINEAR_API_KEY" in *[[:cntrl:]]*) die "LINEAR_API_KEY has a control character" ;; esac
}

need_team() { [ -n "${LINEAR_TEAM:-}" ] || die "LINEAR_TEAM is not set: export the team key (for example ENG)"; }

valid_id() {
  case "${1:-}" in '' | .* | *..*) die "bad id '${1:-}'" ;; esac
  [[ "$1" =~ $ID_PATTERN ]] || die "bad id '$1'"
}

read_item() {   # read_item: stdin into TITLE and BODY
  local input
  input="$(cat; printf x)"; input="${input%x}"
  TITLE="${input%%$'\n'*}"
  TITLE="${TITLE%$'\r'}"
  case "$input" in
    *$'\n'*) BODY="${input#*$'\n'}" ;;
    *) BODY="" ;;
  esac
  while [ "${BODY#$'\n'}" != "$BODY" ]; do BODY="${BODY#$'\n'}"; done
  [ -n "${TITLE//[[:space:]]/}" ] || die "the title (the first line of stdin) is empty"
}

sizes_map() {   # sizes_map: the tracker.sizes object of agent-kit.json, or exit 2
  local common main top file="" map=""
  if [ -n "${AGENT_KIT_PROJECT:-}" ] && [ -f "$AGENT_KIT_PROJECT" ]; then
    file="$AGENT_KIT_PROJECT"
  elif top="$(git rev-parse --show-toplevel 2>/dev/null)"; then
    if [ -f "$top/$ADAPTER_NAME" ]; then
      file="$top/$ADAPTER_NAME"
    elif common="$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null)"; then
      main="$(dirname "$common")"
      [ ! -f "$main/$PRIVATE_DIR/$ADAPTER_NAME" ] || file="$main/$PRIVATE_DIR/$ADAPTER_NAME"
    fi
  fi
  [ -z "$file" ] || map="$(jq -c '.tracker.sizes // empty' "$file" 2>/dev/null)" || map=""
  [ -n "$map" ] || die "no tracker.sizes map found in agent-kit.json"
  printf '%s\n' "$map"
}

ensure_work() {   # made in the main shell: a folder made inside $(...) would not be removed
  [ -n "$WORK" ] || WORK="$(mktemp -d "${TMPDIR:-$DEFAULT_TMPDIR}/$WORK_TEMPLATE")" || die "could not make a temporary folder" "$EXIT_FAILED"
}

# gql QUERY VARIABLES-JSON: one request. The answer is the file $RESP. Exits 1 on a failure.
gql() {
  local body code crc=0 msg cfgkey
  ensure_work
  body="$WORK/$BODY_FILE"; RESP="$WORK/$RESP_FILE"
  jq -n --arg q "$1" --argjson v "$2" '{query: $q, variables: $v}' >"$body"
  cfgkey="${LINEAR_API_KEY//\\/\\\\}"; cfgkey="${cfgkey//\"/\\\"}"
  # The key goes in through a curl config on stdin, so it is on no command line and in no file.
  code="$(printf 'header = "Authorization: %s"\n' "$cfgkey" \
    | curl --config - -sS --connect-timeout "$CONNECT_TIMEOUT" -m "$REQUEST_TIMEOUT" -X "$METHOD_POST" -H 'Content-Type: application/json' \
        --data-binary "@$body" -o "$RESP" -w '%{http_code}' "$ENDPOINT")" || crc=$?
  [ "$crc" -eq 0 ] || die "curl failed (exit $crc) calling Linear" "$EXIT_FAILED"
  msg="$(jq -r '[.errors[]?.message] | join("; ")' "$RESP" 2>/dev/null)" || msg=""
  # shellcheck disable=SC2254  # HTTP_OK_PATTERN is a glob
  case "$code" in
    $HTTP_OK_PATTERN) ;;
    *) die "Linear answered HTTP $code${msg:+: $msg}" "$EXIT_FAILED" ;;
  esac
  jq -e -s 'length == 1 and (.[0] | type == "object")' "$RESP" >/dev/null 2>&1 || die "Linear's answer is not JSON" "$EXIT_FAILED"
  if jq -e '(.errors // []) | length > 0' "$RESP" >/dev/null; then die "Linear refused the request: ${msg:-unknown error}" "$EXIT_FAILED"; fi
}

# issue_data N: the issue's id, identifier, team id and team states, in $RESP
issue_data() {
  gql 'query Issue($id: String!) { issue(id: $id) { id identifier team { id key states(first: '"$STATES_PAGE_SIZE"') { nodes { id name type position } } } } }' \
    "$(jq -n --arg id "$1" '{id: $id}')"
  jq -e '.data.issue != null' "$RESP" >/dev/null || die "issue $1 not found" "$EXIT_FAILED"
}

team_id() {   # team_id: the UUID of team LINEAR_TEAM, printed
  local id
  gql 'query Team($key: String!) { teams(filter: { key: { eq: $key } }) { nodes { id key } } }' "$(jq -n --arg k "$LINEAR_TEAM" '{key: $k}')"
  id="$(jq -r --arg k "$LINEAR_TEAM" '[.data.teams.nodes[]? | select(.key == $k)][0].id // empty' "$RESP")"
  [ -n "$id" ] || die "no team with the key '$LINEAR_TEAM'" "$EXIT_FAILED"
  printf '%s\n' "$id"
}

# create INPUT-JSON: issueCreate, then print the link and the identifier
create() {
  local out
  gql 'mutation IssueCreate($input: IssueCreateInput!) { issueCreate(input: $input) { success issue { id identifier url } } }' \
    "$(jq -n --argjson i "$1" '{input: $i}')"
  jq -e '.data.issueCreate.success == true and (.data.issueCreate.issue.identifier // "") != ""' "$RESP" >/dev/null \
    || die "Linear did not create the issue" "$EXIT_FAILED"
  out="$(jq -r '.data.issueCreate.issue | (.url // empty), .identifier' "$RESP")"
  printf '%s\n' "$out"
}

readonly RELATION_FIELDS='nodes { type issue { identifier } } pageInfo { hasNextPage endCursor }'
readonly Q_CHILDREN='query Children($id: String!, $after: String) { issue(id: $id) { children(first: '"$CHILD_PAGE_SIZE"', after: $after, includeArchived: true) { nodes { identifier title subIssueSortOrder state { type } inverseRelations(first: '"$RELATION_PAGE_SIZE"') { '"$RELATION_FIELDS"' } } pageInfo { hasNextPage endCursor } } } }'
readonly Q_BLOCKERS='query Blockers($id: String!, $after: String) { issue(id: $id) { inverseRelations(first: '"$RELATION_PAGE_SIZE"', after: $after) { '"$RELATION_FIELDS"' } } }'

# next_cursor JQ-PATH: the cursor of the next page of that connection, nothing after the last one
next_cursor() {
  local cursor
  jq -e "$1.pageInfo.hasNextPage" "$RESP" >/dev/null || return 0
  cursor="$(jq -r "$1.pageInfo.endCursor // empty" "$RESP")"
  [ -n "$cursor" ] || die "Linear said there are more results but gave no cursor" "$EXIT_FAILED"
  printf '%s\n' "$cursor"
}

list_children() {   # list_children N: nothing is printed until every page is read
  local after="" seen=" " all="$WORK/children.json" child more
  : >"$all"
  while :; do
    gql "$Q_CHILDREN" "$(jq -n --arg id "$1" --arg a "$after" '{id: $id, after: (if $a == "" then null else $a end)}')"
    jq -e '.data.issue != null' "$RESP" >/dev/null || die "issue $1 not found" "$EXIT_FAILED"
    jq -c '.data.issue.children.nodes[]' "$RESP" >>"$all"
    after="$(next_cursor .data.issue.children)"
    [ -n "$after" ] || break
    case "$seen" in *" $after "*) die "Linear gave the same cursor twice" "$EXIT_FAILED" ;; esac
    seen="$seen$after "
  done
  # a sub-issue with more blockers than one page: read the rest of its relations
  more="$(jq -r 'select(.inverseRelations.pageInfo.hasNextPage) | "\(.identifier) \(.inverseRelations.pageInfo.endCursor)"' "$all")"
  : >"$all.more"
  while read -r child after; do
    [ -n "$child" ] || continue
    while [ -n "$after" ]; do
      gql "$Q_BLOCKERS" "$(jq -n --arg id "$child" --arg a "$after" '{id: $id, after: $a}')"
      jq -c --arg id "$child" '.data.issue.inverseRelations.nodes[] | {of: $id, type, issue}' "$RESP" >>"$all.more"
      after="$(next_cursor .data.issue.inverseRelations)"
    done
  done <<EOF_MORE
$more
EOF_MORE
  jq -rs --slurpfile more "$all.more" 'sort_by(.subIssueSortOrder) | .[] | . as $i
    | ([.inverseRelations.nodes[], ($more[] | select(.of == $i.identifier)) | select(.type == "blocks") | .issue.identifier]) as $by
    | "\(.identifier)\t\(if (.state.type | IN("completed", "canceled", "duplicate")) then "closed" else "open" end)\t\($by | if length == 0 then "-" else join(",") end)\t\(.title | gsub("[\\p{Cc}]+"; " "))"' "$all"
}

cmd="${1:-}"
[ $# -eq 0 ] || shift

case "$cmd" in
  "$CMD_NEW" | "$CMD_SHOW" | "$CMD_SIZE" | "$CMD_CREATE_SLICE" | "$CMD_CHILDREN" | "$CMD_FILE_BUG" | "$CMD_MOVE" | "$CMD_STATUSES" | "$CMD_SEARCH") ;;
  '') usage ;;
  *) die "unknown command (usage: linear.sh new | show | size | create-slice | children | file-bug | move | statuses | search)" ;;
esac
need_tools
need_key
ensure_work

case "$cmd" in
  "$CMD_NEW")
    size="${1:-}"
    if [ -n "$size" ]; then
      ok=""; for s in $SIZES; do [ "$s" = "$size" ] && ok=1; done
      [ -n "$ok" ] || die "bad size '$size' (XS S M L XL)"
    fi
    need_team
    map=""; [ -z "$size" ] || map="$(sizes_map)"
    read_item
    tid="$(team_id)"
    input="$(jq -n --arg t "$tid" --arg title "$TITLE" --arg d "$BODY" --arg s "$size" --argjson m "${map:-null}" \
      '{teamId: $t, title: $title, description: $d} + (if $s != "" then {estimate: $m[$s]} else {} end)')"
    create "$input"
    ;;

  "$CMD_SHOW")
    valid_id "${1:-}"
    gql 'query Show($id: String!) { viewer { id } issue(id: $id) { identifier title description createdAt updatedAt creator { id name } botActor { id } externalUserCreator { id } state { name } } }' "$(jq -n --arg id "$1" '{id: $id}')"
    jq -e '.data.issue != null' "$RESP" >/dev/null || die "issue $1 not found" "$EXIT_FAILED"
    jq -r 'def line: gsub("[\\p{Cc}]+"; " ");
      .data.viewer.id as $me | .data.issue
      | (if .creator.id == null or $me == null then "unknown"
         elif .creator.id != $me then "other"
         elif .botActor == null and .externalUserCreator == null and .createdAt != null and .createdAt == .updatedAt then "owner"
         else "unknown" end) as $by
      | "\(.title | line)\nissue: \(.identifier)\nstatus: \(.state.name // "" | line)\nauthor: \(.creator.name // "unknown" | line)\nwritten-by: \($by)\n\n\(.description // "")"' "$RESP"
    ;;

  "$CMD_SIZE")
    valid_id "${1:-}"
    map="$(sizes_map)"
    gql 'query Size($id: String!) { issue(id: $id) { estimate } }' "$(jq -n --arg id "$1" '{id: $id}')"
    jq -e '.data.issue != null' "$RESP" >/dev/null || die "issue $1 not found" "$EXIT_FAILED"
    found="$(jq -r --argjson m "$map" '
      (.data.issue.estimate | if type == "number" then . else null end) as $e
      | if $e == null then empty else
          ["XS", "S", "M", "L", "XL"] | map(select($m[.] | type == "number"))
          | reduce .[] as $s (null; if . == null or (($m[$s] - $e) | fabs) <= (($m[.] - $e) | fabs) then $s else . end) // empty
        end' "$RESP")"
    [ -n "$found" ] || { echo "tracker linear.sh: $1 has no estimate" >&2; exit "$EXIT_FAILED"; }
    printf '%s\n' "$found"
    ;;

  "$CMD_CREATE_SLICE")
    valid_id "${1:-}"
    n="$1"
    case "${2:-}" in '' | "$SLICE_KIND_ITEM") ;; *) die "create-slice takes N, then nothing for a slice or 'item' for a child item of an XL, got '$2'" ;; esac
    [ $# -le "$SLICE_MAX_ARGS" ] || die "create-slice takes N, then nothing or 'item'"
    read_item
    issue_data "$n"
    input="$(jq --arg title "$TITLE" --arg d "$BODY" \
      '.data.issue | {teamId: .team.id, parentId: .id, title: $title, description: $d}' "$RESP")"
    create "$input"
    ;;

  "$CMD_CHILDREN")
    valid_id "${1:-}"
    list_children "$1"
    ;;

  "$CMD_FILE_BUG")
    case "${1:-}" in
      "$SEVERITY_BUG" | "$SEVERITY_CRITICAL") sev="$1" ;;
      *) die "file-bug takes a severity: Bug or Critical, got '${1:-}'" ;;
    esac
    need_team
    read_item
    tid="$(team_id)"
    gql 'query BugLabel($name: String!) { issueLabels(filter: { name: { eq: $name } }) { nodes { id name team { id } } } }' \
      "$(jq -n '{name: "Bug"}')"
    # a label of the team first, then a workspace label
    label="$(jq -r --arg t "$tid" '[.data.issueLabels.nodes[]? | select(.name == "Bug")] as $l
      | (([$l[] | select(.team.id? == $t)][0]) // ([$l[] | select(.team == null)][0]) // empty) | .id' "$RESP")"
    [ -n "$label" ] || die "no label named Bug in team '$LINEAR_TEAM' or the workspace: create it in Linear first" "$EXIT_FAILED"
    input="$(jq -n --arg t "$tid" --arg title "$TITLE" --arg d "$BODY" --arg l "$label" --arg sev "$sev" \
      '{teamId: $t, title: $title, description: $d, labelIds: [$l]} + (if $sev == "Critical" then {priority: 1} else {} end)')"
    create "$input"
    ;;

  "$CMD_MOVE")
    valid_id "${1:-}"
    n="$1"; status="${2:-}"
    [ -n "$status" ] || die "usage: linear.sh move N STATUS [--close]"
    case "${3:-}" in '' | "$FLAG_CLOSE") ;; *) die "usage: linear.sh move N STATUS [--close]" ;; esac
    [ $# -le "$MOVE_MAX_ARGS" ] || die "usage: linear.sh move N STATUS [--close]"
    issue_data "$n"
    iid="$(jq -r '.data.issue.id' "$RESP")"
    sid="$(jq -r --arg s "$status" '[.data.issue.team.states.nodes[] | select(.name == $s)][0].id // empty' "$RESP")"
    if [ -z "$sid" ]; then
      known="$(jq -r '[.data.issue.team.states.nodes | sort_by(.position)[].name] | join(", ")' "$RESP")"
      die "unknown status '$status'; this team has: $known"
    fi
    gql 'mutation IssueMove($id: String!, $input: IssueUpdateInput!) { issueUpdate(id: $id, input: $input) { success issue { id identifier state { id name } } } }' \
      "$(jq -n --arg id "$iid" --arg s "$sid" '{id: $id, input: {stateId: $s}}')"
    jq -e '.data.issueUpdate.success == true' "$RESP" >/dev/null || die "Linear did not move $n" "$EXIT_FAILED"
    ;;

  "$CMD_STATUSES")
    [ $# -eq 0 ] || die "usage: linear.sh statuses"
    if [ -n "${LINEAR_TEAM:-}" ]; then
      gql 'query TeamStates($key: String!) { teams(filter: { key: { eq: $key } }) { nodes { id key states(first: '"$STATES_PAGE_SIZE"') { nodes { name position } } } } }' \
        "$(jq -n --arg k "$LINEAR_TEAM" '{key: $k}')"
      jq -e --arg k "$LINEAR_TEAM" 'any(.data.teams.nodes[]?; .key == $k)' "$RESP" >/dev/null || die "no team with the key '$LINEAR_TEAM'" "$EXIT_FAILED"
      jq -r --arg k "$LINEAR_TEAM" '[.data.teams.nodes[] | select(.key == $k) | .states.nodes[]]
        | sort_by(.position) | reduce .[].name as $n ([]; if any(.[]; . == $n) then . else . + [$n] end) | .[]' "$RESP"
    else
      gql 'query States { workflowStates(first: '"$STATES_PAGE_SIZE"') { nodes { name position } } }' "$NO_VARIABLES"
      jq -r '[.data.workflowStates.nodes[]] | sort_by(.position)
        | reduce .[].name as $n ([]; if any(.[]; . == $n) then . else . + [$n] end) | .[]' "$RESP"
    fi
    ;;

  "$CMD_SEARCH")
    [ $# -eq 1 ] && [ -n "$1" ] || die "usage: linear.sh search TEXT"
    gql 'query Search($term: String!, $filter: IssueFilter) { searchIssues(term: $term, filter: $filter, first: '"$SEARCH_PAGE_SIZE"') { nodes { identifier title state { type } } } }' \
      "$(jq -n --arg t "$1" '{term: $t, filter: {state: {type: {nin: ["completed", "canceled"]}}}}')"
    jq -r '.data.searchIssues.nodes[]? | select((.state.type // "") as $t | $t != "completed" and $t != "canceled") | "\(.identifier) \(.title)"' "$RESP"
    ;;
esac
