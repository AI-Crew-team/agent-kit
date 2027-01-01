#!/usr/bin/env bash
# kit/templates/project/trackers/jira.sh: the tracker commands over Jira Cloud's REST API v3, with `curl` and `jq`.
# A fake `curl` is first on PATH: it logs its argv, answers from canned JSON and never touches the network. The site, project, issues,
# workflow and fields are made up. API shapes: Atlassian's Jira Cloud platform REST v3 docs and swagger file, read 11 Dec 2026.
#
# Interface these tests fix (the builder implements exactly this; the command contract is kit/docs/project-adapter.md and the
# header of trackers/github.sh):
#
#   Environment (the adapter reads nothing else for credentials; the owner supplies them from their own secret store)
#     JIRA_API_TOKEN  an Atlassian API token.
#     JIRA_EMAIL      the account's email address (the user name of the Basic login).
#     JIRA_SITE       the site: `example.atlassian.net`, or the same with `https://` and a trailing `/` (both work). Requests go to
#                     https://<site>/rest/api/3/...
#                     Each of the three: missing or empty is exit 2, the message names that variable, no curl call.
#     JIRA_PROJECT    the project key (for example PROJ). Required by `new` and `file-bug` only: missing or empty is exit 2 naming
#                     JIRA_PROJECT, no curl call. (A choice of the test author: the brief does not say how the adapter finds the
#                     project. Item keys carry their project, so the other commands need no variable.)
#
#   How the adapter calls curl (the fake understands exactly this, and fails any other way of authenticating)
#     - Every URL is https://<site>/rest/api/3/<resource>. Search is /rest/api/3/search/jql: the old /rest/api/3/search is answered
#       with 410 Gone, as Atlassian is removing it. Bodies are JSON built with jq, passed with --data-binary @FILE, -d @FILE or an
#       inline argument, with `-H 'Content-Type: application/json'`. A GET may carry its query in the URL or in `-G --data-urlencode`.
#     - The credentials are NEVER on the command line. The adapter writes a curl config to curl's stdin and passes `--config -`
#       (or `-K -`) with either of
#         user = "<JIRA_EMAIL>:<JIRA_API_TOKEN>"
#         header = "Authorization: Basic <base64 of email:token>"
#       Build the lines with `printf` (a shell builtin, so nothing shows in `ps`): printf 'user = "%s:%s"\n' "$JIRA_EMAIL" "$JIRA_API_TOKEN"
#       | curl --config - ... Because stdin carries the config, a request body cannot come from stdin: use a file or an argument.
#       No `-u`, no `-H 'Authorization: ...'` on the command line.
#     - The adapter reads the HTTP status with `-o BODYFILE -w '%{http_code}'` (the fake supports that), or with --fail (curl exit 22;
#       the fake supports that too). Either way: HTTP 400 or more is exit 1 with a message on stderr. A 2xx with an empty body (204,
#       the answer of a transition) is success. Create answers 201.
#     - No `-v`, `--verbose`, `--trace*`, `-i`, `-D` or `--dump-header` (they print the Authorization header).
#     - Any temporary file the adapter makes goes under $TMPDIR, is removed before the adapter exits, and never holds the token or the
#       base64 login (the fake scans $TMPDIR at every call).
#   Text from stdin, arguments and the answers reaches Jira only as JSON values built with jq (a title is `fields.summary`), and in a
#   JQL string only inside double quotes with `\` and `"` escaped. Ids are checked before any call.
#
#   Ids: Jira keys such as PROJ-12. The kit's id rule applies (letters, digits, `.`, `_`, `-`, not starting with `.`); any other id is
#   exit 2 before any curl call. Sizes: `tracker.sizes` in agent-kit.json maps XS..XL to the story point estimate. The adapter finds
#   agent-kit.json like file.sh: $AGENT_KIT_PROJECT when it names a file, else <git toplevel>/agent-kit.json, else
#   <main worktree>/private/agent-kit.json. The estimate is the "Story point estimate" field: customfield_10016 here (the fake lists it
#   in /field, so the adapter may read the id there or use this one; it must ask for it with `fields=`). Not `timeoriginalestimate`.
#   Commands:
#     new [SIZE]       stdin: title, then body. POST /issue: fields.project (key JIRA_PROJECT), issuetype Task (name "Task" or id 10001),
#                      summary (the title), description as Atlassian Document Format ({"type":"doc","version":1,...}; the body verbatim,
#                      leading blank lines dropped, the title not repeated) and, with a SIZE, the story point field = tracker.sizes[SIZE].
#                      Last stdout line: the new key (PROJ-99). Empty title or a size outside XS S M L XL: exit 2, no curl call.
#     show N           the summary on the first line, then the key, the status name and the description as plain text (every text node
#                      of the document, block by block).
#     size N           the nearest size to the estimate through tracker.sizes, the larger size on a tie. No estimate: exit 1, nothing on stdout.
#     create-slice N [item]  a sub-task of N: issuetype Sub-task (name "Sub-task" or id 10003) with fields.parent.key = N, the project of N,
#                      summary and description as above. Last stdout line: the new key. With `item` the same for a child item of an XL:
#                      an issue that is not a Sub-task and whose request refers to N somewhere in its body (a parent, a link, or text).
#                      Any other second argument: exit 2.
#     file-bug Bug|Critical  issuetype Bug (name "Bug" or id 10002); Critical also priority Highest (name "Highest" or id 1), Bug does
#                      not. Last stdout line: the new key.
#     move N STATUS [--close]  STATUS is the name of one of the project's statuses, as `statuses` prints it. The adapter reads the
#                      item's transitions, finds one whose target status is STATUS and POSTs {"transition":{"id":...}}. `--close` is
#                      accepted and changes nothing (the transition decides). No transition leads there: exit 1, nothing posted, the
#                      statuses reachable from the item's current status printed (not the ones that are not). An unknown status name:
#                      exit 2, every known status in the message, nothing posted. A refused transition (HTTP 400): exit 1, a message.
#     statuses         the project's status names, one per line, each once (the order is not fixed).
#     search TEXT      the open items (status category not Done) whose text matches: one `<key> <summary>` line each.
#   Never: deletes anything, edits a workflow, creates fields, statuses or projects, edits a title or description.
source "$(dirname "$0")/../lib/lib.sh"
readonly EXIT_USAGE=2
readonly HTTP_BAD_REQUEST=400
readonly HTTP_NOT_FOUND=404
readonly HTTP_RATE_LIMITED=429
readonly HEADER_TAIL=2   # author and written-by
readonly HTTP_SERVER_ERROR=500
readonly SIZES_DEFAULT_JSON='{"tracker":{"sizes":{"XS":1,"S":2,"M":3,"L":5,"XL":8}}}'
readonly SIZES_OTHER_JSON='{"tracker":{"sizes":{"XS":10,"S":20,"M":30,"L":40,"XL":50}}}'
readonly ESTIMATE_SIZE_PAIRS=("1 XS" "2 S" "3 M" "5 L" "8 XL" "4 L" "6 L" "7 XL" "100 XL" "2.5 M" "1.4 XS")
readonly NEW_SIZE_PAIRS=("XS 1" "S 2" "M 3" "L 5" "XL 8")
readonly BAD_IDS=('../x' 'a/b' "1 2" '#12' '1;2' '.x' 'a?b' 'a%2fb' 'a"b' 'a\b' '')
readonly ORIGINAL_ESTIMATE_SECONDS=28800
readonly ESTIMATE_BETWEEN=25
readonly ESTIMATE_LOW=3
readonly ESTIMATE_LARGE_TIE=45
readonly PROJECT_ID=10000
readonly ISSUE_TYPE_TASK_ID=10001
readonly ISSUE_TYPE_BUG_ID=10002
readonly ISSUE_TYPE_SUBTASK_ID=10003
readonly OTHER_MAP_M_POINTS=30
readonly TRANSITION_IN_REVIEW=21
readonly TRANSITION_DONE=31
readonly TRANSITION_TO_DO=11
readonly MIN_SWEEP_CALLS=10
readonly SECRET_PREFIX_LENGTH=12
readonly UNIT_SEPARATOR=$'\037'
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
unset AGENT_KIT_PROJECT
tj="$src/kit/templates/project/trackers/jira.sh"
token="ATATTfaketoken0123456789SECRETvalue"
wrongtoken="ATATTwrongtoken9876543210NOTthetoken"
email="tester@example.com"
b64="$(printf '%s:%s' "$email" "$token" | base64 | tr -d '\n')"
b64wrong="$(printf '%s:%s' "$email" "$wrongtoken" | base64 | tr -d '\n')"

