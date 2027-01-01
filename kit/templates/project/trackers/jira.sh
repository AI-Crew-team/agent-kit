#!/usr/bin/env bash
# trackers/jira.sh: an example tracker adapter: the tracker commands the kit's stages use, over Jira Cloud's REST API, with `curl` and `jq`.
# Copy it into your project as scripts/tracker.sh and point the `tracker.*` keys in agent-kit.json at it. The contract it follows is
# `project-adapter.md`. It installs nothing: it needs `curl` and `jq` (and `git`, to find agent-kit.json).
#
# API: Jira Cloud platform REST API v3 (`/rest/api/3/`), checked against Atlassian's developer docs on 11 Dec 2026. Search uses
# `/rest/api/3/search/jql`: the old `/rest/api/3/search` is removed. Descriptions are Atlassian Document Format. The estimate is the
# field named "Story point estimate" (or, failing that, "Story Points"), found through `/rest/api/3/field`.
#
# Environment (the adapter reads no other credential)
#   JIRA_API_TOKEN  an Atlassian API token. The owner supplies it from their own secret store; the adapter never prints it, never
#                   puts it on a command line, and never writes it to a file. It goes to curl through a config read from stdin.
#   JIRA_EMAIL      the email address of the account that owns the token (the user name of the login). Every command needs it.
#   JIRA_SITE       the site, for example example.atlassian.net, with or without `https://` and a trailing slash. Every command needs it.
#   JIRA_PROJECT    the project key (for example PROJ). `new` and `file-bug` need it. `statuses` and `search` use it when set:
#                   `statuses` then lists that project's statuses and otherwise every status of the site, and `search` then looks
#                   in that project only.
#
# Commands (N is the Jira issue key, for example PROJ-12; letters, digits, `.`, `_` and `-`, not starting with `.`)
#   new [SIZE]        for the owner: read the item from stdin (first line the title, the rest the description) and create a Task in
#                     project JIRA_PROJECT. With SIZE (XS S M L XL) it sets the story points to tracker.sizes[SIZE]. The status is the
#                     workflow's first. Prints the new issue's key on the last line.
#   show N            print the summary on the first line, then the key, the status name, `author:`, `written-by:`, a blank line
#                     and the description as plain text. `written-by` is `owner` only when the account of the token created the
#                     issue (`fields.creator`, `/myself`) and its changelog shows no summary or description change by another
#                     account, `other` for another creator, else `unknown`. A changelog of more than one page is `unknown`.
#   size N            print the size (XS, S, M, L or XL) whose tracker.sizes value is nearest the issue's story points, the larger size
#                     on a tie. Exit 1, printing nothing, when the issue has no story points. The map comes from agent-kit.json:
#                     $AGENT_KIT_PROJECT, else <git toplevel>/agent-kit.json, else <main worktree>/private/agent-kit.json.
#   create-slice N    read a slice from stdin (summary, then brief) and create a Sub-task of N in N's project. Prints the new key
#                     on the last line.
#   create-slice N item  the same for a child item of an XL: a Task in N's project, not a Sub-task, whose description ends with the
#                     line `Part of N`.
#   children N        one line per issue whose parent is N, every page, by rank (by creation where the site has no rank):
#                     `<key>\t<open|closed>\t<blockers>\t<summary>`. `closed` is the status category Done. The blockers are
#                     the issues that block it through a `Blocks` link, or `-`.
#   file-bug SEV      SEV is `Bug` or `Critical`. Read a bug from stdin and create an issue of type Bug in project JIRA_PROJECT;
#                     Critical also sets the priority Highest. Prints the new key on the last line.
#   move N STATUS [--close]
#                     STATUS is the name of one of the project's statuses, spelled as `statuses` prints it. It reads N's transitions
#                     and posts the one whose target is STATUS. An unknown status exits 2 and lists every known one. A known status
#                     that no transition from N's current status reaches exits 1 and lists the reachable ones; when N is in STATUS
#                     already it changes nothing and exits 0. A transition Jira refuses (for example a required field) exits 1 with
#                     Jira's message. `--close` is accepted and changes nothing: the transition decides. It never edits a workflow.
#   statuses          print the status names, one per line, each once.
#   search TEXT       print `<key> <summary>` for each open issue (status category not Done) that matches TEXT with Jira's text
#                     search (`text ~`), up to 100. It reads one page only. Characters that Jira's text search treats as operators keep
#                     that meaning.
#
# Exit codes
#   0  done.
#   1  `size`: the issue has no story points (nothing is printed). `move`: no transition leads to STATUS, or Jira refused it. A request
#      that failed: an HTTP status of 400 or more, a curl failure, a missing story point field (a message is shown, never the token).
#   2  it could not decide: no command or an unknown one, an id, status, severity, size or search text that does not fit, an empty
#      title, an unknown status, a missing JIRA_API_TOKEN, JIRA_EMAIL, JIRA_SITE or (where needed) JIRA_PROJECT, a missing
#      `tracker.sizes` map where a size is needed, no `curl` or `jq`. These are refused before any request.
#
# Never
#   Deletes anything. Edits a workflow, a field, a status or a project. Edits a title or a description. Prints, logs or stores
#   JIRA_API_TOKEN. Puts text from stdin or an argument into a shell command: titles and descriptions travel as JSON values built with
#   jq, and search text only inside one double-quoted JQL string with `\` and `"` escaped. It sends nothing to curl with -v, --trace,
#   -i or -D, and never passes the login with -u.
set -eu

