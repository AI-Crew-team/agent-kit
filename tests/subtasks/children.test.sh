#!/usr/bin/env bash
# `tracker.sh children N` of every adapter in kit/templates/project/trackers/: one line per subtask,
# `<id>\t<open|closed>\t<blocker ids or ->\t<title>`, in the tracker's order, all pages. File: the real adapter on its own
# store. GitHub: a fake `gh`. Linear and Jira: a fake `curl`. Lanify: the stub server. No network, made-up items only.
source "$(dirname "$0")/../lib/lib.sh"
# shellcheck source=../lib/lanify-stub.sh
source "$src/tests/lib/lanify-stub.sh"
readonly EXIT_OK=0 EXIT_FAILED=1 EXIT_USAGE=2
readonly TAB=$'\t' ITEM=12 HTTP_SERVER_ERROR=500
readonly SUB_1=$ITEM.1 SUB_2=$ITEM.2 SUB_3=$ITEM.3 SUB_10=$ITEM.10 CHILD=13 ABSENT=99
# items filed before the parent, the first and last of the numbered slices, and ids a reason names that block nothing
readonly FILED_BEFORE=11 SLICE_FIRST=4 SLICE_LAST=9 OTHER_ITEM=3 UNRELATED_A=7 UNRELATED_B=8 SECOND_FIELD=2
readonly ISS_CLOSED=21 ISS_LINKED=22 ISS_THIRD=23 ISS_MARKED=24 ISS_ELSEWHERE=25 ISS_MENTION=26 ISS_OTHER_CHILD=27 OTHER_PARENT=120
tmp="$(mktemp -d)" || exit 1; tmp="$(cd "$tmp" && pwd -P)"; stubpid=""
trap '[ -n "$stubpid" ] && kill "$stubpid" 2>/dev/null; rm -rf "$tmp"' EXIT
export HOME="$tmp/home" GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null; mkdir -p "$HOME"
unset AGENT_KIT_PROJECT
adapters="$src/kit/templates/project/trackers"

is() { [ "$2" = "$3" ] || { echo "  $1: expected '$(printf '%s' "$2" | tr '\n\t' ';|')', got '$(printf '%s' "$3" | tr '\n\t' ';|')'${err:+ (stderr: $err)}"; fails=$((fails+1)); }; }
line() { printf '%s\t%s\t%s\t%s' "$1" "$2" "$3" "$4"; }
lines() { local IFS=$'\n'; printf '%s' "$*"; }
# sorted_blockers: the third field of each line in sorted order, so a test does not fix the order of several blockers
sorted_blockers() {
  awk -F '\t' -v OFS='\t' -v second="$SECOND_FIELD" '{ n = split($3, a, ","); for (i = second; i <= n; i++) { v = a[i]; for (j = i - 1; j > 0 && a[j] > v; j--) a[j+1] = a[j]; a[j+1] = v }
    s = a[1]; for (i = second; i <= n; i++) s = s "," a[i]; $3 = s; print }'
}
repo() {   # repo DIR: a project with one commit
  git init -q -b main "$1"
  git -C "$1" -c user.name=t -c user.email=t@example.com commit -q --allow-empty -m first
}
err=""