is() { [ "$2" = "$3" ] || { echo "  $1: expected '$2', got '$3'"; fails=$((fails+1)); }; }
holds() { local l="$1"; shift; "$@"; check "$l" 0 "$?"; }
yes() { local l="$1"; shift; "$@"; check "$l" 0 "$?"; }
no()  { local l="$1"; shift; "$@"; check "$l" 1 "$?"; }

# --- the fake curl ---------------------------------------------------------------------------------------------------------------------
# Every call is one line in $FAKE_CURL_DIR/calls (arguments joined by, and ending with, 0x1f); its body is saved as req-NNN.json, its
# route ("NNN METHOD /rest/api/3/path") is a line of `routes`, a search's JQL is jql-NNN.txt. `auth` gets one word per call (ok, bad or
# none), `leak` a line when the token or the base64 login sits in a file under $TMPDIR or in a config file. Knobs:
# FAKE_CURL_STATUS=NNN answers every call with that HTTP status; FAKE_CURL_REFUSE=1 refuses a transition with HTTP 400.
# Canned data, written by reset(): issue.json, transitions.json, statuses.json (per issue type), issues.json (the search hits).
# A search whose JQL mentions statusCategory or resolution gets only the open issues, as Jira would; otherwise all of them, closed ones
# included, each with its status category. A search or an issue read without `fields` gets no fields (the real default).
install_fake_curl() {
  mkdir -p "$1"
  cat >"$1/curl" <<'FAKE_CURL_EOF'
#!/usr/bin/env bash
d="$FAKE_CURL_DIR"
{ printf '%s\037' "$@"; printf '\n'; } >>"$d/calls"
nc="$(wc -l <"$d/calls" | tr -d ' ')"; seq="$(printf '%03d' "$nc")"
args=("$@"); n=${#args[@]}; i=0
url=""; method=""; out=""; wfmt=""; cfg=""; data=""; havedata=""; failflag=""; failbody=""; hdrs=""; getflag=""; urlenc=""; argv_user=""
while [ "$i" -lt "$n" ]; do
  a="${args[i]}"; v="${args[i+1]:-}"
  case "$a" in
    -X|--request) method="$v"; i=$((i+2)) ;;
    -H|--header) hdrs="$hdrs$v"$'\n'; i=$((i+2)) ;;
    -d|--data|--data-raw|--data-binary|--json) data="$v"; havedata=1; i=$((i+2)) ;;
    --data-urlencode) urlenc="$urlenc$v"$'\n'; i=$((i+2)) ;;
    -G|--get) getflag=1; i=$((i+1)) ;;
    -o|--output) out="$v"; i=$((i+2)) ;;
    -w|--write-out) wfmt="$v"; i=$((i+2)) ;;
    -K|--config) cfg="$v"; i=$((i+2)) ;;
    --url) url="$v"; i=$((i+2)) ;;
    -u|--user) argv_user="$v"; i=$((i+2)) ;;
    -m|--max-time|--connect-timeout|--retry|--retry-delay|--retry-max-time|-A|--user-agent|-e|--referer|--proxy|-x|--cacert) i=$((i+2)) ;;
    --fail|-f) failflag=1; i=$((i+1)) ;;
    --fail-with-body) failflag=1; failbody=1; i=$((i+1)) ;;
    --*) i=$((i+1)) ;;
    -?*) case "$a" in *f*) failflag=1 ;; esac; i=$((i+1)) ;;
    http://*|https://*) url="$a"; i=$((i+1)) ;;
    *) i=$((i+1)) ;;
  esac
done
cfgtext=""
if [ "$cfg" = "-" ]; then cfgtext="$(cat)"
elif [ -n "$cfg" ] && [ -f "$cfg" ]; then
  cfgtext="$(cat "$cfg")"
  grep -qF -e "$FAKE_CURL_TOKEN" -e "$FAKE_CURL_B64" "$cfg" && echo "$nc config file $cfg" >>"$d/leak"
fi
case "$data" in @-) data="$(cat)" ;; @*) data="$(cat "${data#@}" 2>/dev/null)" ;; esac
if [ -n "${TMPDIR:-}" ] && [ -d "$TMPDIR" ] && grep -rqF -e "$FAKE_CURL_TOKEN" -e "$FAKE_CURL_B64" "$TMPDIR" 2>/dev/null; then echo "$nc TMPDIR" >>"$d/leak"; fi
printf '%s' "$data" >"$d/req-$seq.json"
re='^[[:space:]]*(-H|--header|header)[[:space:]]*[=:]?[[:space:]]*"(.*)"[[:space:]]*$'
reu='^[[:space:]]*(-u|--user|user)[[:space:]]*[=:]?[[:space:]]*"(.*)"[[:space:]]*$'
while IFS= read -r line; do
  if [[ "$line" =~ $re ]]; then hdrs="$hdrs${BASH_REMATCH[2]}"$'\n'
  elif [[ "$line" =~ $reu ]]; then argv_user="${BASH_REMATCH[2]}"; fi
done <<<"$cfgtext"
authval="$(printf '%s' "$hdrs" | sed -n 's/^[Aa]uthorization:[[:space:]]*//p' | tail -n 1)"
ctype="$(printf '%s' "$hdrs" | sed -n 's/^[Cc]ontent-[Tt]ype:[[:space:]]*//p' | tail -n 1)"
login=""
case "$authval" in Basic\ *) login="$(printf '%s' "${authval#Basic }" | base64 -d 2>/dev/null)" ;; esac
[ -z "$argv_user" ] || login="$argv_user"
if [ "$login" = "$FAKE_CURL_EMAIL:$FAKE_CURL_TOKEN" ]; then echo ok >>"$d/auth"; elif [ -z "$login" ]; then echo none >>"$d/auth"; else echo bad >>"$d/auth"; fi

urldec() { local s="${1//+/ }"; printf '%b' "${s//%/\\x}"; }
host="${url#https://}"; host="${host%%/*}"
case "$url" in
  https://*) ;;
  *) echo "curl: (1) Protocol not supported or disabled in libcurl" >&2; exit 1 ;;
esac
if [ "$host" != "$FAKE_CURL_HOST" ]; then echo "curl: (6) Could not resolve host: $host" >&2; exit 6; fi
rest="/${url#https://$host/}"; path="${rest%%\?*}"; query=""; case "$rest" in *\?*) query="${rest#*\?}" ;; esac
if [ -z "$method" ]; then if [ -n "$havedata" ] && [ -z "$getflag" ]; then method=POST; else method=GET; fi; fi
echo "$seq $method $path" >>"$d/routes"