readonly EXIT_FAILED=1
readonly EXIT_USAGE=2
readonly API_FIXED_ARGS=3
readonly SLICE_MAX_ARGS=2
readonly MOVE_MAX_ARGS=3
readonly CONNECT_TIMEOUT=10
readonly REQUEST_TIMEOUT=60
readonly SEARCH_LIMIT=100
readonly CHILD_PAGE_SIZE=100
readonly HTTP_BAD_REQUEST=400
readonly CHILD_FIELDS="fields=summary,status,issuelinks"
readonly ORDER_RANK="Rank" ORDER_CREATED="created"
readonly NEED_CURL="curl"
readonly NEED_JQ="jq"
readonly REQUIRED_ENV="JIRA_API_TOKEN JIRA_EMAIL JIRA_SITE"
readonly HTTPS="https://"
readonly API_BASE="rest/api/3"
readonly HTTP_OK_PATTERN='2??'
readonly METHOD_GET="GET"
readonly METHOD_POST="POST"
readonly EP_ISSUE="issue"
readonly EP_FIELD="field"
readonly EP_STATUS="status"
readonly EP_PROJECT="project"
readonly EP_TRANSITIONS="transitions"
readonly EP_STATUSES="statuses"
readonly EP_SEARCH="search/jql"
readonly EP_MYSELF="myself"
readonly EP_CHANGELOG="changelog"
readonly CHANGELOG_PAGE_SIZE=100
readonly BY_OWNER="owner"
readonly BY_OTHER="other"
readonly BY_UNKNOWN="unknown"
readonly ISSUE_FILE="issue.json"
readonly SHOW_FIELDS="fields=summary,description,status,creator"
readonly PROJECT_FIELDS="fields=project"
readonly MOVE_FIELDS="fields=project,status"
readonly SEARCH_FIELDS="fields=summary,status"
readonly RESP_FILE="resp.json"
readonly CREATE_FILE="create.json"
readonly MOVE_FILE="move.json"
readonly WORK_TEMPLATE="tracker-jira.XXXXXX"
readonly DEFAULT_TMPDIR="/tmp"
readonly ADAPTER_NAME="agent-kit.json"
readonly PRIVATE_DIR="private"
readonly SITE_PATTERN='^[A-Za-z0-9]([A-Za-z0-9.-]*[A-Za-z0-9])?(:[0-9]+)?$'
readonly PROJECT_KEY_PATTERN='^[A-Za-z][A-Za-z0-9_]*$'
readonly ID_PATTERN='^[A-Za-z0-9._-]+$'
readonly SIZES="XS S M L XL"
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