# --- file.sh ------------------------------------------------------------------------------------------------------------
F="$tmp/filerepo"; repo "$F"
file() { out="$(cd "$F" && bash "$adapters/file.sh" "$@" 2>"$tmp/err")"; rc=$?; err="$(cat "$tmp/err")"; }
filed() { printf "$1" | (cd "$F" && bash "$adapters/file.sh" "${@:2}"); }
for i in $(seq 1 "$FILED_BEFORE"); do filed "Item $i\nbody\n" new >/dev/null; done
filed 'Parent\nbody\n' new >/dev/null
file children "$ITEM"; check "file: no subtask" "$EXIT_OK" "$rc"; is "file: no subtask prints nothing" "" "$out"
filed 'First slice\nBrief.\n\nAfter: nothing\n' create-slice "$ITEM" >/dev/null
filed "Second\\tslice\\nBrief.\\n\\nAfter: ${SUB_1} (uses it, not ${UNRELATED_A}, ${UNRELATED_B})\\n" create-slice "$ITEM" >/dev/null
filed "Third slice\\nBrief.\\n\\nAfter: ${OTHER_ITEM} (other item), ${SUB_2} (same page)\\n" create-slice "$ITEM" >/dev/null
for i in $(seq "$SLICE_FIRST" "$SLICE_LAST"); do filed "Slice $i\nBrief.\n" create-slice "$ITEM" >/dev/null; done
filed 'Tenth slice\nBrief.\n' create-slice "$ITEM" >/dev/null
filed 'A child item\nBrief.\n\nAfter: nothing\n' create-slice "$ITEM" item >/dev/null
filed 'Slice of another\nBrief.\n' create-slice 1 >/dev/null
file statuses; last="$(tail -n 1 <<<"$out")"
file move ${SUB_1} "$last"; check "file: close a slice" "$EXIT_OK" "$rc"
file children "$ITEM"; check "file: children" "$EXIT_OK" "$rc"
want="$(lines "$(line ${SUB_1} closed - 'First slice')" "$(line ${SUB_2} open ${SUB_1} 'Second slice')" "$(line ${SUB_3} open ${SUB_2},${OTHER_ITEM} 'Third slice')" \
  "$(for i in $(seq "$SLICE_FIRST" "$SLICE_LAST"); do line "$ITEM.$i" open - "Slice $i"; echo; done)" "$(line ${SUB_10} open - 'Tenth slice')" "$(line ${CHILD} open - 'A child item')")"
is "file: slices and child items, in the order filed, closed ones kept, a tab in a title is a space" "$(sorted_blockers <<<"$want")" "$(sorted_blockers <<<"$out")"
file children ${ABSENT}; check "file: no such item" "$EXIT_FAILED" "$rc"
file children ../x; check "file: a bad id" "$EXIT_USAGE" "$rc"
file children; check "file: no id" "$EXIT_USAGE" "$rc"

# --- github.sh ----------------------------------------------------------------------------------------------------------
G="$tmp/ghrepo"; repo "$G"; gd="$tmp/gh"; mkdir -p "$gd/bin"
cat >"$gd/bin/gh" <<'GH'
#!/usr/bin/env bash
# `issue list|view`, `repo view`, and the sub-issues over REST or GraphQL, two nodes a page.
d="$FAKE_GH_DIR"
[ -z "${FAKE_GH_FAIL:-}" ] || { echo "gh: made-up failure" >&2; exit 1; }
filter="." prev="" paginate="" all="$*"
for a in "$@"; do case "$prev" in --jq|-q) filter="$a" ;; esac; [ "$a" != --paginate ] || paginate=1; prev="$a"; done
out() { jq -r "$filter"; }
page() {   # page K: the K-th two sub-issues
  jq -c --argjson k "$1" '.[(($k - 1) * 2):($k * 2)]' "$d/sub.json"
}
pages() { jq -r '((length + 1) / 2) | floor' "$d/sub.json"; }
gql() {   # gql K
  page "$1" | jq -c --argjson k "$1" --argjson n "$(pages)" '{data: {repository: {issue: {number: 12, subIssues: {nodes: map(.state |= ascii_upcase),
    pageInfo: {hasNextPage: ($k < $n), endCursor: ("cursor-" + ($k | tostring))}}}}}}'
}
case "$1 ${2:-}" in
  "--version "*) echo "gh version 2.95.0 (2026-01-01)" ;;
  "repo view") echo '{"nameWithOwner":"o/r","name":"r","owner":{"login":"o"},"url":"https://github.com/o/r"}' | out ;;
  "issue list") cat "$d/issues.json" | out ;;
  "issue view")
    jq -e --arg n "$3" '.[] | select(.number == ($n | tonumber))' "$d/issues.json" >/dev/null || { echo "gh: no such issue" >&2; exit 1; }
    jq -c --arg n "$3" --slurpfile s "$d/sub.json" '.[] | select(.number == ($n | tonumber)) | . + (if .number == 12 then {subIssues: $s[0]} else {subIssues: []} end)' "$d/issues.json" | out ;;
  "api "*)
    case "$all" in
      *graphql*)
        case "$all" in
          *subIssues*)
            if [ -n "$paginate" ]; then k=1; while [ "$k" -le "$(pages)" ]; do gql "$k" | out; k=$((k + 1)); done
            else k=1; case "$all" in *cursor-1*) k=2 ;; esac; gql "$k" | out; fi ;;
          *) jq -c '{data: {repository: {issues: {nodes: map(.state |= ascii_upcase), pageInfo: {hasNextPage: false, endCursor: null}}}}}' "$d/issues.json" | out ;;
        esac ;;
      *sub_issues*)
        if [ -n "$paginate" ]; then k=1; while [ "$k" -le "$(pages)" ]; do page "$k" | jq -c 'map(.state |= ascii_downcase)' | out; k=$((k + 1)); done
        else k=1; case "$all" in *page=2*) k=2 ;; esac; page "$k" | jq -c 'map(.state |= ascii_downcase)' | out; fi ;;
      *) jq -c 'map(.state |= ascii_downcase)' "$d/issues.json" | out ;;
    esac ;;
  *) echo "gh: unknown: $all" >&2; exit 1 ;;