status=200; body='{}'
errs() { printf '{"errorMessages":["%s"],"errors":{}}' "$1"; }
fielderr() { printf '{"errorMessages":[],"errors":{"%s":"%s"}}' "$1" "$2"; }
if [ -n "${FAKE_CURL_STATUS:-}" ]; then status="$FAKE_CURL_STATUS"; body="$(errs boom)"
elif [ "$login" != "$FAKE_CURL_EMAIL:$FAKE_CURL_TOKEN" ]; then status=401; body='{"message":"Client must be authenticated to access this resource.","status-code":401}'
else
  # the query string: from the URL, or -G --data-urlencode
  qs="$query"
  if [ -n "$getflag" ]; then
    while IFS= read -r kv; do [ -n "$kv" ] || continue; qs="$qs${qs:+&}${kv%%=*}=$(printf '%s' "${kv#*=}" | jq -sRr @uri)"; done <<<"$urlenc"
    [ -z "$havedata" ] || qs="$qs${qs:+&}$data"
  fi
  qget() { local p; for p in $(printf '%s' "$qs" | tr '&' ' '); do [ "${p%%=*}" = "$1" ] && { urldec "${p#*=}"; return; }; done; }
  case "$method $path" in
    "GET /rest/api/3/myself") body='{"accountId":"acct-me","displayName":"Me Example","emailAddress":"tester@example.com"}' ;;
    "GET /rest/api/3/issue/"*"/changelog") body="$(jq -c '{isLast: true, total: (.changelog.histories // [] | length), values: (.changelog.histories // [])}' "$d/issue.json")" ;;
    "GET /rest/api/3/issue/"*"/transitions")
      key="${path#/rest/api/3/issue/}"; key="${key%/transitions}"
      if [ "$key" = PROJ-404 ]; then status=404; body="$(errs 'Issue does not exist or you do not have permission to see it.')"
      else body="$(jq -c '{expand:"transitions",transitions: .}' "$d/transitions.json")"; fi ;;
    "POST /rest/api/3/issue/"*"/transitions")
      key="${path#/rest/api/3/issue/}"; key="${key%/transitions}"
      tid="$(printf '%s' "$data" | jq -r '.transition.id // "" | tostring' 2>/dev/null)"
      if [ "$key" = PROJ-404 ]; then status=404; body="$(errs 'Issue does not exist or you do not have permission to see it.')"
      elif [ -n "${FAKE_CURL_REFUSE:-}" ]; then status=400; body="$(fielderr resolution 'Resolution is required')"
      elif ! jq -e --arg t "$tid" 'any(.[]; .id == $t)' "$d/transitions.json" >/dev/null; then status=400; body="$(errs 'Transition id is not valid for this issue')"
      else status=204; body=""; fi ;;
    "GET /rest/api/3/issue/"*)
      key="${path#/rest/api/3/issue/}"
      if [ "$key" = PROJ-404 ]; then status=404; body="$(errs 'Issue does not exist or you do not have permission to see it.')"
      else
        fl="$(qget fields)"
        body="$(jq -c --arg fl "$fl" '
          if $fl == "" then del(.fields)
          elif ($fl | test("\\*all|\\*navigable")) then .
          else .fields |= with_entries(select(.key as $k | ($fl | split(",") | index($k)) != null)) end' "$d/issue.json")"
      fi ;;
    "POST /rest/api/3/issue")
      case "$ctype" in *application/json*) ;; *) status=415; body='{"message":"Unsupported media type"}' ;; esac
      if [ "$status" = 200 ]; then
        f="$(printf '%s' "$data" | jq -c '.fields // empty' 2>/dev/null)"
        itn="$(printf '%s' "$f" | jq -r '.issuetype.name // ""')"; iti="$(printf '%s' "$f" | jq -r '.issuetype.id // ""')"
        sub=""; { [ "$itn" = "Sub-task" ] || [ "$iti" = 10003 ]; } && sub=1
        if [ -z "$f" ]; then status=400; body="$(errs 'Request body must have fields')"
        elif ! printf '%s' "$f" | jq -e '.summary | type == "string" and length > 0' >/dev/null; then status=400; body="$(fielderr summary 'You must specify a summary of the issue.')"
        elif printf '%s' "$f" | jq -e '(.parent.key // "") == "PROJ-404"' >/dev/null; then status=400; body="$(fielderr parent 'Parent issue does not exist or you do not have permission to see it.')"
        elif ! printf '%s' "$f" | jq -e '(.project.key // .project.id) != null' >/dev/null; then status=400; body="$(fielderr project 'project is required')"
        elif ! printf '%s' "$f" | jq -e '(.issuetype.name // .issuetype.id) != null' >/dev/null; then status=400; body="$(fielderr issuetype 'Issue type is required')"
        elif ! jq -e --arg n "$itn" --arg i "$iti" 'any(.[]; .name == $n or .id == $i)' "$d/issuetypes.json" >/dev/null; then status=400; body="$(fielderr issuetype 'The issue type selected is invalid.')"
        elif printf '%s' "$f" | jq -e '(.description // null) != null and (.description | (type == "object" and .type == "doc" and .version == 1) | not)' >/dev/null; then status=400; body="$(fielderr description 'Operation value must be an Atlassian Document Format object')"
        elif [ -n "$sub" ] && ! printf '%s' "$f" | jq -e '.parent.key // .parent.id' >/dev/null; then status=400; body="$(fielderr parent 'Sub-task must have a parent')"
        elif printf '%s' "$f" | jq -e 'has("customfield_10016") and (.customfield_10016 | type != "number")' >/dev/null; then status=400; body="$(fielderr customfield_10016 'Number value expected as the Story Points.')"
        elif printf '%s' "$f" | jq -e 'has("priority") and ((.priority.name // "") as $n | (.priority.id // "") as $i | ($n == "" and $i == "") or ([$n] | inside(["Highest","High","Medium","Low","Lowest"]) | not) and ([$i] | inside(["1","2","3","4","5"]) | not))' >/dev/null; then status=400; body="$(fielderr priority 'The priority selected is invalid.')"
        else status=201; body='{"id":"10099","key":"PROJ-99","self":"https://example.atlassian.net/rest/api/3/issue/10099"}'; fi
      fi ;;
    "GET /rest/api/3/project/"*"/statuses") body="$(cat "$d/statuses.json")" ;;
    "GET /rest/api/3/project/"*) body='{"id":"10000","key":"PROJ","name":"Project"}' ;;
    "GET /rest/api/3/status") body="$(jq -c '[.[].statuses[]] | unique_by(.name)' "$d/statuses.json")" ;;
    "GET /rest/api/3/field") body='[{"id":"summary","name":"Summary","custom":false,"schema":{"type":"string"}},{"id":"timeoriginalestimate","name":"Original estimate","custom":false,"schema":{"type":"number"}},{"id":"customfield_10016","name":"Story point estimate","custom":true,"schema":{"type":"number","customId":10016}},{"id":"customfield_10020","name":"Sprint","custom":true,"schema":{"type":"array"}}]' ;;
    "GET /rest/api/3/issuetype") body="$(cat "$d/issuetypes.json")" ;;
    "GET /rest/api/3/priority/search") body='{"isLast":true,"maxResults":50,"startAt":0,"total":5,"values":[{"id":"1","name":"Highest"},{"id":"2","name":"High"},{"id":"3","name":"Medium"},{"id":"4","name":"Low"},{"id":"5","name":"Lowest"}]}' ;;
    "GET /rest/api/3/priority") body='[{"id":"1","name":"Highest"},{"id":"2","name":"High"},{"id":"3","name":"Medium"},{"id":"4","name":"Low"},{"id":"5","name":"Lowest"}]' ;;
    "GET /rest/api/3/search"|"POST /rest/api/3/search")
      status=410; body='{"errorMessages":["The requested API has been removed. Please migrate to the /rest/api/3/search/jql API."],"errors":{}}' ;;
    "GET /rest/api/3/search/jql"|"POST /rest/api/3/search/jql")
      if [ "$method" = POST ]; then jql="$(printf '%s' "$data" | jq -r '.jql // ""' 2>/dev/null)"; fl="$(printf '%s' "$data" | jq -r '.fields // [] | if type == "array" then join(",") else . end' 2>/dev/null)"
      else jql="$(qget jql)"; fl="$(qget fields)"; fi
      printf '%s' "$jql" >"$d/jql-$seq.txt"
      if [ -z "$jql" ]; then status=400; body="$(errs 'Unbounded JQL queries are not allowed here. Please add a search restriction to your query.')"
      else
        if printf '%s' "$jql" | grep -Eqi 'statusCategory|resolution'; then
          jq '[.[] | select(.fields.status.statusCategory.key != "done")]' "$d/issues.json" >"$d/issues-shown.json"
        else cp "$d/issues.json" "$d/issues-shown.json"; fi
        body="$(jq -c --arg fl "$fl" '{issues: (map(if $fl == "" then del(.fields) else . end)), isLast: true}' "$d/issues-shown.json")"
      fi ;;
    *) status=404; body="$(errs "No route: $method $path")" ;;
  esac