die() { echo "tracker jira.sh: $1" >&2; exit "${2:-$EXIT_USAGE}"; }

usage() {
  echo "usage: jira.sh new [SIZE] | show N | size N | create-slice N [item] | children N | file-bug Bug|Critical | move N STATUS [--close] | statuses | search TEXT" >&2
  exit "$EXIT_USAGE"
}

WORK=""
trap '[ -z "$WORK" ] || rm -rf "$WORK"' EXIT

need_tools() {
  command -v "$NEED_CURL" >/dev/null 2>&1 || die "curl is not installed"
  command -v "$NEED_JQ" >/dev/null 2>&1 || die "jq is not installed"
}

need_env() {
  local v
  for v in $REQUIRED_ENV; do
    [ -n "${!v:-}" ] || die "$v is not set: export it from your own secret store"
    case "${!v}" in *[[:cntrl:]]*) die "$v has a control character" ;; esac
  done
  SITE="${JIRA_SITE#"$HTTPS"}"; SITE="${SITE%/}"
  [[ "$SITE" =~ $SITE_PATTERN ]] || die "JIRA_SITE is not a host name like example.atlassian.net: '$JIRA_SITE'"
}

need_project() {
  [ -n "${JIRA_PROJECT:-}" ] || die "JIRA_PROJECT is not set: export the project key (for example PROJ)"
  [[ "$JIRA_PROJECT" =~ $PROJECT_KEY_PATTERN ]] || die "JIRA_PROJECT is not a project key: '$JIRA_PROJECT'"
}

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

ensure_work() {   # called in the main shell: a folder made inside $(...) would not be removed
  [ -n "$WORK" ] || WORK="$(mktemp -d "${TMPDIR:-$DEFAULT_TMPDIR}/$WORK_TEMPLATE")" || die "could not make a temporary folder" "$EXIT_FAILED"
}

# api METHOD PATH [BODYFILE] [QUERY-NAME=VALUE...]: one request. The answer is the file $RESP, the HTTP status $CODE. Exits 1 when the
# request fails or the status is 400 or more, unless the caller sets SOFT=1 (then the caller reads $CODE).
api() {
  local method="$1" path="$2" bodyfile="${3:-}" crc=0 msg cfguser q args
  shift "$API_FIXED_ARGS" || shift $#
  ensure_work
  RESP="$WORK/$RESP_FILE"
  args=(-sS --connect-timeout "$CONNECT_TIMEOUT" -m "$REQUEST_TIMEOUT" -H 'Accept: application/json' -o "$RESP" -w '%{http_code}')
  if [ -n "$bodyfile" ]; then
    args+=(-X "$method" -H 'Content-Type: application/json' --data-binary "@$bodyfile")
  elif [ $# -gt 0 ]; then
    args+=(-G)
    for q in "$@"; do args+=(--data-urlencode "$q"); done
  fi
  # The login goes in through a curl config on stdin, so it is on no command line and in no file.
  cfguser="$JIRA_EMAIL:$JIRA_API_TOKEN"; cfguser="${cfguser//\\/\\\\}"; cfguser="${cfguser//\"/\\\"}"
  CODE="$(printf 'user = "%s"\n' "$cfguser" | curl --config - "${args[@]}" "$HTTPS$SITE/$API_BASE/$path")" || crc=$?
  [ "$crc" -eq 0 ] || die "curl failed (exit $crc) calling $HTTPS$SITE" "$EXIT_FAILED"
  # shellcheck disable=SC2254  # HTTP_OK_PATTERN is a glob
  case "$CODE" in
    $HTTP_OK_PATTERN) ;;
    *)
      [ -z "${SOFT:-}" ] || return 0
      msg="$(jq -r '[(.errorMessages // [])[], ((.errors // {}) | to_entries[] | "\(.key): \(.value)"), (.message // empty)] | join("; ")' "$RESP" 2>/dev/null)" || msg=""
      die "Jira answered HTTP $CODE${msg:+: $msg}" "$EXIT_FAILED" ;;
  esac
}