esac
GH
chmod +x "$gd/bin/gh"; export FAKE_GH_DIR="$gd"
# iss NUMBER STATE TITLE BODY [PARENT]
iss() {
  jq -nc --argjson n "$1" --arg s "$2" --arg t "$3" --arg b "$4" --arg p "${5:-}" \
    '{number: $n, state: $s, title: $t, body: $b, url: "https://github.com/o/r/issues/\($n)", labels: [],
      parent: (if $p == "" then null else {number: ($p | tonumber)} end)}'
}
issues() { jq -sc . >"$gd/issues.json"; }
gh_() { out="$(cd "$G" && PATH="$gd/bin:$PATH" bash "$adapters/github.sh" "$@" 2>"$tmp/err" </dev/null)"; rc=$?; err="$(cat "$tmp/err")"; }
{
  iss ${ITEM} OPEN Parent 'The parent.'
  iss ${ISS_CLOSED} CLOSED 'Linked and marked' "Brief."$'\n\n'"After: nothing"$'\n\n'"Part of #${ITEM}" ${ITEM}
  iss ${ISS_LINKED} OPEN 'Only linked' "Brief."$'\n\n'"After: #${ISS_CLOSED} (uses it)" ${ITEM}
  iss ${ISS_THIRD} OPEN 'Third linked' "Brief."$'\n\n'"After: #${ISS_LINKED} (same page), #${UNRELATED_A} (elsewhere)" ${ITEM}
  iss ${ISS_MARKED} OPEN $'Only\tmarked' "Brief."$'\n\n'"After: #${ISS_LINKED} (x)"$'\n\n'"Part of #${ITEM}"
  iss ${ISS_ELSEWHERE} OPEN 'Part of another' "Part of #${OTHER_PARENT}"
  iss ${ISS_MENTION} OPEN 'Mentions it' "Part of #${ITEM}"$'\n\n'"More prose after it."
  iss ${ISS_OTHER_CHILD} OPEN 'Child of another' "Part of #${CHILD}"
} | issues
jq -c "[.[] | select(.number == ${ISS_CLOSED} or .number == ${ISS_LINKED} or .number == ${ISS_THIRD})]" "$gd/issues.json" >"$gd/sub.json"
gh_ children "$ITEM"; check "github: children" "$EXIT_OK" "$rc"
want="$(lines "$(line ${ISS_CLOSED} closed - 'Linked and marked')" "$(line ${ISS_LINKED} open ${ISS_CLOSED} 'Only linked')" "$(line ${ISS_THIRD} open ${ISS_LINKED},${UNRELATED_A} 'Third linked')" "$(line ${ISS_MARKED} open ${ISS_LINKED} 'Only marked')")"
is "github: sub-issues of every page and 'Part of' issues, each once" "$(sorted_blockers <<<"$want" | LC_ALL=C sort)" "$(sorted_blockers <<<"$out" | LC_ALL=C sort)"
{ iss ${ITEM} OPEN Parent 'The parent.'; } | issues; echo '[]' >"$gd/sub.json"
gh_ children "$ITEM"; check "github: no subtask" "$EXIT_OK" "$rc"; is "github: no subtask prints nothing" "" "$out"
FAKE_GH_FAIL=1 gh_ children "$ITEM"; check "github: a failing gh" "$EXIT_FAILED" "$rc"; is "github: a failing gh prints nothing" "" "$out"
gh_ children ABC-12; check "github: a bad id" "$EXIT_USAGE" "$rc"