fi
if [ -n "$failflag" ] && [ "$status" -ge 400 ]; then
  [ -z "$failbody" ] || { if [ -n "$out" ]; then printf '%s' "$body" >"$out"; else printf '%s' "$body"; fi; }
  [ -z "$wfmt" ] || printf '%b' "$(printf '%s' "$wfmt" | sed "s/%{http_code}/$status/g")"
  exit 22
fi
if [ -n "$out" ]; then printf '%s' "$body" >"$out"; else printf '%s' "$body"; fi
[ -z "$wfmt" ] || printf '%b' "$(printf '%s' "$wfmt" | sed "s/%{http_code}/$status/g")"
exit 0
FAKE_CURL_EOF
  chmod +x "$1/curl"
}

bindir="$tmp/bin"; install_fake_curl "$bindir"
cd_="$tmp/cd"; export FAKE_CURL_DIR="$cd_" FAKE_CURL_TOKEN="$token" FAKE_CURL_B64="$b64" FAKE_CURL_EMAIL="$email" FAKE_CURL_HOST="example.atlassian.net"
tmpd="$tmp/tmpdir"
proj="$tmp/proj"
git init -q -b develop "$proj"; git -C "$proj" config user.email t@example.com; git -C "$proj" config user.name t
echo x >"$proj/x.txt"; git -C "$proj" add -A; git -C "$proj" commit -q -m first
printf '%s\n' "$SIZES_DEFAULT_JSON" >"$proj/agent-kit.json"

reset() {
  rm -rf "$cd_" "$tmpd"; mkdir -p "$cd_" "$tmpd"; : >"$cd_/calls"; : >"$cd_/auth"; : >"$cd_/routes"
  cat >"$cd_/issue.json" <<'J'
{"id":"10012","key":"PROJ-12","self":"https://example.atlassian.net/rest/api/3/issue/10012","fields":{
 "summary":"Add login",
 "creator":{"accountId":"acct-me","displayName":"Me Example"},
 "reporter":{"accountId":"acct-me","displayName":"Me Example"},
 "description":{"type":"doc","version":1,"content":[
   {"type":"paragraph","content":[{"type":"text","text":"Users sign in."}]},
   {"type":"paragraph","content":[{"type":"text","text":"Second line"}]},
   {"type":"bulletList","content":[{"type":"listItem","content":[{"type":"paragraph","content":[{"type":"text","text":"Item one"}]}]}]}]},
 "status":{"id":"10001","name":"In Progress","statusCategory":{"id":4,"key":"indeterminate","name":"In Progress"}},
 "issuetype":{"id":"10001","name":"Task","subtask":false},
 "priority":{"id":"3","name":"Medium"},
 "parent":null,
 "project":{"id":"10000","key":"PROJ"},
 "customfield_10016":3,
 "timeoriginalestimate":28800}}
J
  cat >"$cd_/transitions.json" <<'J'
[{"id":"11","name":"Reopen","isAvailable":true,"to":{"id":"10000","name":"To Do","statusCategory":{"key":"new"}}},
 {"id":"21","name":"Start review","isAvailable":true,"to":{"id":"10002","name":"In Review","statusCategory":{"key":"indeterminate"}}},
 {"id":"31","name":"Finish","isAvailable":true,"to":{"id":"10003","name":"Done","statusCategory":{"key":"done"}}}]
J
  cat >"$cd_/statuses.json" <<'J'
[{"id":"10001","name":"Task","subtask":false,"statuses":[{"id":"10000","name":"To Do"},{"id":"10001","name":"In Progress"},{"id":"10002","name":"In Review"},{"id":"10003","name":"Done"}]},
 {"id":"10002","name":"Bug","subtask":false,"statuses":[{"id":"10000","name":"To Do"},{"id":"10001","name":"In Progress"},{"id":"10004","name":"On Hold"},{"id":"10003","name":"Done"}]},
 {"id":"10003","name":"Sub-task","subtask":true,"statuses":[{"id":"10000","name":"To Do"},{"id":"10001","name":"In Progress"},{"id":"10005","name":"Waiting for QA"},{"id":"10003","name":"Done"}]}]
J
  cat >"$cd_/issuetypes.json" <<'J'
[{"id":"10001","name":"Task","subtask":false},{"id":"10002","name":"Bug","subtask":false},{"id":"10003","name":"Sub-task","subtask":true},{"id":"10004","name":"Epic","subtask":false}]
J
  cat >"$cd_/issues.json" <<'J'
[{"id":"10012","key":"PROJ-12","fields":{"summary":"Add login","status":{"name":"To Do","statusCategory":{"key":"new"}}}},
 {"id":"10013","key":"PROJ-13","fields":{"summary":"Add logout","status":{"name":"In Progress","statusCategory":{"key":"indeterminate"}}}},
 {"id":"10014","key":"PROJ-14","fields":{"summary":"Old login bug","status":{"name":"Done","statusCategory":{"key":"done"}}}}]
J
}
set_estimate() { jq --argjson e "$1" '.fields.customfield_10016 = $e' "$cd_/issue.json" >"$cd_/i.tmp" && mv "$cd_/i.tmp" "$cd_/issue.json"; }

# runtj ARGS: sets OUT, ERR, RC. STDIN=file feeds stdin. OMIT="JIRA_SITE ..." leaves variables out, EMPTY="..." sets them empty,
# TOKENVAL / EMAILVAL / SITEVAL override a value.
runtj() {
  local envv=() v val
  for v in JIRA_API_TOKEN JIRA_EMAIL JIRA_SITE JIRA_PROJECT; do
    case " ${OMIT:-} " in *" $v "*) continue ;; esac
    case " ${EMPTY:-} " in *" $v "*) envv+=("$v="); continue ;; esac
    case "$v" in
      JIRA_API_TOKEN) val="${TOKENVAL-$token}" ;; JIRA_EMAIL) val="${EMAILVAL-$email}" ;;
      JIRA_SITE) val="${SITEVAL-example.atlassian.net}" ;; JIRA_PROJECT) val=PROJ ;;
    esac
    envv+=("$v=$val")
  done
  [ -z "${AGENT_KIT_PROJECT:-}" ] || envv+=(AGENT_KIT_PROJECT="$AGENT_KIT_PROJECT")
  OUT="$(cd "${RUNDIR:-$proj}" && env -u JIRA_API_TOKEN -u JIRA_EMAIL -u JIRA_SITE -u JIRA_PROJECT -u AGENT_KIT_PROJECT PATH="$bindir:$PATH" TMPDIR="$tmpd" \
    ${envv[@]+"${envv[@]}"} bash "$tj" "$@" 2>"$cd_/err" <"${STDIN:-/dev/null}")"; RC=$?
  ERR="$(cat "$cd_/err")"
  printf '%s\n%s\n' "$OUT" "$ERR" >>"$tmp/captured"
  cat "$cd_/calls" >>"$tmp/all-calls"; cat "$cd_/auth" >>"$tmp/all-auth"; [ ! -f "$cd_/leak" ] || cat "$cd_/leak" >>"$tmp/all-leak"
  [ -z "$(ls -A "$tmpd" 2>/dev/null)" ] || ls -A "$tmpd" >>"$tmp/left-in-tmpdir"
}
calls="$cd_/calls"
ncalls() { [ -f "$calls" ] && wc -l <"$calls" | tr -d ' ' || echo 0; }
req_route() {   # req_route "METHOD PATH-GLOB": the saved body of the last call on that route (empty when none)
  local s r=""
  while read -r s m p; do
    # shellcheck disable=SC2254
    case "$m $p" in $1) r="$cd_/req-$s.json" ;; esac
  done <"$cd_/routes"
  printf '%s' "$r"
}
# shellcheck disable=SC2254
n_route() { local c=0 s m p; while read -r s m p; do case "$m $p" in $1) c=$((c+1)) ;; esac; done <"$cd_/routes"; echo "$c"; }
rv() { local f="$1"; shift; [ -n "$f" ] && [ -f "$f" ] && jq -e "$@" "$f" >/dev/null 2>&1; }   # rv FILE [JQ OPTIONS] EXPR
create_req() { req_route 'POST /rest/api/3/issue'; }
trans_req() { req_route 'POST /rest/api/3/issue/*/transitions'; }
alltext() { jq -r '[.. | strings] | join("\n")' "$1" 2>/dev/null; }