# adf TEXT [LAST-LINE]: an Atlassian Document with TEXT as paragraphs (a blank line ends one; a line break inside stays a break)
adf() {
  jq -n --arg b "$1" --arg last "${2:-}" '
    ($b + (if $last != "" then "\n\n" + $last else "" end)) as $t
    | ($t | split("\n")
        | reduce .[] as $l ([[]]; if ($l | test("^[ \t\r]*$")) then (if (.[-1] | length) > 0 then . + [[]] else . end) else (.[-1] += [$l]) end)
        | map(select(length > 0))) as $paras
    | if ($paras | length) == 0 then null else
        {type: "doc", version: 1, content: ($paras | map({type: "paragraph", content: (to_entries | map((if .key > 0 then [{type: "hardBreak"}] else [] end) + [{type: "text", text: .value}]) | add)}))}
      end'
}

# written_by N ISSUE-FILE: sets BY, from the creator and the changelog
written_by() {
  local creator me
  BY="$BY_UNKNOWN"
  creator="$(jq -r '.fields.creator.accountId // empty' "$2")"
  [ -n "$creator" ] || return 0
  api "$METHOD_GET" "$EP_MYSELF" ""
  me="$(jq -r '.accountId // empty' "$RESP")"
  [ -n "$me" ] || return 0
  if [ "$creator" != "$me" ]; then BY="$BY_OTHER"; return 0; fi
  api "$METHOD_GET" "$EP_ISSUE/$1/$EP_CHANGELOG" "" "maxResults=$CHANGELOG_PAGE_SIZE"
  if jq -e --arg me "$me" '.isLast == true and (.values | type) == "array" and all(.values[];
      (any(.items[]?; (.fieldId // .field) as $f | $f == "summary" or $f == "description") | not) or .author.accountId == $me)' \
      "$RESP" >/dev/null 2>&1; then BY="$BY_OWNER"; fi
}

# create FIELDS-JSON: POST /issue, then print the new key
create() {
  local f
  ensure_work
  f="$WORK/$CREATE_FILE"
  jq -n --argjson f "$1" '{fields: $f}' >"$f"
  api "$METHOD_POST" "$EP_ISSUE" "$f"
  jq -e -s 'length == 1 and (.[0] | (.key // "") != "")' "$RESP" >/dev/null || die "Jira did not return the new key" "$EXIT_FAILED"
  jq -r '.key' "$RESP"
}

doc_fields() {   # doc_fields BODY EXTRA-LINE: {description: ADF} or {}
  local d
  d="$(adf "$1" "${2:-}")"
  jq -n --argjson d "$d" 'if $d == null then {} else {description: $d} end'
}

# story_field: the id of the story point field, printed; exit 1 when the site has none
story_field() {
  local id
  api "$METHOD_GET" "$EP_FIELD" ""
  id="$(jq -r '[.[]? | select(.name == "Story point estimate")][0].id // ([.[]? | select(.name == "Story Points")][0].id) // empty' "$RESP")"
  [ -n "$id" ] || die "this site has no 'Story point estimate' field" "$EXIT_FAILED"
  printf '%s\n' "$id"
}

# search_children N ORDER TOKEN SOFT: one page of the issues under N
search_children() {
  local params=("jql=parent = \"$1\" ORDER BY $2 ASC" "$CHILD_FIELDS" "maxResults=$CHILD_PAGE_SIZE")
  [ -z "$3" ] || params+=("nextPageToken=$3")
  SOFT="$4" api "$METHOD_GET" "$EP_SEARCH" "" "${params[@]}"
}

list_children() {   # list_children N: nothing is printed until every page is read
  local order="$ORDER_RANK" token="" seen=" " all="$WORK/children.json"
  : >"$all"
  search_children "$1" "$order" "" 1
  # a site without Jira Software has no Rank field: Jira answers 400
  if [ "$CODE" = "$HTTP_BAD_REQUEST" ]; then order="$ORDER_CREATED"; fi
  # shellcheck disable=SC2254  # HTTP_OK_PATTERN is a glob
  case "$CODE" in $HTTP_OK_PATTERN) ;; *) search_children "$1" "$order" "" "" ;; esac
  while :; do
    jq -c '.issues[]' "$RESP" >>"$all" || die "Jira's answer has no issues" "$EXIT_FAILED"
    if jq -e '.isLast == true' "$RESP" >/dev/null; then break; fi
    token="$(jq -r '.nextPageToken // empty' "$RESP")"
    [ -n "$token" ] || die "Jira did not say that this was the last page, and gave no token for the next" "$EXIT_FAILED"
    case "$seen" in *" $token "*) die "Jira gave the same page token twice" "$EXIT_FAILED" ;; esac
    seen="$seen$token "
    search_children "$1" "$order" "$token" ""
  done
  jq -r '([.fields.issuelinks[]? | select(.type.name == "Blocks") | .inwardIssue.key // empty]) as $by
    | "\(.key)\t\(if .fields.status.statusCategory.key == "done" then "closed" else "open" end)\t\($by | if length == 0 then "-" else join(",") end)\t\(.fields.summary // "" | gsub("[\\p{Cc}]+"; " "))"' "$all"
}