# --- linear.sh and jira.sh: a fake curl ---------------------------------------------------------------------------------
cd_="$tmp/curl"; mkdir -p "$cd_/bin"
cat >"$cd_/bin/curl" <<'CURL'
#!/usr/bin/env bash
d="$FAKE_CURL_DIR"
out="" wfmt="" data="" url="" q=""
while [ $# -gt 0 ]; do
  case "$1" in
    -o) out="$2"; shift 2 ;;
    -w) wfmt="$2"; shift 2 ;;
    --data-binary|-d|--data) data="$2"; shift 2 ;;
    --data-urlencode) q="$q&$2"; shift 2 ;;
    --config|-K) [ "$2" != - ] || cat >/dev/null; shift 2 ;;
    -X|-H|-m|--connect-timeout) shift 2 ;;
    http*) url="$1"; shift ;;
    *) shift ;;
  esac
done
case "$data" in @*) data="$(cat "${data#@}")" ;; esac
printf '%s %s %s\n' "$url" "$q" "$data" >>"$d/calls"
status=200
if [ -n "${FAKE_CURL_STATUS:-}" ]; then status="$FAKE_CURL_STATUS"; body='{"errors":[{"message":"made-up"}],"errorMessages":["made-up"]}'
elif [ -f "$d/linear.json" ]; then
  k=1; case "$(jq -c '.variables // {}' <<<"$data")" in *cursor-2*) k=3 ;; *cursor-1*) k=2 ;; esac
  one="$(jq -r '[.variables[]? | strings] | .[0] // ""' <<<"$data")"
  body="$(jq -c --argjson k "$k" --arg one "$one" '
    . as $all | ($all | map(select(.identifier == $one or .id == $one)) | .[0]) as $child
    | ($all[(($k - 1) * 2):($k * 2)]) as $nodes
    | {nodes: $nodes, pageInfo: {hasNextPage: ($k * 2 < ($all | length)), endCursor: ("cursor-" + ($k | tostring))}} as $conn
    | {data: {issue: (if $one == "ENG-404" then null elif $child != null then $child
        else {id: "uuid-12", identifier: "ENG-12", children: $conn} end), issues: $conn}}' "$d/linear.json")"