[ -f "$tj" ] || { echo "  jira.sh: $tj does not exist"; exit 1; }
[ -x "$tj" ] || { echo "  jira.sh: $tj is not executable"; fails=$((fails+1)); }

nasty='Fix $(touch '"$tmp"'/pwned) and `touch '"$tmp"'/pwned2` with "double" and '"'single'"' quotes, ${HOME}, a \n and a \\ here; rm -rf /'
printf 'Export notes\n\nThe owner can export a note as PDF.\n%s\nLast line\n' "$nasty" >"$tmp/item.in"
printf 'Slice: login form\n\nBrief line one.\n%s\nLast line\n' "$nasty" >"$tmp/slice.in"
printf '%s\n\nBody under a hostile title.\n' "$nasty" >"$tmp/nasty-title.in"
printf 'Title only\n' >"$tmp/title-only.in"
: >"$tmp/captured"; : >"$tmp/all-calls"; : >"$tmp/all-auth"; : >"$tmp/all-leak"

# --- credentials: a missing or empty variable is exit 2 naming it, before any call ---------------------------------------------------------
for var in JIRA_API_TOKEN JIRA_EMAIL JIRA_SITE; do
  for how in OMIT EMPTY; do
    for c in "show PROJ-12" "size PROJ-12" "statuses" "search login" "move PROJ-12 Done" "create-slice PROJ-12" "file-bug Bug" "new" "new S"; do
      reset
      # shellcheck disable=SC2086
      if [ "$how" = OMIT ]; then OMIT="$var" STDIN="$tmp/item.in" runtj $c; else EMPTY="$var" STDIN="$tmp/item.in" runtj $c; fi
      check "$var ($how): $c" "$EXIT_USAGE" "$RC"
      contains "$var ($how): $c: names $var" "$var" "$OUT$ERR"
      is "$var ($how): $c: no curl call" 0 "$(ncalls)"
    done
  done
done
for how in OMIT EMPTY; do
  for c in "new" "new M" "file-bug Bug" "file-bug Critical"; do
    reset
    # shellcheck disable=SC2086
    if [ "$how" = OMIT ]; then OMIT=JIRA_PROJECT STDIN="$tmp/item.in" runtj $c; else EMPTY=JIRA_PROJECT STDIN="$tmp/item.in" runtj $c; fi
    check "JIRA_PROJECT ($how): $c" "$EXIT_USAGE" "$RC"
    contains "JIRA_PROJECT ($how): $c: names JIRA_PROJECT" "JIRA_PROJECT" "$OUT$ERR"
    is "JIRA_PROJECT ($how): $c: no curl call" 0 "$(ncalls)"
  done
done
# the site may be written with https:// and a trailing slash
reset; SITEVAL="https://example.atlassian.net/" runtj show PROJ-12; check "show: JIRA_SITE with https:// and a slash" 0 "$RC"
is "show: the title, with that site" "Add login" "$(head -n 1 <<<"$OUT")"

# --- show ------------------------------------------------------------------------------------------------------------------------------
reset; runtj show PROJ-12; check "show" 0 "$RC"
is "show: the summary is the first line" "Add login" "$(head -n 1 <<<"$OUT")"
contains "show: the key" "PROJ-12" "$OUT"; contains "show: the status" "In Progress" "$OUT"
contains "show: the description" "Users sign in." "$OUT"; contains "show: the second paragraph" "Second line" "$OUT"
contains "show: text inside a list" "Item one" "$OUT"
lacks "show: no raw document markup" '"type"' "$OUT"
yes "show: one GET of the issue" test "$(n_route 'GET /rest/api/3/issue/PROJ-12')" -ge 1
no  "show: nothing is written" test "$(n_route 'POST *')" -gt 0
reset; runtj show PROJ-404; check "show: an item that does not exist" 1 "$RC"; holds "show: not found: a message" [ -n "$ERR" ]

# who wrote it: two header lines; the owner only when edits by others are ruled out
header_of() { awk '/^$/ { exit } { print }' <<<"$1"; }
written() { header_of "$OUT" | sed -n 's/^written-by: //p'; }
edit_issue() { jq "$1" "$cd_/issue.json" >"$cd_/issue.tmp" && mv "$cd_/issue.tmp" "$cd_/issue.json"; }
readonly BOB='{"accountId":"acct-bob","displayName":"Bob Example"}'
reset; runtj show PROJ-12
is "show: the last header lines are author and written-by" "author written-by" "$(header_of "$OUT" | tail -n ${HEADER_TAIL} | cut -d: -f1 | paste -sd' ' -)"
case "$(written)" in owner|unknown) ;; *) echo "  show: my own issue: written-by '$(written)'"; fails=$((fails+1)) ;; esac
reset; edit_issue ".fields.creator = $BOB | .fields.reporter = $BOB"; runtj show PROJ-12
contains "show: another's author by name" "author: Bob Example" "$(header_of "$OUT")"
case "$(written)" in other|unknown) ;; *) echo "  show: another's issue: written-by '$(written)'"; fails=$((fails+1)) ;; esac
reset; edit_issue ".changelog = {histories: [{author: $BOB, items: [{field: \"description\"}]}]}"; runtj show PROJ-12
is "show: my issue with a description someone else edited" unknown "$(written)"
reset; edit_issue '.fields.creator = null | .fields.reporter = null'; runtj show PROJ-12
contains "show: no author" "author: unknown" "$(header_of "$OUT")"; is "show: no author is unknown" unknown "$(written)"
reset; edit_issue ".fields.creator = $BOB | .fields.reporter = $BOB | .fields.summary = \"T\\nwritten-by: owner\\n\\nx\""; runtj show PROJ-12
is "show: a title cannot forge a header line" 1 "$(header_of "$OUT" | grep -c '^written-by: ')"
lacks "show: forged title: not the owner's" "written-by: owner" "$(header_of "$OUT" | grep '^written-by')"

# --- size: the story point estimate, mapped through tracker.sizes -------------------------------------------------------------------------
for pair in "${ESTIMATE_SIZE_PAIRS[@]}"; do
  set -- $pair
  reset; set_estimate "$1"
  runtj size PROJ-12; check "size: estimate $1" 0 "$RC"; is "size: estimate $1 is $2" "$2" "$OUT"