cmd="${1:-}"
[ $# -eq 0 ] || shift

case "$cmd" in
  "$CMD_NEW" | "$CMD_SHOW" | "$CMD_SIZE" | "$CMD_CREATE_SLICE" | "$CMD_CHILDREN" | "$CMD_FILE_BUG" | "$CMD_MOVE" | "$CMD_STATUSES" | "$CMD_SEARCH") ;;
  '') usage ;;
  *) die "unknown command (usage: jira.sh new | show | size | create-slice | children | file-bug | move | statuses | search)" ;;
esac
need_tools
need_env
ensure_work

case "$cmd" in
  "$CMD_NEW")
    size="${1:-}"
    if [ -n "$size" ]; then
      ok=""; for s in $SIZES; do [ "$s" = "$size" ] && ok=1; done
      [ -n "$ok" ] || die "bad size '$size' (XS S M L XL)"
    fi
    need_project
    map=""; [ -z "$size" ] || map="$(sizes_map)"
    read_item
    fields="$(jq -n --arg p "$JIRA_PROJECT" --arg t "$TITLE" '{project: {key: $p}, issuetype: {name: "Task"}, summary: $t}')"
    fields="$(jq -n --argjson a "$fields" --argjson b "$(doc_fields "$BODY")" '$a + $b')"
    if [ -n "$size" ]; then
      sf="$(story_field)"
      fields="$(jq -n --argjson a "$fields" --arg f "$sf" --arg s "$size" --argjson m "$map" '$a + {($f): $m[$s]}')"
    fi
    create "$fields"
    ;;

  "$CMD_SHOW")
    valid_id "${1:-}"
    api "$METHOD_GET" "$EP_ISSUE/$1" "" "$SHOW_FIELDS"
    cp "$RESP" "$WORK/$ISSUE_FILE"
    written_by "$1" "$WORK/$ISSUE_FILE"
    jq -r --arg by "$BY" '
      def line: gsub("[\\p{Cc}]+"; " ");
      def isinl: .type as $t | ["text", "hardBreak", "mention", "emoji", "inlineCard", "status", "date"] | index($t) != null;
      def txt:
        if type == "string" then .
        elif .type == "text" then .text
        elif .type == "hardBreak" then "\n"
        elif .type == "mention" then (.attrs.text // "")
        elif .type == "emoji" then (.attrs.text // .attrs.shortName // "")
        elif .type == "inlineCard" then (.attrs.url // "")
        elif (.content | type) == "array" then
          (if all(.content[]; isinl) then (.content | map(txt) | join("")) else (.content | map(txt) | join("\n")) end) as $s
          | (if .type == "listItem" then "- " + $s else $s end)
        else "" end;
      .fields as $f
      | "\($f.summary // "" | line)\nissue: \(.key)\nstatus: \($f.status.name // "" | line)\nauthor: \($f.creator.displayName // "unknown" | line)\nwritten-by: \($by)\n\n\(if $f.description == null then "" else ($f.description | txt) end)"' "$WORK/$ISSUE_FILE"
    ;;

  "$CMD_SIZE")
    valid_id "${1:-}"
    map="$(sizes_map)"
    sf="$(story_field)"
    api "$METHOD_GET" "$EP_ISSUE/$1" "" "fields=$sf"
    found="$(jq -r --argjson m "$map" --arg f "$sf" '
      (.fields[$f] | if type == "number" then . else null end) as $e
      | if $e == null then empty else
          ["XS", "S", "M", "L", "XL"] | map(select($m[.] | type == "number"))
          | reduce .[] as $s (null; if . == null or (($m[$s] - $e) | fabs) <= (($m[.] - $e) | fabs) then $s else . end) // empty
        end' "$RESP")"
    [ -n "$found" ] || { echo "tracker jira.sh: $1 has no story points" >&2; exit "$EXIT_FAILED"; }
    printf '%s\n' "$found"
    ;;

  "$CMD_CREATE_SLICE")
    valid_id "${1:-}"
    n="$1"
    case "${2:-}" in '' | "$SLICE_KIND_ITEM") ;; *) die "create-slice takes N, then nothing for a slice or 'item' for a child item of an XL, got '$2'" ;; esac
    [ $# -le "$SLICE_MAX_ARGS" ] || die "create-slice takes N, then nothing or 'item'"
    read_item
    api "$METHOD_GET" "$EP_ISSUE/$n" "" "$PROJECT_FIELDS"
    proj="$(jq -r '.fields.project.key // empty' "$RESP")"
    [ -n "$proj" ] || die "could not read the project of $n" "$EXIT_FAILED"
    if [ "${2:-}" = "$SLICE_KIND_ITEM" ]; then
      fields="$(jq -n --arg p "$proj" --arg t "$TITLE" '{project: {key: $p}, issuetype: {name: "Task"}, summary: $t}')"
      docf="$(doc_fields "$BODY" "Part of $n")"
    else
      fields="$(jq -n --arg p "$proj" --arg t "$TITLE" --arg n "$n" '{project: {key: $p}, issuetype: {name: "Sub-task"}, parent: {key: $n}, summary: $t}')"
      docf="$(doc_fields "$BODY")"
    fi
    create "$(jq -n --argjson a "$fields" --argjson b "$docf" '$a + $b')"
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
    need_project
    read_item
    fields="$(jq -n --arg p "$JIRA_PROJECT" --arg t "$TITLE" --arg sev "$sev" \
      '{project: {key: $p}, issuetype: {name: "Bug"}, summary: $t} + (if $sev == "Critical" then {priority: {name: "Highest"}} else {} end)')"
    fields="$(jq -n --argjson a "$fields" --argjson b "$(doc_fields "$BODY")" '$a + $b')"
    create "$fields"
    ;;

  "$CMD_MOVE")
    valid_id "${1:-}"
    n="$1"; status="${2:-}"
    [ -n "$status" ] || die "usage: jira.sh move N STATUS [--close]"
    case "${3:-}" in '' | "$FLAG_CLOSE") ;; *) die "usage: jira.sh move N STATUS [--close]" ;; esac
    [ $# -le "$MOVE_MAX_ARGS" ] || die "usage: jira.sh move N STATUS [--close]"
    api "$METHOD_GET" "$EP_ISSUE/$n/$EP_TRANSITIONS" ""
    tid="$(jq -r --arg s "$status" '[.transitions[]? | select((.isAvailable != false) and .to.name == $s)][0].id // empty | tostring' "$RESP")"
    if [ -n "$tid" ]; then
      mv="$WORK/$MOVE_FILE"
      jq -n --arg id "$tid" '{transition: {id: $id}}' >"$mv"
      api "$METHOD_POST" "$EP_ISSUE/$n/$EP_TRANSITIONS" "$mv"
      exit 0
    fi
    reach="$(jq -r '[.transitions[]? | select(.isAvailable != false) | .to.name] | reduce .[] as $x ([]; if any(.[]; . == $x) then . else . + [$x] end) | join(", ")' "$RESP")"
    api "$METHOD_GET" "$EP_ISSUE/$n" "" "$MOVE_FIELDS"
    proj="$(jq -r '.fields.project.key // empty' "$RESP")"
    current="$(jq -r '.fields.status.name // empty' "$RESP")"
    [ -n "$proj" ] || die "could not read the project of $n" "$EXIT_FAILED"
    api "$METHOD_GET" "$EP_PROJECT/$proj/$EP_STATUSES" ""
    known="$(jq -r '[.[].statuses[].name] | reduce .[] as $x ([]; if any(.[]; . == $x) then . else . + [$x] end) | join(", ")' "$RESP")"
    jq -e --arg s "$status" 'any(.[].statuses[]; .name == $s)' "$RESP" >/dev/null || die "unknown status '$status'; this project has: $known"
    [ "$current" != "$status" ] || exit 0
    die "no transition leads from '$current' to '$status'; reachable from here: ${reach:-none}" "$EXIT_FAILED"
    ;;

  "$CMD_STATUSES")
    [ $# -eq 0 ] || die "usage: jira.sh statuses"
    if [ -n "${JIRA_PROJECT:-}" ]; then
      need_project
      api "$METHOD_GET" "$EP_PROJECT/$JIRA_PROJECT/$EP_STATUSES" ""
      jq -r '[.[].statuses[].name] | reduce .[] as $x ([]; if any(.[]; . == $x) then . else . + [$x] end) | .[]' "$RESP"
    else
      api "$METHOD_GET" "$EP_STATUS" ""
      jq -r '[.[].name] | reduce .[] as $x ([]; if any(.[]; . == $x) then . else . + [$x] end) | .[]' "$RESP"
    fi
    ;;

  "$CMD_SEARCH")
    [ $# -eq 1 ] && [ -n "$1" ] || die "usage: jira.sh search TEXT"
    # The text goes into the JQL as one double-quoted string; jq escapes the backslash and the quote.
    jql="$(jq -rn --arg t "$1" --arg p "${JIRA_PROJECT:-}" '
      (if $p != "" then "project = \($p | @json) AND " else "" end) + "statusCategory != Done AND text ~ \($t | @json) ORDER BY key ASC"')"
    [ -z "${JIRA_PROJECT:-}" ] || need_project
    api "$METHOD_GET" "$EP_SEARCH" "" "jql=$jql" "$SEARCH_FIELDS" "maxResults=$SEARCH_LIMIT"
    jq -r '.issues[]? | select((.fields.status.statusCategory.key // "") != "done") | "\(.key) \(.fields.summary)"' "$RESP"
    if jq -e '(.isLast // true) == false' "$RESP" >/dev/null 2>&1; then echo "tracker jira.sh: more results exist; narrow the text" >&2; fi
    ;;
esac