else
  path="${url#*/rest/api/3/}"
  case "$path" in
    search*)
      k=1; case "$q $data" in *tok-3*) k=3 ;; *tok-2*) k=2 ;; esac
      case "$q $data" in
        *PROJ-404*) status=400; body='{"errorMessages":["no such issue"]}' ;;
        *) body="$(jq -c --argjson k "$k" '{issues: .[(($k - 1) * 2):($k * 2)], isLast: ($k * 2 >= length)} + (if $k * 2 < length then {nextPageToken: ("tok-" + ($k + 1 | tostring))} else {} end)' "$d/jira.json")" ;;
      esac ;;
    issue/PROJ-12) body="$(jq -c '{key: "PROJ-12", fields: {summary: "Parent", status: {name: "To Do", statusCategory: {key: "new"}}, subtasks: map({key, fields: {summary: .fields.summary, status: .fields.status}}), issuelinks: []}}' "$d/jira.json")" ;;
    issue/*)
      body="$(jq -c --arg k "${path#issue/}" '.[] | select(.key == $k)' "$d/jira.json")"
      [ -n "$body" ] || { status=404; body='{"errorMessages":["no such issue"]}'; } ;;
    *) status=404; body='{}' ;;
  esac
fi
if [ -n "$out" ]; then printf '%s' "$body" >"$out"; else printf '%s' "$body"; fi
[ -z "$wfmt" ] || printf '%s' "$status"
CURL
chmod +x "$cd_/bin/curl"; export FAKE_CURL_DIR="$cd_"
C="$tmp/curlrepo"; repo "$C"
call() {   # call ADAPTER ARGS...
  local a="$1"; shift
  out="$(cd "$C" && PATH="$cd_/bin:$PATH" LINEAR_API_KEY=fake-key LINEAR_TEAM=ENG JIRA_API_TOKEN=fake-token JIRA_EMAIL=t@example.com JIRA_SITE=example.atlassian.net \
    bash "$adapters/$a" "$@" 2>"$tmp/err" </dev/null)"; rc=$?; err="$(cat "$tmp/err")"
}

# node ID TITLE STATE-TYPE BLOCKED-BY BLOCKS [RELATED]   (comma lists)
node() {
  jq -nc --arg i "$1" --arg t "$2" --arg s "$3" --arg by "$4" --arg bl "$5" --arg re "${6:-}" '
    def ids($x): $x | split(",") | map(select(. != ""));
    def ref($k): {identifier: $k, id: ("uuid-" + $k)};
    def conn($n): {nodes: $n, pageInfo: {hasNextPage: false, endCursor: null}};
    {id: ("uuid-" + $i), identifier: $i, title: $t, state: {name: $s, type: $s}, description: "", parent: {identifier: "ENG-12", id: "uuid-12"},
     inverseRelations: conn([ids($by)[] | {type: "blocks", issue: ref(.), relatedIssue: ref($i)}] + [ids($re)[] | {type: "related", issue: ref(.), relatedIssue: ref($i)}]),
     relations: conn([ids($bl)[] | {type: "blocks", issue: ref($i), relatedIssue: ref(.)}] + [ids($re)[] | {type: "related", issue: ref($i), relatedIssue: ref(.)}])}'
}
{
  node ENG-15 'Schema' completed '' ENG-13
  node ENG-13 $'The\tform\nsecond' started ENG-15 ENG-14 ENG-9
  node ENG-14 'The page' unstarted ENG-13,ENG-3 ''
  node ENG-16 'Dropped' canceled '' ''
  node ENG-17 'Fifth' backlog '' ''
} | jq -sc . >"$cd_/linear.json"
: >"$cd_/calls"
call linear.sh children ENG-12; check "linear: children" "$EXIT_OK" "$rc"
want="$(lines "$(line ENG-15 closed - Schema)" "$(line ENG-13 open ENG-15 'The form second')" "$(line ENG-14 open ENG-13,ENG-3 'The page')" \
  "$(line ENG-16 closed - Dropped)" "$(line ENG-17 open - Fifth)")"
is "linear: every page, the tracker's order, blocking links only, closed ones kept" "$(sorted_blockers <<<"$want")" "$(sorted_blockers <<<"$out")"
echo '[]' >"$cd_/linear.json"; call linear.sh children ENG-12; check "linear: no subtask" "$EXIT_OK" "$rc"; is "linear: no subtask prints nothing" "" "$out"
call linear.sh children ENG-404; check "linear: no such item" "$EXIT_FAILED" "$rc"
FAKE_CURL_STATUS="$HTTP_SERVER_ERROR" call linear.sh children ENG-12; check "linear: the server fails" "$EXIT_FAILED" "$rc"; is "linear: a failure prints no line" "" "$out"
call linear.sh children '../x'; check "linear: a bad id" "$EXIT_USAGE" "$rc"
rm "$cd_/linear.json"

# jnode KEY SUMMARY CATEGORY BLOCKED-BY BLOCKS
jnode() {
  jq -nc --arg k "$1" --arg t "$2" --arg c "$3" --arg by "$4" --arg bl "$5" '
    def ids($x): $x | split(",") | map(select(. != ""));
    def type: {name: "Blocks", inward: "is blocked by", outward: "blocks"};
    {key: $k, fields: {summary: $t, status: {name: $c, statusCategory: {key: $c}}, parent: {key: "PROJ-12"}, subtasks: [],
      issuelinks: ([ids($by)[] | {type: type, inwardIssue: {key: .}}] + [ids($bl)[] | {type: type, outwardIssue: {key: .}}]
        + [{type: {name: "Relates", inward: "relates to", outward: "relates to"}, inwardIssue: {key: "PROJ-9"}}])}}'
}
{
  jnode PROJ-15 'Schema' done '' PROJ-13
  jnode PROJ-13 $'The\tform' indeterminate PROJ-15 PROJ-14
  jnode PROJ-14 'The page' new PROJ-13,PROJ-3 ''
  jnode PROJ-16 'Fourth' new '' ''
  jnode PROJ-17 'Fifth' new '' ''
} | jq -sc . >"$cd_/jira.json"
call jira.sh children PROJ-12; check "jira: children" "$EXIT_OK" "$rc"
want="$(lines "$(line PROJ-15 closed - Schema)" "$(line PROJ-13 open PROJ-15 'The form')" "$(line PROJ-14 open PROJ-13,PROJ-3 'The page')" \
  "$(line PROJ-16 open - Fourth)" "$(line PROJ-17 open - Fifth)")"
is "jira: every page, the tracker's order, blocking links only, closed ones kept" "$(sorted_blockers <<<"$want")" "$(sorted_blockers <<<"$out")"
echo '[]' >"$cd_/jira.json"; call jira.sh children PROJ-12; check "jira: no subtask" "$EXIT_OK" "$rc"; is "jira: no subtask prints nothing" "" "$out"
call jira.sh children PROJ-404; check "jira: no such item" "$EXIT_FAILED" "$rc"
FAKE_CURL_STATUS="$HTTP_SERVER_ERROR" call jira.sh children PROJ-12; check "jira: the server fails" "$EXIT_FAILED" "$rc"; is "jira: a failure prints no line" "" "$out"
call jira.sh children '../x'; check "jira: a bad id" "$EXIT_USAGE" "$rc"

# --- lanify.sh ----------------------------------------------------------------------------------------------------------
lanify_stub_start
L="$tmp/plain"; mkdir -p "$L"
lan() {   # lan [STDIN] -- ARGS...
  local in="$1"; shift
  out="$(cd "$L" && printf '%s' "$in" | env -i PATH="$PATH" HOME="$HOME" LANIFY_TOKEN="$token" AGENT_KIT_LANIFY_URL="$url" AGENT_KIT_LANIFY_PROJECT=DEM \
    AGENT_KIT_LANIFY_WRITE=1 bash "$adapters/lanify.sh" "$@" 2>"$tmp/err")"; rc=$?; err="$(cat "$tmp/err")"
}
lan "" children DEM-1; check "lanify: no subtask" "$EXIT_OK" "$rc"; is "lanify: no subtask prints nothing" "" "$out"
lan $'Schema\nBrief.\n\nAfter: nothing' create-slice DEM-1; a="$(tail -n 1 <<<"$out")"
lan $'The\tform\nBrief.' create-slice DEM-1; b="$(tail -n 1 <<<"$out")"
lan $'The page\nBrief.\n\nAfter: nothing' create-slice DEM-1; c="$(tail -n 1 <<<"$out")"
lan $'Of another\nBrief.' create-slice DEM-2
lan "" move "$a" Done
jq -nc --arg a "$a" --arg b "$b" --arg c "$c" '{($a): [{kind: "BLOCKS", outgoing: true, other: $b}],
  ($b): [{kind: "BLOCKS", outgoing: false, other: $a}, {kind: "BLOCKS", outgoing: true, other: $c}, {kind: "RELATED", outgoing: false, other: "DEM-4"}],
  ($c): [{kind: "BLOCKS", outgoing: false, other: $b}, {kind: "BLOCKS", outgoing: false, other: "DEM-3"}]}' >"$state/relations.json"
lan "" children DEM-1; check "lanify: children" "$EXIT_OK" "$rc"
want="$(lines "$(line "$a" closed - Schema)" "$(line "$b" open "$a" 'The form')" "$(line "$c" open "DEM-3,$b" 'The page')")"
is "lanify: the subtasks in order, blockers from the blocking links, closed ones kept" "$(sorted_blockers <<<"$want")" "$(sorted_blockers <<<"$out")"
lan "" children DEM-99; check "lanify: no such item" "$EXIT_FAILED" "$rc"
lan "" children '../x'; check "lanify: a bad id" "$EXIT_USAGE" "$rc"

# --- the contract's other homes -----------------------------------------------------------------------------------------
is "template agent-kit.json: tracker.children" 'scripts/tracker.sh children <N>' "$(jq -r '.tracker.children // ""' "$src/kit/templates/project/agent-kit.json")"
row="$(grep -E '^\| `tracker\.children`' "$src/kit/docs/project-adapter.md")"
[ -n "$row" ] || { echo "  project-adapter.md has no tracker.children row"; fails=$((fails+1)); }
for w in closed agent; do
  grep -qi "$w" <<<"$row$(grep -i -A3 'tracker\.children' "$src/kit/docs/project-adapter.md")" || { echo "  project-adapter.md: the children contract does not speak of '$w'"; fails=$((fails+1)); }
done

exit "$((fails > 0))"