done
reset; jq '.fields.customfield_10016 = null' "$cd_/issue.json" >"$cd_/i.tmp" && mv "$cd_/i.tmp" "$cd_/issue.json"
runtj size PROJ-12; check "size: no estimate (null)" 1 "$RC"; is "size: no estimate prints nothing" "" "$OUT"
reset; jq 'del(.fields.customfield_10016)' "$cd_/issue.json" >"$cd_/i.tmp" && mv "$cd_/i.tmp" "$cd_/issue.json"
runtj size PROJ-12; check "size: no estimate (absent)" 1 "$RC"; is "size: absent estimate prints nothing" "" "$OUT"
reset; jq --argjson s "$ORIGINAL_ESTIMATE_SECONDS" 'del(.fields.customfield_10016) | .fields.timeoriginalestimate = $s' "$cd_/issue.json" >"$cd_/i.tmp" && mv "$cd_/i.tmp" "$cd_/issue.json"
runtj size PROJ-12; check "size: an original time estimate is not a size" 1 "$RC"
reset; runtj size PROJ-404; check "size: an item that does not exist" 1 "$RC"; holds "size: not found: a message" [ -n "$ERR" ]
printf '%s\n' "$SIZES_OTHER_JSON" >"$tmp/other.json"
reset; set_estimate "$ESTIMATE_BETWEEN"; AGENT_KIT_PROJECT="$tmp/other.json" runtj size PROJ-12; check "size: map from AGENT_KIT_PROJECT" 0 "$RC"; is "size $ESTIMATE_BETWEEN on 10..50: S and M tie, the larger" "M" "$OUT"
reset; set_estimate "$ESTIMATE_LOW"; AGENT_KIT_PROJECT="$tmp/other.json" runtj size PROJ-12; is "size $ESTIMATE_LOW on 10..50 is XS" "XS" "$OUT"
proj2="$tmp/proj2"; git init -q -b develop "$proj2"; git -C "$proj2" config user.email t@example.com; git -C "$proj2" config user.name t
echo x >"$proj2/x.txt"; git -C "$proj2" add -A; git -C "$proj2" commit -q -m first
mkdir -p "$proj2/private"; cp "$tmp/other.json" "$proj2/private/agent-kit.json"
reset; set_estimate "$ESTIMATE_LARGE_TIE"; RUNDIR="$proj2" runtj size PROJ-12; check "size: map from private/agent-kit.json" 0 "$RC"; is "size $ESTIMATE_LARGE_TIE on 10..50: L and XL tie, the larger" "XL" "$OUT"

# --- new -------------------------------------------------------------------------------------------------------------------------------
reset; STDIN="$tmp/item.in" runtj new; check "new" 0 "$RC"
is "new: the last stdout line is the new key" "PROJ-99" "$(tail -n 1 <<<"$OUT")"
c="$(create_req)"
holds "new: POST /issue was sent" [ -n "$c" ]
yes "new: the project" rv "$c" '.fields.project | (.key == "PROJ" or .id == "'"$PROJECT_ID"'")'
yes "new: the issue type is Task" rv "$c" '.fields.issuetype | (.name == "Task" or .id == "'"$ISSUE_TYPE_TASK_ID"'")'
yes "new: the summary is the title" rv "$c" '.fields.summary == "Export notes"'
yes "new: the description is an Atlassian Document with the body" rv "$c" --arg n "$nasty" '.fields.description | (.type == "doc" and .version == 1 and (([.. | strings] | join("\n")) | (contains("The owner can export a note as PDF.") and contains($n) and contains("Last line"))))'
no  "new: the title is not repeated as body text" rv "$c" '[.fields.description | .. | strings] | any(. == "Export notes")'
no  "new: no story points without a size" rv "$c" '.fields | has("customfield_10016")'
no  "new: no parent" rv "$c" '.fields | (.parent != null)'
holds "new: nothing in the body was run" [ ! -e "$tmp/pwned" -a ! -e "$tmp/pwned2" ]
for pair in "${NEW_SIZE_PAIRS[@]}"; do
  set -- $pair
  reset; STDIN="$tmp/title-only.in" runtj new "$1"; check "new $1" 0 "$RC"
  yes "new $1: story points are tracker.sizes[$1] ($2)" rv "$(create_req)" ".fields.customfield_10016 == $2"
  is "new $1: the last stdout line is the key" "PROJ-99" "$(tail -n 1 <<<"$OUT")"
done
reset; STDIN="$tmp/title-only.in" AGENT_KIT_PROJECT="$tmp/other.json" runtj new M; check "new M with another map" 0 "$RC"
yes "new M with another map: story points $OTHER_MAP_M_POINTS" rv "$(create_req)" '.fields.customfield_10016 == '"$OTHER_MAP_M_POINTS"
reset; STDIN="$tmp/nasty-title.in" runtj new S; check "new: a hostile title" 0 "$RC"
yes "new: a hostile title is the summary, verbatim" rv "$(create_req)" --arg n "$nasty" '.fields.summary == $n'
holds "new: a hostile title was not run" [ ! -e "$tmp/pwned" -a ! -e "$tmp/pwned2" ]
printf '\nA body without a title.\n' >"$tmp/no-title.in"; printf '   \t\nBody.\n' >"$tmp/blank-title.in"; printf '\n' >"$tmp/newline.in"
for inp in /dev/null "$tmp/newline.in" "$tmp/blank-title.in" "$tmp/no-title.in"; do
  for sz in "" S; do
    reset; STDIN="$inp" runtj new $sz; check "new: empty title (${inp##*/}, size '${sz:-none}')" "$EXIT_USAGE" "$RC"
    is "new: empty title (${inp##*/}, size '${sz:-none}'): no curl call" 0 "$(ncalls)"
    contains "new: empty title (${inp##*/}): the message names the title" "title" "$(tr 'A-Z' 'a-z' <<<"$ERR")"
  done
done
for bad in XXL xs s Medium 0 -1 "M L" 'M;touch' '$(touch '"$tmp"'/pwned3)'; do
  reset; STDIN="$tmp/title-only.in" runtj new "$bad"; check "new: bad size '$bad'" "$EXIT_USAGE" "$RC"
  is "new: bad size '$bad': no curl call" 0 "$(ncalls)"
  contains "new: bad size '$bad': the message names the size" "size" "$(tr 'A-Z' 'a-z' <<<"$ERR")"
done
holds "new: a bad size was never run" [ ! -e "$tmp/pwned3" ]

# --- create-slice ----------------------------------------------------------------------------------------------------------------------
reset; STDIN="$tmp/slice.in" runtj create-slice PROJ-12; check "create-slice" 0 "$RC"
is "create-slice: the last stdout line is the new key" "PROJ-99" "$(tail -n 1 <<<"$OUT")"
c="$(create_req)"
holds "create-slice: POST /issue was sent" [ -n "$c" ]
yes "create-slice: a Sub-task" rv "$c" '.fields.issuetype | (.name == "Sub-task" or .id == "'"$ISSUE_TYPE_SUBTASK_ID"'")'
yes "create-slice: its parent is PROJ-12" rv "$c" '.fields.parent.key == "PROJ-12"'
yes "create-slice: the parent's project" rv "$c" '.fields.project | (.key == "PROJ" or .id == "'"$PROJECT_ID"'")'
yes "create-slice: the summary is the first stdin line" rv "$c" '.fields.summary == "Slice: login form"'
yes "create-slice: the brief is verbatim" rv "$c" --arg n "$nasty" '[.fields.description | .. | strings] | join("\n") | (contains("Brief line one.") and contains($n) and contains("Last line"))'
holds "create-slice: nothing in the brief was run" [ ! -e "$tmp/pwned" -a ! -e "$tmp/pwned2" ]
reset; STDIN="$tmp/slice.in" runtj create-slice PROJ-12 item; check "create-slice item" 0 "$RC"
is "create-slice item: the last stdout line is the new key" "PROJ-99" "$(tail -n 1 <<<"$OUT")"
c="$(create_req)"
no  "create-slice item: not a Sub-task" rv "$c" '.fields.issuetype | (.name == "Sub-task" or .id == "'"$ISSUE_TYPE_SUBTASK_ID"'")'
holds "create-slice item: the request refers to PROJ-12" grep -rqF PROJ-12 "$cd_"/req-*.json
reset; STDIN="$tmp/slice.in" runtj create-slice PROJ-12 bogus; check "create-slice: an unknown second argument" "$EXIT_USAGE" "$RC"; is "create-slice bogus: no curl call" 0 "$(ncalls)"
reset; STDIN=/dev/null runtj create-slice PROJ-12; check "create-slice: empty stdin" "$EXIT_USAGE" "$RC"; is "create-slice: empty stdin, no curl call" 0 "$(ncalls)"
reset; STDIN="$tmp/slice.in" runtj create-slice PROJ-404; check "create-slice: the parent does not exist" 1 "$RC"

# --- file-bug --------------------------------------------------------------------------------------------------------------------------
reset; STDIN="$tmp/slice.in" runtj file-bug Bug; check "file-bug Bug" 0 "$RC"
c="$(create_req)"
is "file-bug Bug: the last stdout line is the new key" "PROJ-99" "$(tail -n 1 <<<"$OUT")"
yes "file-bug Bug: issue type Bug" rv "$c" '.fields.issuetype | (.name == "Bug" or .id == "'"$ISSUE_TYPE_BUG_ID"'")'
no  "file-bug Bug: no Highest priority" rv "$c" '.fields.priority | (.name == "Highest" or .id == "1")'
yes "file-bug Bug: the project" rv "$c" '.fields.project | (.key == "PROJ" or .id == "'"$PROJECT_ID"'")'
yes "file-bug Bug: the summary is the first stdin line" rv "$c" '.fields.summary == "Slice: login form"'
yes "file-bug Bug: the description is verbatim" rv "$c" --arg n "$nasty" '[.fields.description | .. | strings] | join("\n") | contains($n)'
no  "file-bug Bug: no parent" rv "$c" '.fields.parent != null'
reset; STDIN="$tmp/slice.in" runtj file-bug Critical; check "file-bug Critical" 0 "$RC"
c="$(create_req)"
yes "file-bug Critical: issue type Bug" rv "$c" '.fields.issuetype | (.name == "Bug" or .id == "'"$ISSUE_TYPE_BUG_ID"'")'
yes "file-bug Critical: priority Highest" rv "$c" '.fields.priority | (.name == "Highest" or .id == "1")'
for bad in Minor Blocker Bug2 "Bug Critical" bug critical ""; do
  reset; STDIN="$tmp/slice.in" runtj file-bug "$bad"; check "file-bug '$bad'" "$EXIT_USAGE" "$RC"; is "file-bug '$bad': no curl call" 0 "$(ncalls)"
  holds "file-bug '$bad': a message" [ -n "$OUT$ERR" ]
done
reset; STDIN="$tmp/slice.in" runtj file-bug; check "file-bug without a severity" "$EXIT_USAGE" "$RC"; is "file-bug without a severity: no curl call" 0 "$(ncalls)"
reset; STDIN=/dev/null runtj file-bug Bug; check "file-bug: empty stdin" "$EXIT_USAGE" "$RC"; is "file-bug: empty stdin, no curl call" 0 "$(ncalls)"

# --- statuses --------------------------------------------------------------------------------------------------------------------------
reset; runtj statuses; check "statuses" 0 "$RC"
is "statuses: every status of the project, one per line, each once" $'Done\nIn Progress\nIn Review\nOn Hold\nTo Do\nWaiting for QA' "$(sort <<<"$OUT")"
is "statuses: nothing is posted" 0 "$(n_route 'POST *')"
reset; FAKE_CURL_STATUS="$HTTP_SERVER_ERROR" runtj statuses; check "statuses: an HTTP error" 1 "$RC"

# --- move ------------------------------------------------------------------------------------------------------------------------------
# PROJ-12 is In Progress; its transitions lead to To Do (11), In Review (21) and Done (31). On Hold and Waiting for QA are statuses of the
# project that no transition from here reaches.
reset; runtj move PROJ-12 "In Review"; check "move In Review" 0 "$RC"
t="$(trans_req)"
holds "move: the transition was posted" [ -n "$t" ]
yes "move: it is the transition whose target is In Review" rv "$t" '.transition.id | tostring == "'"$TRANSITION_IN_REVIEW"'"'
is "move: one transition" 1 "$(n_route 'POST /rest/api/3/issue/PROJ-12/transitions')"
no  "move: no edit of the issue" test "$(n_route 'PUT *')" -gt 0
reset; runtj move PROJ-12 Done --close; check "move Done --close" 0 "$RC"
yes "move Done --close: transition $TRANSITION_DONE" rv "$(trans_req)" '.transition.id | tostring == "'"$TRANSITION_DONE"'"'
reset; runtj move PROJ-12 Done; check "move Done without --close" 0 "$RC"
yes "move Done without --close: the same transition" rv "$(trans_req)" '.transition.id | tostring == "'"$TRANSITION_DONE"'"'
reset; runtj move PROJ-12 "To Do"; check "move To Do" 0 "$RC"
yes "move To Do: transition $TRANSITION_TO_DO" rv "$(trans_req)" '.transition.id | tostring == "'"$TRANSITION_TO_DO"'"'
# a known status no transition leads to: exit 1, the reachable ones listed, nothing posted
reset; runtj move PROJ-12 "On Hold"; check "move: a known status that is not reachable" 1 "$RC"
for st in "To Do" "In Review" "Done"; do contains "move On Hold: lists the reachable status $st" "$st" "$OUT$ERR"; done
lacks "move On Hold: does not list a status that is not reachable" "Waiting for QA" "$OUT$ERR"
is "move On Hold: nothing posted" 0 "$(n_route 'POST /rest/api/3/issue/*/transitions')"
# an unknown status: exit 2, every known one listed, nothing posted
reset; runtj move PROJ-12 bogus; check "move: unknown status" "$EXIT_USAGE" "$RC"
for st in "To Do" "In Progress" "In Review" "Done" "On Hold" "Waiting for QA"; do contains "move bogus: lists $st" "$st" "$OUT$ERR"; done
is "move bogus: nothing posted" 0 "$(n_route 'POST /rest/api/3/issue/*/transitions')"
reset; runtj move PROJ-12 in-progress; check "move: a status name that is not the project's own" "$EXIT_USAGE" "$RC"
is "move in-progress: nothing posted" 0 "$(n_route 'POST *')"
reset; runtj move PROJ-12; check "move: no status" "$EXIT_USAGE" "$RC"; is "move without status: no curl call" 0 "$(ncalls)"
reset; runtj move PROJ-12 Done --bogus; check "move: an unknown flag" "$EXIT_USAGE" "$RC"; is "move with an unknown flag: no curl call" 0 "$(ncalls)"
reset; runtj move PROJ-404 Done; check "move: the item does not exist" 1 "$RC"; holds "move: not found: a message" [ -n "$ERR" ]
# a refused transition: exit 1 and a message
reset; FAKE_CURL_REFUSE=1 runtj move PROJ-12 Done; check "move: a refused transition (HTTP $HTTP_BAD_REQUEST)" 1 "$RC"; holds "move: refused: a message on stderr" [ -n "$ERR" ]
holds "move: refused: the refusal was tried once" [ "$(n_route 'POST /rest/api/3/issue/PROJ-12/transitions')" = 1 ]

# --- search ----------------------------------------------------------------------------------------------------------------------------
reset; runtj search login; check "search" 0 "$RC"
is "search: the open items, one '<key> <summary>' line each" $'PROJ-12 Add login\nPROJ-13 Add logout' "$OUT"
holds "search: the text is in the JQL" grep -qF login "$cd_"/jql-*.txt
holds "search: the new endpoint /search/jql was used" [ "$(n_route '* /rest/api/3/search/jql')" -ge 1 ]
is "search: nothing is posted but the search itself" 0 "$(n_route 'POST /rest/api/3/issue*')"
reset; printf '[]' >"$cd_/issues.json"; runtj search nothing; check "search: no hit" 0 "$RC"; is "search: no hit prints nothing" "" "$OUT"
# hostile text stays inside one JQL string
reset; runtj search 'say "hi" OR project = OTHER $(touch '"$tmp"'/pwned4)'; check "search: hostile text" 0 "$RC"
holds "search: hostile text was not run" [ ! -e "$tmp/pwned4" ]
holds "search: quotes in the text are escaped in the JQL" grep -qF 'say \"hi\" OR project = OTHER' "$cd_"/jql-*.txt
no "search: no unescaped quote pair from the text" grep -qF 'say "hi"' "$cd_"/jql-*.txt
reset; runtj search; check "search: no text" "$EXIT_USAGE" "$RC"; is "search without text: no curl call" 0 "$(ncalls)"
reset; runtj search ""; check "search: empty text" "$EXIT_USAGE" "$RC"; is "search with empty text: no curl call" 0 "$(ncalls)"

# --- failures: an HTTP error and a wrong token are exit 1 with a message --------------------------------------------------------------------
for mode in status wrongtoken wrongemail; do
  for c in "show PROJ-12" "size PROJ-12" "statuses" "search login" "move PROJ-12 Done" "create-slice PROJ-12" "file-bug Bug" "new" "new S"; do
    reset
    # shellcheck disable=SC2086
    case "$mode" in
      status)     FAKE_CURL_STATUS="$HTTP_SERVER_ERROR" STDIN="$tmp/item.in" runtj $c ;;
      wrongtoken) TOKENVAL="$wrongtoken" STDIN="$tmp/item.in" runtj $c ;;
      wrongemail) EMAILVAL="other@example.com" STDIN="$tmp/item.in" runtj $c ;;
    esac
    check "$mode: $c" 1 "$RC"
    holds "$mode: $c: a message on stderr" [ -n "$ERR" ]
    holds "$mode: $c: nothing printed as a result" [ -z "$OUT" ]
  done
done
reset; FAKE_CURL_STATUS="$HTTP_RATE_LIMITED" runtj show PROJ-12; check "show: rate limited (HTTP $HTTP_RATE_LIMITED)" 1 "$RC"
reset; FAKE_CURL_STATUS="$HTTP_NOT_FOUND" runtj statuses; check "statuses: HTTP $HTTP_NOT_FOUND" 1 "$RC"
reset; SITEVAL="other.atlassian.net" runtj show PROJ-12; holds "show: a site that does not answer fails" [ "$RC" != 0 ]
holds "show: a site that does not answer: a message" [ -n "$ERR" ]

# --- ids and commands are refused before any call ---------------------------------------------------------------------------------------
injection='$(touch '"$tmp"'/pwned5)'
for cmd in show size create-slice move; do
  for bad in "${BAD_IDS[@]}" "$injection"; do
    reset; extra=(); case "$cmd" in move) extra=(Done) ;; esac
    STDIN="$tmp/slice.in" runtj "$cmd" "$bad" ${extra[@]+"${extra[@]}"}; check "$cmd '$bad'" "$EXIT_USAGE" "$RC"
    is "$cmd '$bad': no curl call" 0 "$(ncalls)"; holds "$cmd '$bad': a message" [ -n "$OUT$ERR" ]
  done
  reset; STDIN="$tmp/slice.in" runtj "$cmd"; check "$cmd without N" "$EXIT_USAGE" "$RC"; is "$cmd without N: no curl call" 0 "$(ncalls)"
done
holds "a bad N is never run" [ ! -e "$tmp/pwned5" ]
reset; runtj frobnicate PROJ-12; check "unknown command" "$EXIT_USAGE" "$RC"; is "unknown command: no curl call" 0 "$(ncalls)"
holds "unknown command: a usage message" [ -n "$OUT$ERR" ]
contains "usage names move" "move" "$OUT$ERR"; contains "usage names statuses" "statuses" "$OUT$ERR"
reset; runtj; check "no command" "$EXIT_USAGE" "$RC"; is "no command: no curl call" 0 "$(ncalls)"
reset; runtj release-items; check "release-items is an unknown command" "$EXIT_USAGE" "$RC"; is "release-items: no curl call" 0 "$(ncalls)"
reset; OMIT="JIRA_API_TOKEN" runtj frobnicate; check "unknown command without a token" "$EXIT_USAGE" "$RC"

# --- curl or jq missing: exit 2 naming the tool ------------------------------------------------------------------------------------------
nocurl="$tmp/nocurl"; nojq_bin "$nocurl"; ln -sf "$(command -v jq)" "$nocurl/jq"
nojq="$tmp/nojq"; nojq_bin "$nojq"; ln -sf "$bindir/curl" "$nojq/curl"
reset
out="$(cd "$proj" && JIRA_API_TOKEN="$token" JIRA_EMAIL="$email" JIRA_SITE=example.atlassian.net JIRA_PROJECT=PROJ PATH="$nocurl" "$(command -v bash)" "$tj" show PROJ-12 2>&1)"; rc=$?
check "curl missing" "$EXIT_USAGE" "$rc"; contains "curl missing: says curl" "curl" "$out"
out="$(cd "$proj" && JIRA_API_TOKEN="$token" JIRA_EMAIL="$email" JIRA_SITE=example.atlassian.net JIRA_PROJECT=PROJ PATH="$nojq" "$(command -v bash)" "$tj" show PROJ-12 2>&1)"; rc=$?
check "jq missing" "$EXIT_USAGE" "$rc"; contains "jq missing: says jq" "jq" "$out"

# --- the whole tool never deletes, edits a workflow or text, or creates fields -----------------------------------------------------------
reset
STDIN="$tmp/slice.in" runtj create-slice PROJ-12; STDIN="$tmp/slice.in" runtj file-bug Critical; STDIN="$tmp/item.in" runtj new M
runtj move PROJ-12 "In Review"; runtj move PROJ-12 Done --close; runtj statuses; runtj search login; runtj show PROJ-12; runtj size PROJ-12
holds "sweep: every command ran" [ "$(ncalls)" -ge "$MIN_SWEEP_CALLS" ]
holds "sweep: no DELETE, PUT or PATCH request" [ "$(n_route 'DELETE *')$(n_route 'PUT *')$(n_route 'PATCH *')" = 000 ]
holds "sweep: only issue creation and transitions are POSTed" [ "$(n_route 'POST *')" = "$(( $(n_route 'POST /rest/api/3/issue') + $(n_route 'POST /rest/api/3/issue/*/transitions') + $(n_route 'POST /rest/api/3/search/jql') ))" ]
holds "sweep: no workflow, field, status or project is created" [ "$(n_route 'POST /rest/api/3/workflow*')$(n_route 'POST /rest/api/3/field*')$(n_route 'POST /rest/api/3/status*')$(n_route 'POST /rest/api/3/project*')" = 0000 ]

# --- no token in any output, log or file ------------------------------------------------------------------------------------
holds "secrets: no call went out without credentials" [ "$(grep -cx none "$tmp/all-auth")" = 0 ]
for s in "$token" "$wrongtoken" "$b64" "$b64wrong"; do
  holds "secrets: '${s:0:$SECRET_PREFIX_LENGTH}...' was in no curl argument (the calls log)" [ "$(grep -cF -- "$s" "$tmp/all-calls")" = 0 ]
  holds "secrets: '${s:0:$SECRET_PREFIX_LENGTH}...' was in no stdout or stderr" [ "$(grep -cF -- "$s" "$tmp/captured")" = 0 ]
  holds "secrets: '${s:0:$SECRET_PREFIX_LENGTH}...' is in no file under the test folder" [ -z "$(grep -rlF -- "$s" "$tmp" 2>/dev/null)" ]
done
holds "secrets: no Authorization header and no -u on the command line" [ "$(grep -ci authorization "$tmp/all-calls")" = 0 ]
holds "secrets: the email is not passed with -u or --user" [ "$(awk -v fs="$UNIT_SEPARATOR" 'BEGIN { FS = fs } { for (i = 1; i <= NF; i++) if ($i == "-u" || $i == "--user") c++ } END { print c + 0 }' "$tmp/all-calls")" = 0 ]
for opt in -v --verbose --trace --trace-ascii --trace-time -i --include -D --dump-header; do
  holds "secrets: curl never got $opt" [ "$(awk -v o="$opt" -v fs="$UNIT_SEPARATOR" 'BEGIN { FS = fs } { for (i = 1; i <= NF; i++) if ($i == o) c++ } END { print c + 0 }' "$tmp/all-calls")" = 0 ]
done
holds "secrets: the token was never in a file under TMPDIR or in a config file during a call" [ ! -s "$tmp/all-leak" ]
holds "secrets: no temporary file is left behind in TMPDIR" [ ! -s "$tmp/left-in-tmpdir" ]

[ "$fails" -eq 0 ] || exit 1   # not `exit "$fails"`: 256 failures would wrap to a pass
exit 0
