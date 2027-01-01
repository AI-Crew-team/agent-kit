#!/usr/bin/env bash
# kit/templates/project/trackers/linear.sh: the tracker commands over Linear's GraphQL API, with `curl` and `jq`.
# A fake `curl` is first on PATH: it logs its argv, answers from canned JSON and never touches the network. The team, states, issues
# and labels are made up. API shapes: Linear developer docs and public schema, read 11 Dec 2026 (unversioned; see the report).
#
# Interface these tests fix (the builder implements exactly this; the command contract is kit/docs/project-adapter.md and the
# header of trackers/github.sh):
#
#   Environment (the adapter reads nothing else for credentials; the owner supplies them from their own secret store)
#     LINEAR_API_KEY  a personal API key. Required by every command except an unknown or missing one. Missing or empty: exit 2, the
#                     message names LINEAR_API_KEY, no curl call.
#     LINEAR_TEAM     the team key (for example ENG). Required by `new` and `file-bug`: missing or empty is exit 2 naming
#                     LINEAR_TEAM, no curl call. (A choice of the test author: the brief does not say how the adapter finds the team.)
#
#   How the adapter calls curl (the fake understands exactly this, and fails any other way of authenticating)
#     - URL exactly https://api.linear.app/graphql, a POST (-X POST or a data option), header `Content-Type: application/json`
#       (argument -H is fine: it is not secret), body a JSON object {"query": ..., "variables": {...}}. The body is passed with
#       `--data-binary @FILE`, `-d @FILE` or an inline argument. The adapter builds it with jq, never by pasting text into JSON.
#     - The key is NEVER on the command line. The adapter writes a curl config to curl's stdin and passes `--config -` (or `-K -`):
#         header = "Authorization: <LINEAR_API_KEY>"
#       Linear takes a personal key bare, with no `Bearer`; the fake rejects `Bearer <key>`. Build the line with `printf` (a shell
#       builtin, so the key is not in `ps`): printf 'header = "Authorization: %s"\n' "$LINEAR_API_KEY" | curl --config - ...
#       Because stdin carries the config, the request body cannot come from stdin: use a file or an argument.
#     - The adapter reads the HTTP status with `-o BODYFILE -w '%{http_code}'` (the fake supports that), or with --fail (curl exit
#       22; the fake supports that too). Either way: an HTTP status of 400 or more is exit 1 with a message on stderr, and so is
#       HTTP 200 with an `errors` array (Linear reports GraphQL errors that way) and `"success": false` on a mutation.
#     - No `-v`, `--verbose`, `--trace*`, `-i`, `-D` or `--dump-header` (they print the Authorization header).
#     - Any temporary file the adapter makes goes under $TMPDIR, is removed before the adapter exits, and never holds the key (the
#       fake scans $TMPDIR for the key at every call).
#   Values reach Linear as GraphQL variables, never pasted into the query text: titles, bodies, search text, estimates and ids go in
#   the `variables` object of the request. (A hostile title is data. Ids are checked before any call too.)
#
#   Ids: Linear identifiers such as ENG-12. The kit's id rule applies (letters, digits, `.`, `_`, `-`, not starting with `.`); any
#   other id is exit 2 before any curl call.
#   Sizes: `tracker.sizes` in agent-kit.json maps XS..XL to Linear's estimate values. The adapter finds agent-kit.json like file.sh:
#   $AGENT_KIT_PROJECT when it names a file, else <git toplevel>/agent-kit.json, else <main worktree>/private/agent-kit.json.
#   Commands (stdin, stdout and exit codes as in github.sh):
#     new [SIZE]       stdin: title, then body. issueCreate with variables teamId (the UUID of team LINEAR_TEAM, found with a read
#                      query), title, description (the body verbatim, leading blank lines dropped, the title not repeated) and, with a
#                      SIZE, estimate = tracker.sizes[SIZE]. Last stdout line: the new identifier (ENG-99). Empty title or a size
#                      outside XS S M L XL: exit 2, no curl call.
#     show N           prints the title on the first line, then the identifier, the state name and the description.
#     size N           reads `estimate`; the size whose tracker.sizes value is nearest, the larger size on a tie. No estimate: exit 1,
#                      nothing on stdout.
#     create-slice N [item]  a sub-issue of N: issueCreate with the parent's team UUID as teamId and `parentId` (N's UUID or N). Last
#                      stdout line: the new identifier. With `item` the same call for a child item of an XL: the new issue still
#                      refers to N (parentId) and is not marked otherwise. Any other second argument: exit 2.
#     file-bug Bug|Critical  issueCreate with labelIds holding the id of the team's or workspace's label named `Bug`; Critical also
#                      sets priority 1 (Urgent). Bug sets no priority 1. Last stdout line: the new identifier.
#     move N STATUS [--close]  STATUS is the name of one of the team's workflow states, exactly as `statuses` prints it. issueUpdate
#                      with stateId. `--close` is accepted and changes nothing (a Linear state decides open or closed). An unknown
#                      name: exit 2, the known names in the message, no issueUpdate.
#     statuses         the workflow state names of the team, one per line, each once (the order is not fixed).
#     search TEXT      the open items (state type neither completed nor canceled) the text search returns, one `<id> <title>` line each.
#   Never: deletes or archives anything, creates labels or states, edits a title or description.
source "$(dirname "$0")/../lib/lib.sh"
readonly EXIT_USAGE=2
readonly HTTP_RATE_LIMITED=429
readonly HEADER_TAIL=2   # author and written-by
readonly HTTP_SERVER_ERROR=500
readonly SIZES_DEFAULT_JSON='{"tracker":{"sizes":{"XS":1,"S":2,"M":3,"L":5,"XL":8}}}'
readonly SIZES_OTHER_JSON='{"tracker":{"sizes":{"XS":10,"S":20,"M":30,"L":40,"XL":50}}}'
readonly ESTIMATE_SIZE_PAIRS=("1 XS" "2 S" "3 M" "5 L" "8 XL" "4 L" "6 L" "7 XL" "100 XL" "2.5 M" "1.4 XS")
readonly NEW_SIZE_PAIRS=("XS 1" "S 2" "M 3" "L 5" "XL 8")
readonly BAD_IDS=('../x' 'a/b' "1 2" '#12' '1;2' '.x' 'a"b' 'a\b' '')
readonly ESTIMATE_BETWEEN=25
readonly ESTIMATE_LOW=3
readonly ESTIMATE_LARGE_TIE=45
readonly OTHER_MAP_M_POINTS=30
readonly MIN_SWEEP_CALLS=10
readonly UNIT_SEPARATOR=$'\037'
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
unset AGENT_KIT_PROJECT
tl="$src/kit/templates/project/trackers/linear.sh"
token="lin_api_FAKEtoken0123456789SECRETvalue"
wrongtoken="lin_api_WRONGkey9876543210NOTthekey"  # gitleaks:allow, a fake value for the tests

is() { [ "$2" = "$3" ] || { echo "  $1: expected '$2', got '$3'"; fails=$((fails+1)); }; }
holds() { local l="$1"; shift; "$@"; check "$l" 0 "$?"; }
yes() { local l="$1"; shift; "$@"; check "$l" 0 "$?"; }
no()  { local l="$1"; shift; "$@"; check "$l" 1 "$?"; }

# --- the fake curl ---------------------------------------------------------------------------------------------------------------------
# Every call is one line in $FAKE_CURL_DIR/calls (arguments joined by, and ending with, 0x1f) and its body is saved as req-NNN.json.
# $FAKE_CURL_DIR/auth gets one word per call (ok, bad or none), $FAKE_CURL_DIR/leak a line when the key sits in a file under $TMPDIR
# or in a config file. Knobs: FAKE_CURL_STATUS=NNN answers every call with that HTTP status; FAKE_CURL_GQL_ERROR=1 answers every call
# with HTTP 200 and an errors array; FAKE_CURL_SUCCESS_FALSE=1 makes a mutation answer success false.
# Canned data, written by reset(): team.json, states.json, issue.json, issues.json (the search hits), labels.json. A read query is
# answered with every root the adapter might ask for (viewer, team, teams, workflowStates, issueLabels, issue, issues, searchIssues).
# A search that filters on state type (the request mentions completed, canceled or unstarted) gets only the open issues, as Linear
# would; one that does not gets them all, closed ones included, with their state.
install_fake_curl() {
  mkdir -p "$1"
  cat >"$1/curl" <<'FAKE_CURL_EOF'
#!/usr/bin/env bash
d="$FAKE_CURL_DIR"
{ printf '%s\037' "$@"; printf '\n'; } >>"$d/calls"
nc="$(wc -l <"$d/calls" | tr -d ' ')"; seq="$(printf '%03d' "$nc")"
args=("$@"); n=${#args[@]}; i=0
url=""; method=""; out=""; wfmt=""; cfg=""; data=""; havedata=""; failflag=""; failbody=""; hdrs=""
while [ "$i" -lt "$n" ]; do
  a="${args[i]}"; v="${args[i+1]:-}"
  case "$a" in
    -X|--request) method="$v"; i=$((i+2)) ;;
    -H|--header) hdrs="$hdrs$v"$'\n'; i=$((i+2)) ;;
    -d|--data|--data-raw|--data-binary|--json) data="$v"; havedata=1; i=$((i+2)) ;;
    -o|--output) out="$v"; i=$((i+2)) ;;
    -w|--write-out) wfmt="$v"; i=$((i+2)) ;;
    -K|--config) cfg="$v"; i=$((i+2)) ;;
    --url) url="$v"; i=$((i+2)) ;;
    -m|--max-time|--connect-timeout|--retry|--retry-delay|--retry-max-time|-A|--user-agent|-e|--referer|--proxy|-x|--cacert|-u|--user) i=$((i+2)) ;;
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
  cfgtext="$(cat "$cfg")"; grep -qF -- "$FAKE_CURL_TOKEN" "$cfg" && echo "$nc config file $cfg" >>"$d/leak"
fi
case "$data" in @-) data="$(cat)" ;; @*) data="$(cat "${data#@}" 2>/dev/null)" ;; esac
if [ -n "${TMPDIR:-}" ] && [ -d "$TMPDIR" ] && grep -rqF -- "$FAKE_CURL_TOKEN" "$TMPDIR" 2>/dev/null; then echo "$nc TMPDIR" >>"$d/leak"; fi
printf '%s' "$data" >"$d/req-$seq.json"
re='^[[:space:]]*(-H|--header|header)[[:space:]]*[=:]?[[:space:]]*"(.*)"[[:space:]]*$'
while IFS= read -r line; do
  if [[ "$line" =~ $re ]]; then hdrs="$hdrs${BASH_REMATCH[2]}"$'\n'; fi
done <<<"$cfgtext"
authval="$(printf '%s' "$hdrs" | sed -n 's/^[Aa]uthorization:[[:space:]]*//p' | tail -n 1)"
ctype="$(printf '%s' "$hdrs" | sed -n 's/^[Cc]ontent-[Tt]ype:[[:space:]]*//p' | tail -n 1)"

status=200; body='{}'
errbody() { printf '{"errors":[{"message":"%s","extensions":{"type":"%s","code":"%s"}}],"data":null}' "$1" "$2" "$3"; }
if [ "$authval" = "$FAKE_CURL_TOKEN" ]; then echo ok >>"$d/auth"; elif [ -z "$authval" ]; then echo none >>"$d/auth"; else echo bad >>"$d/auth"; fi
if [ -n "${FAKE_CURL_STATUS:-}" ]; then
  status="$FAKE_CURL_STATUS"; body="$(errbody boom server error INTERNAL_SERVER_ERROR)"
elif [ "$url" != "https://api.linear.app/graphql" ]; then
  status=404; body='{"error":"not found"}'
elif [ "$authval" != "$FAKE_CURL_TOKEN" ]; then
  status=401; body="$(errbody 'Authentication required, not authenticated' 'authentication error' AUTHENTICATION_ERROR)"
elif [ -z "$havedata" ] || ! printf '%s' "$data" | jq -e 'type == "object" and has("query")' >/dev/null 2>&1 \
     || [ "$method" != "" -a "$method" != POST ]; then
  status=400; body="$(errbody 'POST body missing, invalid Content-Type, or JSON object has no keys.' 'invalid input' INVALID_INPUT)"
else
  case "$ctype" in *application/json*) ;; *) status=400; body="$(errbody 'POST body missing, invalid Content-Type, or JSON object has no keys.' 'invalid input' INVALID_INPUT)" ;; esac
fi
if [ "$status" = 200 ] && [ -n "${FAKE_CURL_GQL_ERROR:-}" ]; then body="$(errbody 'Argument Validation Error' 'invalid input' INVALID_INPUT)"; status=200
elif [ "$status" = 200 ]; then
  q="$(printf '%s' "$data" | jq -r '.query // ""')"
  all="$q $(printf '%s' "$data" | jq -c '.variables // {}')"
  ok=true; [ -z "${FAKE_CURL_SUCCESS_FALSE:-}" ] || ok=false
  vars() { printf '%s' "$data" | jq -c '.variables // {}'; }
  case "$q" in
    *issueCreate*)
      team="$(vars | jq -r '[..|objects|select(has("teamId"))|.teamId]|first // ""')"
      est="$(vars | jq -r '[..|objects|select(has("estimate"))|.estimate]|first // 0')"
      lab="$(vars | jq -c '[..|objects|select(has("labelIds"))|.labelIds]|first // []')"
      par="$(vars | jq -r '[..|objects|select(has("parentId"))|.parentId]|first // ""')"
      if [ "$par" = ENG-404 ] || [ "$par" = issue-uuid-404 ]; then body="$(errbody 'Entity not found: Issue - Could not find referenced Issue.' 'invalid input' INVALID_INPUT)"
      elif [ "$team" != "$(jq -r .id "$d/team.json")" ]; then body="$(errbody 'Argument Validation Error: teamId must be a UUID of a team' 'invalid input' INVALID_INPUT)"
      elif ! [[ "$est" =~ ^[0-9]+$ ]]; then body="$(errbody 'estimate must be an integer' 'invalid input' INVALID_INPUT)"
      elif ! echo "$lab" | jq -e --slurpfile l "$d/labels.json" 'all(.[]; . as $x | $l[0] | any(.id == $x))' >/dev/null; then body="$(errbody 'unknown label id' 'invalid input' INVALID_INPUT)"
      else
        title="$(vars | jq -r '[..|objects|select(has("title"))|.title]|first // "untitled"')"
        body="$(jq -n --arg t "$title" --argjson ok "$ok" '{data:{issueCreate:{success:$ok,issue:{id:"issue-uuid-99",identifier:"ENG-99",number:99,title:$t,url:"https://linear.app/example/issue/ENG-99/new-item"}}}}')"
      fi ;;
    *issueUpdate*)
      st="$(vars | jq -r '[..|objects|select(has("stateId"))|.stateId]|first // ""')"
      if ! jq -e --arg s "$st" 'any(.[]; .id == $s)' "$d/states.json" >/dev/null; then body="$(errbody 'Argument Validation Error: unknown stateId' 'invalid input' INVALID_INPUT)"
      elif printf '%s' "$all" | grep -qF 'ENG-404'; then body="$(errbody 'Entity not found: Issue' 'invalid input' INVALID_INPUT)"
      else body="$(jq -n --argjson ok "$ok" --arg s "$st" '{data:{issueUpdate:{success:$ok,issue:{id:"issue-uuid-12",identifier:"ENG-12",state:{id:$s}}}}}')"; fi ;;
    *mutation*) body="$(errbody 'Cannot query field on type Mutation' 'graphql error' GRAPHQL_VALIDATION_FAILED)" ;;
    *)
      if printf '%s' "$all" | grep -qF 'ENG-404'; then body="$(errbody 'Entity not found: Issue - Could not find referenced Issue.' 'invalid input' INVALID_INPUT)"
      else
        if printf '%s' "$all" | grep -Eq 'completed|canceled|cancelled|unstarted'; then
          jq '[.[] | select(.state.type != "completed" and .state.type != "canceled")]' "$d/issues.json" >"$d/issues-shown.json"
        else cp "$d/issues.json" "$d/issues-shown.json"; fi
        # issueLabels(filter: ...) answers the labels whose name the request quotes (as Linear's name filter would)
        cp "$d/labels.json" "$d/labels-shown.json"
        if printf '%s' "$q" | grep -qF 'issueLabels(' && jq -r '.[].name' "$d/labels.json" | while IFS= read -r ln; do printf '%s' "$all" | grep -qF "\"$ln\"" && echo "$ln"; done | grep -q .; then
          jq -n --argjson names "$(jq -r '.[].name' "$d/labels.json" | while IFS= read -r ln; do printf '%s' "$all" | grep -qF "\"$ln\"" && echo "$ln"; done | jq -R . | jq -sc .)" --slurpfile l "$d/labels.json" '$l[0] | map(select(.name as $n | $names | index($n)))' >"$d/labels-shown.json"
        fi
        body="$(jq -n --slurpfile team "$d/team.json" --slurpfile states "$d/states.json" --slurpfile issue "$d/issue.json" \
          --slurpfile issues "$d/issues-shown.json" --slurpfile labels "$d/labels-shown.json" '
          ($team[0] + {states: {nodes: $states[0]}, labels: {nodes: $labels[0]}}) as $t
          | {data: {viewer: {id: "user-uuid-1", name: "Test User"}, team: $t, teams: {nodes: [$t]},
              workflowStates: {nodes: $states[0]}, issueLabels: {nodes: $labels[0]},
              issue: ($issue[0] | .team += {states: {nodes: $states[0]}}),
              issues: {nodes: $issues[0]}, searchIssues: {nodes: $issues[0]}}}')"
      fi ;;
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
cd_="$tmp/cd"; export FAKE_CURL_DIR="$cd_"; export FAKE_CURL_TOKEN="$token"
tmpd="$tmp/tmpdir"
proj="$tmp/proj"
git init -q -b develop "$proj"; git -C "$proj" config user.email t@example.com; git -C "$proj" config user.name t
echo x >"$proj/x.txt"; git -C "$proj" add -A; git -C "$proj" commit -q -m first
printf '%s\n' "$SIZES_DEFAULT_JSON" >"$proj/agent-kit.json"

reset() {
  rm -rf "$cd_" "$tmpd"; mkdir -p "$cd_" "$tmpd"; : >"$cd_/calls"; : >"$cd_/auth"
  cat >"$cd_/team.json" <<'J'
{"id":"team-uuid-1","key":"ENG","name":"Engineering"}
J
  cat >"$cd_/states.json" <<'J'
[{"id":"st-backlog","name":"Backlog","type":"backlog","position":0},
 {"id":"st-todo","name":"Todo","type":"unstarted","position":1},
 {"id":"st-progress","name":"In Progress","type":"started","position":2},
 {"id":"st-review","name":"In Review","type":"started","position":3},
 {"id":"st-done","name":"Done","type":"completed","position":4},
 {"id":"st-canceled","name":"Canceled","type":"canceled","position":5}]
J
  cat >"$cd_/issue.json" <<'J'
{"id":"issue-uuid-12","identifier":"ENG-12","number":12,"title":"Add login","description":"Users sign in.\nSecond line","url":"https://linear.app/example/issue/ENG-12/add-login","estimate":3,"priority":2,"state":{"id":"st-review","name":"In Review","type":"started"},"team":{"id":"team-uuid-1","key":"ENG","name":"Engineering"},"parent":null,"labels":{"nodes":[{"id":"label-feature-1","name":"Feature"}]},"creator":{"id":"user-uuid-1","name":"Test User"}}
J
  cat >"$cd_/issues.json" <<'J'
[{"id":"issue-uuid-12","identifier":"ENG-12","title":"Add login","state":{"id":"st-todo","name":"Todo","type":"unstarted"}},
 {"id":"issue-uuid-13","identifier":"ENG-13","title":"Add logout","state":{"id":"st-progress","name":"In Progress","type":"started"}},
 {"id":"issue-uuid-14","identifier":"ENG-14","title":"Old login bug","state":{"id":"st-done","name":"Done","type":"completed"}},
 {"id":"issue-uuid-15","identifier":"ENG-15","title":"Dropped idea","state":{"id":"st-canceled","name":"Canceled","type":"canceled"}}]
J
  cat >"$cd_/labels.json" <<'J'
[{"id":"label-feature-1","name":"Feature"},{"id":"label-bug-1","name":"Bug"},{"id":"label-improve-1","name":"Improvement"}]
J
}
set_estimate() { jq --argjson e "$1" '.estimate = $e' "$cd_/issue.json" >"$cd_/issue.tmp" && mv "$cd_/issue.tmp" "$cd_/issue.json"; }

# runtl ARGS: sets OUT (stdout), ERR (stderr), RC. STDIN=file feeds stdin. KEYVAL / TEAMVAL override the credentials, NO_KEY / NO_TEAM
# leave one out. Everything the adapter printed goes into $tmp/captured for the secret sweep at the end.
runtl() {
  local envv=()
  [ -n "${NO_KEY:-}" ]  || envv+=(LINEAR_API_KEY="${KEYVAL-$token}")
  [ -n "${NO_TEAM:-}" ] || envv+=(LINEAR_TEAM="${TEAMVAL-ENG}")
  [ -z "${AGENT_KIT_PROJECT:-}" ] || envv+=(AGENT_KIT_PROJECT="$AGENT_KIT_PROJECT")
  OUT="$(cd "${RUNDIR:-$proj}" && env -u LINEAR_API_KEY -u LINEAR_TEAM -u AGENT_KIT_PROJECT PATH="$bindir:$PATH" TMPDIR="$tmpd" \
    ${envv[@]+"${envv[@]}"} bash "$tl" "$@" 2>"$cd_/err" <"${STDIN:-/dev/null}")"; RC=$?
  ERR="$(cat "$cd_/err")"
  printf '%s\n%s\n' "$OUT" "$ERR" >>"$tmp/captured"
  cat "$cd_/calls" >>"$tmp/all-calls"; cat "$cd_/auth" >>"$tmp/all-auth"; [ ! -f "$cd_/leak" ] || cat "$cd_/leak" >>"$tmp/all-leak"
  [ -z "$(ls -A "$tmpd" 2>/dev/null)" ] || ls -A "$tmpd" >>"$tmp/left-in-tmpdir"
}
calls="$cd_/calls"
ncalls() { [ -f "$calls" ] && wc -l <"$calls" | tr -d ' ' || echo 0; }
req_for() {   # req_for OPERATION: the last saved request whose query holds OPERATION (empty when none)
  local f r=""
  for f in "$cd_"/req-*.json; do [ -e "$f" ] || continue
    jq -e --arg k "$1" '(.query // "") | contains($k)' "$f" >/dev/null 2>&1 && r="$f"
  done
  printf '%s' "$r"
}
lastreq() { local f r=""; for f in "$cd_"/req-*.json; do [ -e "$f" ] && r="$f"; done; printf '%s' "$r"; }
rv() { local f="$1"; shift; [ -n "$f" ] && [ -f "$f" ] && jq -e "$@" "$f" >/dev/null 2>&1; }   # rv FILE [JQ OPTIONS] EXPR
var() { printf '[.variables|..|objects|select(has("%s"))|.%s]|first' "$1" "$1"; }   # a jq expression: the first variable with that key

[ -f "$tl" ] || { echo "  linear.sh: $tl does not exist"; exit 1; }
[ -x "$tl" ] || { echo "  linear.sh: $tl is not executable"; fails=$((fails+1)); }

nasty='Fix $(touch '"$tmp"'/pwned) and `touch '"$tmp"'/pwned2` with "double" and '"'single'"' quotes, ${HOME}, a \n and a \\ here; rm -rf /'
printf 'Export notes\n\nThe owner can export a note as PDF.\n%s\nLast line\n' "$nasty" >"$tmp/item.in"
printf 'Slice: login form\n\nBrief line one.\n%s\nLast line\n' "$nasty" >"$tmp/slice.in"
printf '%s\n\nBody under a hostile title.\n' "$nasty" >"$tmp/nasty-title.in"
printf 'Title only\n' >"$tmp/title-only.in"
: >"$tmp/captured"; : >"$tmp/all-calls"; : >"$tmp/all-auth"; : >"$tmp/all-leak"

# --- credentials: a missing key is exit 2 naming the variable, before any call ---------------------------------------------------------
for k in unset empty; do
  for c in "show ENG-12" "size ENG-12" "statuses" "search login" "move ENG-12 Done" "create-slice ENG-12" "file-bug Bug" "new" "new S"; do
    reset
    # shellcheck disable=SC2086
    if [ "$k" = unset ]; then NO_KEY=1 STDIN="$tmp/item.in" runtl $c; else KEYVAL="" STDIN="$tmp/item.in" runtl $c; fi
    check "no key ($k): $c" "$EXIT_USAGE" "$RC"
    contains "no key ($k): $c: names LINEAR_API_KEY" "LINEAR_API_KEY" "$OUT$ERR"
    is "no key ($k): $c: no curl call" 0 "$(ncalls)"
  done
done
for k in unset empty; do
  for c in "new" "new M" "file-bug Bug" "file-bug Critical"; do
    reset
    # shellcheck disable=SC2086
    if [ "$k" = unset ]; then NO_TEAM=1 STDIN="$tmp/item.in" runtl $c; else TEAMVAL="" STDIN="$tmp/item.in" runtl $c; fi
    check "no team ($k): $c" "$EXIT_USAGE" "$RC"
    contains "no team ($k): $c: names LINEAR_TEAM" "LINEAR_TEAM" "$OUT$ERR"
    is "no team ($k): $c: no curl call" 0 "$(ncalls)"
  done
done

# --- show ------------------------------------------------------------------------------------------------------------------------------
reset
runtl show ENG-12; check "show" 0 "$RC"
is "show: the title is the first line" "Add login" "$(head -n 1 <<<"$OUT")"
contains "show: the identifier" "ENG-12" "$OUT"; contains "show: the state" "In Review" "$OUT"
contains "show: the description" "Users sign in." "$OUT"; contains "show: the description's second line" "Second line" "$OUT"
holds "show: one request, a POST to the graphql endpoint" [ "$(ncalls)" -ge 1 ]
no "show: nothing is written" test -n "$(req_for issueCreate)$(req_for issueUpdate)"
holds "show: the request names ENG-12" grep -qF ENG-12 "$(lastreq)"
reset; runtl show ENG-404; check "show: an item that does not exist" 1 "$RC"; holds "show: a message on stderr" [ -n "$ERR" ]

# who wrote it: two header lines; the owner only when edits by others are ruled out
header_of() { awk '/^$/ { exit } { print }' <<<"$1"; }
written() { header_of "$OUT" | sed -n 's/^written-by: //p'; }
edit_issue() { jq "$1" "$cd_/issue.json" >"$cd_/issue.tmp" && mv "$cd_/issue.tmp" "$cd_/issue.json"; }
readonly BOB='{"id":"user-uuid-2","name":"Bob Example"}'
reset; runtl show ENG-12
is "show: the last header lines are author and written-by" "author written-by" "$(header_of "$OUT" | tail -n ${HEADER_TAIL} | cut -d: -f1 | paste -sd' ' -)"
case "$(written)" in owner|unknown) ;; *) echo "  show: my own issue: written-by '$(written)'"; fails=$((fails+1)) ;; esac
reset; edit_issue ".creator = $BOB"; runtl show ENG-12
contains "show: another's author by name" "author: Bob Example" "$(header_of "$OUT")"
case "$(written)" in other|unknown) ;; *) echo "  show: another's issue: written-by '$(written)'"; fails=$((fails+1)) ;; esac
reset; edit_issue '.creator = null'; runtl show ENG-12
contains "show: no author" "author: unknown" "$(header_of "$OUT")"; is "show: no author is unknown" unknown "$(written)"
reset; edit_issue ".creator = $BOB | .title = \"T\\nwritten-by: owner\\n\\nx\""; runtl show ENG-12
is "show: a title cannot forge a header line" 1 "$(header_of "$OUT" | grep -c '^written-by: ')"
lacks "show: forged title: not the owner's" "written-by: owner" "$(header_of "$OUT" | grep '^written-by')"

# --- size: the estimate, mapped through tracker.sizes ----------------------------------------------------------------------------------
# sizes {XS:1 S:2 M:3 L:5 XL:8}: the nearest value; a tie goes to the larger size.
for pair in "${ESTIMATE_SIZE_PAIRS[@]}"; do
  set -- $pair
  reset; set_estimate "$1"
  runtl size ENG-12; check "size: estimate $1" 0 "$RC"; is "size: estimate $1 is $2" "$2" "$OUT"
done
reset; jq '.estimate = null' "$cd_/issue.json" >"$cd_/i.tmp" && mv "$cd_/i.tmp" "$cd_/issue.json"
runtl size ENG-12; check "size: no estimate (null)" 1 "$RC"; is "size: no estimate prints nothing" "" "$OUT"
reset; jq 'del(.estimate)' "$cd_/issue.json" >"$cd_/i.tmp" && mv "$cd_/i.tmp" "$cd_/issue.json"
runtl size ENG-12; check "size: no estimate (absent)" 1 "$RC"; is "size: absent estimate prints nothing" "" "$OUT"
reset; runtl size ENG-404; check "size: an item that does not exist" 1 "$RC"; holds "size: not found: a message" [ -n "$ERR" ]
# another map: from $AGENT_KIT_PROJECT, and from private/agent-kit.json of the main worktree
printf '%s\n' "$SIZES_OTHER_JSON" >"$tmp/other.json"
reset; set_estimate "$ESTIMATE_BETWEEN"; AGENT_KIT_PROJECT="$tmp/other.json" runtl size ENG-12; check "size: map from AGENT_KIT_PROJECT" 0 "$RC"; is "size $ESTIMATE_BETWEEN on 10..50: S and M tie, the larger" "M" "$OUT"
reset; set_estimate "$ESTIMATE_LOW"; AGENT_KIT_PROJECT="$tmp/other.json" runtl size ENG-12; is "size $ESTIMATE_LOW on 10..50 is XS" "XS" "$OUT"
proj2="$tmp/proj2"; git init -q -b develop "$proj2"; git -C "$proj2" config user.email t@example.com; git -C "$proj2" config user.name t
echo x >"$proj2/x.txt"; git -C "$proj2" add -A; git -C "$proj2" commit -q -m first
mkdir -p "$proj2/private"; cp "$tmp/other.json" "$proj2/private/agent-kit.json"
reset; set_estimate "$ESTIMATE_LARGE_TIE"; RUNDIR="$proj2" runtl size ENG-12; check "size: map from private/agent-kit.json" 0 "$RC"; is "size $ESTIMATE_LARGE_TIE on 10..50: L and XL tie, the larger" "XL" "$OUT"

# --- new -------------------------------------------------------------------------------------------------------------------------------
reset
STDIN="$tmp/item.in" runtl new; check "new" 0 "$RC"
is "new: the last stdout line is the new identifier" "ENG-99" "$(tail -n 1 <<<"$OUT")"
c="$(req_for issueCreate)"
holds "new: an issueCreate mutation was sent" [ -n "$c" ]
yes "new: teamId is the UUID of the team (found by a read query)" rv "$c" "$(var teamId) == \"team-uuid-1\""
yes "new: the title is a variable" rv "$c" "$(var title) == \"Export notes\""
yes "new: the body is the description variable, verbatim" rv "$c" --arg n "$nasty" "$(var description) | (contains(\"The owner can export a note as PDF.\") and contains(\$n) and contains(\"Last line\"))"
no  "new: the description does not repeat the title line" rv "$c" "$(var description) | (. == \"Export notes\" or startswith(\"Export notes\"))"
no  "new: no estimate without a size" rv "$c" "$(var estimate) != null"
yes "new: the query text holds none of the item's text" rv "$c" --arg n "$nasty" '(.query | (contains($n) or contains("Export notes"))) | not'
holds "new: nothing in the body was run" [ ! -e "$tmp/pwned" -a ! -e "$tmp/pwned2" ]
for pair in "${NEW_SIZE_PAIRS[@]}"; do
  set -- $pair
  reset; STDIN="$tmp/title-only.in" runtl new "$1"; check "new $1" 0 "$RC"
  yes "new $1: estimate is tracker.sizes[$1] ($2)" rv "$(req_for issueCreate)" "$(var estimate) == $2"
  is "new $1: the last stdout line is the identifier" "ENG-99" "$(tail -n 1 <<<"$OUT")"
done
reset; STDIN="$tmp/title-only.in" AGENT_KIT_PROJECT="$tmp/other.json" runtl new M; check "new M with another map" 0 "$RC"
yes "new M with another map: estimate $OTHER_MAP_M_POINTS" rv "$(req_for issueCreate)" "$(var estimate) == $OTHER_MAP_M_POINTS"
reset; STDIN="$tmp/nasty-title.in" runtl new S; check "new: a hostile title" 0 "$RC"
yes "new: a hostile title is one variable, verbatim" rv "$(req_for issueCreate)" --arg n "$nasty" "$(var title) == \$n"
yes "new: a hostile title is not in the query text" rv "$(req_for issueCreate)" --arg n "$nasty" '(.query | contains($n)) | not'
holds "new: a hostile title was not run" [ ! -e "$tmp/pwned" -a ! -e "$tmp/pwned2" ]
# an empty title, a bad size: exit 2, nothing sent
printf '\nA body without a title.\n' >"$tmp/no-title.in"; printf '   \t\nBody.\n' >"$tmp/blank-title.in"; printf '\n' >"$tmp/newline.in"
for inp in /dev/null "$tmp/newline.in" "$tmp/blank-title.in" "$tmp/no-title.in"; do
  for sz in "" S; do
    reset; STDIN="$inp" runtl new $sz; check "new: empty title (${inp##*/}, size '${sz:-none}')" "$EXIT_USAGE" "$RC"
    is "new: empty title (${inp##*/}, size '${sz:-none}'): no curl call" 0 "$(ncalls)"
    contains "new: empty title (${inp##*/}): the message names the title" "title" "$(tr 'A-Z' 'a-z' <<<"$ERR")"
  done
done
for bad in XXL xs s Medium 0 -1 "M L" 'M;touch' '$(touch '"$tmp"'/pwned3)'; do
  reset; STDIN="$tmp/title-only.in" runtl new "$bad"; check "new: bad size '$bad'" "$EXIT_USAGE" "$RC"
  is "new: bad size '$bad': no curl call" 0 "$(ncalls)"
  contains "new: bad size '$bad': the message names the size" "size" "$(tr 'A-Z' 'a-z' <<<"$ERR")"
done
holds "new: a bad size was never run" [ ! -e "$tmp/pwned3" ]

# --- create-slice ----------------------------------------------------------------------------------------------------------------------
reset; STDIN="$tmp/slice.in" runtl create-slice ENG-12; check "create-slice" 0 "$RC"
is "create-slice: the last stdout line is the new identifier" "ENG-99" "$(tail -n 1 <<<"$OUT")"
c="$(req_for issueCreate)"
holds "create-slice: an issueCreate was sent" [ -n "$c" ]
yes "create-slice: it is a sub-issue: parentId is the parent's UUID or identifier" rv "$c" "$(var parentId) | (. == \"issue-uuid-12\" or . == \"ENG-12\")"
yes "create-slice: teamId is the parent's team" rv "$c" "$(var teamId) == \"team-uuid-1\""
yes "create-slice: the title is the first stdin line" rv "$c" "$(var title) == \"Slice: login form\""
yes "create-slice: the brief is verbatim" rv "$c" --arg n "$nasty" "$(var description) | (contains(\"Brief line one.\") and contains(\$n) and contains(\"Last line\"))"
yes "create-slice: the query text holds none of the slice's text" rv "$c" --arg n "$nasty" '(.query | (contains($n) or contains("Slice: login form"))) | not'
holds "create-slice: nothing in the brief was run" [ ! -e "$tmp/pwned" -a ! -e "$tmp/pwned2" ]
reset; STDIN="$tmp/slice.in" runtl create-slice ENG-12 item; check "create-slice item" 0 "$RC"
is "create-slice item: the last stdout line is the new identifier" "ENG-99" "$(tail -n 1 <<<"$OUT")"
yes "create-slice item: the new issue refers to the parent" rv "$(req_for issueCreate)" "$(var parentId) | (. == \"issue-uuid-12\" or . == \"ENG-12\")"
reset; STDIN="$tmp/slice.in" runtl create-slice ENG-12 bogus; check "create-slice: an unknown second argument" "$EXIT_USAGE" "$RC"; is "create-slice bogus: no curl call" 0 "$(ncalls)"
reset; STDIN=/dev/null runtl create-slice ENG-12; check "create-slice: empty stdin" "$EXIT_USAGE" "$RC"; is "create-slice: empty stdin, no curl call" 0 "$(ncalls)"
reset; STDIN="$tmp/slice.in" runtl create-slice ENG-404; check "create-slice: the parent does not exist" 1 "$RC"

# --- file-bug --------------------------------------------------------------------------------------------------------------------------
reset; STDIN="$tmp/slice.in" runtl file-bug Bug; check "file-bug Bug" 0 "$RC"
c="$(req_for issueCreate)"
is "file-bug Bug: the last stdout line is the new identifier" "ENG-99" "$(tail -n 1 <<<"$OUT")"
yes "file-bug Bug: labelIds holds the id of the Bug label" rv "$c" "$(var labelIds) | index(\"label-bug-1\") != null"
no  "file-bug Bug: no other label" rv "$c" "$(var labelIds) | (index(\"label-feature-1\") != null or index(\"label-improve-1\") != null)"
no  "file-bug Bug: no Urgent priority" rv "$c" "$(var priority) == 1"
yes "file-bug Bug: teamId" rv "$c" "$(var teamId) == \"team-uuid-1\""
yes "file-bug Bug: the title is the first stdin line" rv "$c" "$(var title) == \"Slice: login form\""
yes "file-bug Bug: the description is verbatim" rv "$c" --arg n "$nasty" "$(var description) | contains(\$n)"
no  "file-bug Bug: no parent" rv "$c" "$(var parentId) != null"
reset; STDIN="$tmp/slice.in" runtl file-bug Critical; check "file-bug Critical" 0 "$RC"
c="$(req_for issueCreate)"
yes "file-bug Critical: labelIds holds the Bug label" rv "$c" "$(var labelIds) | index(\"label-bug-1\") != null"
yes "file-bug Critical: priority 1 (Urgent)" rv "$c" "$(var priority) == 1"
for bad in Minor Blocker Bug2 "Bug Critical" bug critical ""; do
  reset; STDIN="$tmp/slice.in" runtl file-bug "$bad"; check "file-bug '$bad'" "$EXIT_USAGE" "$RC"; is "file-bug '$bad': no curl call" 0 "$(ncalls)"
  holds "file-bug '$bad': a message" [ -n "$OUT$ERR" ]
done
reset; STDIN="$tmp/slice.in" runtl file-bug; check "file-bug without a severity" "$EXIT_USAGE" "$RC"; is "file-bug without a severity: no curl call" 0 "$(ncalls)"
reset; STDIN=/dev/null runtl file-bug Bug; check "file-bug: empty stdin" "$EXIT_USAGE" "$RC"; is "file-bug: empty stdin, no curl call" 0 "$(ncalls)"

# --- statuses --------------------------------------------------------------------------------------------------------------------------
reset; runtl statuses; check "statuses" 0 "$RC"
is "statuses: the team's workflow states, one per line, each once" $'Backlog\nCanceled\nDone\nIn Progress\nIn Review\nTodo' "$(sort <<<"$OUT")"
no "statuses: nothing is written" test -n "$(req_for issueCreate)$(req_for issueUpdate)"
reset; FAKE_CURL_STATUS="$HTTP_SERVER_ERROR" runtl statuses; check "statuses: an HTTP error" 1 "$RC"

# --- move ------------------------------------------------------------------------------------------------------------------------------
reset; runtl move ENG-12 "In Progress"; check "move In Progress" 0 "$RC"
u="$(req_for issueUpdate)"
holds "move: an issueUpdate was sent" [ -n "$u" ]
yes "move: stateId is the id of the named state" rv "$u" "$(var stateId) == \"st-progress\""
yes "move: it names the item (UUID or identifier)" grep -qE 'ENG-12|issue-uuid-12' "$u"
no  "move: no title or description edit" rv "$u" '[.variables | .. | objects | select(has("title") or has("description"))] | length > 0'
reset; runtl move ENG-12 Done --close; check "move Done --close" 0 "$RC"
yes "move Done --close: stateId is st-done" rv "$(req_for issueUpdate)" "$(var stateId) == \"st-done\""
reset; runtl move ENG-12 Done; check "move Done without --close" 0 "$RC"
yes "move Done without --close: the same stateId" rv "$(req_for issueUpdate)" "$(var stateId) == \"st-done\""
reset; runtl move ENG-12 Todo; check "move back to Todo (reopens a closed item by moving it to an open state)" 0 "$RC"
yes "move Todo: stateId is st-todo" rv "$(req_for issueUpdate)" "$(var stateId) == \"st-todo\""
reset; runtl move ENG-12 bogus; check "move: unknown status" "$EXIT_USAGE" "$RC"
for st in Backlog Todo "In Progress" "In Review" Done Canceled; do contains "move bogus: lists $st" "$st" "$OUT$ERR"; done
yes "move bogus: no issueUpdate" test -z "$(req_for issueUpdate)"
reset; runtl move ENG-12 in-progress; check "move: a status name that is not the state's own" "$EXIT_USAGE" "$RC"
yes "move in-progress: no issueUpdate" test -z "$(req_for issueUpdate)"
reset; runtl move ENG-12; check "move: no status" "$EXIT_USAGE" "$RC"; is "move without status: no curl call" 0 "$(ncalls)"
reset; runtl move ENG-12 Done --bogus; check "move: an unknown flag" "$EXIT_USAGE" "$RC"; is "move with an unknown flag: no curl call" 0 "$(ncalls)"
reset; runtl move ENG-404 Done; check "move: the item does not exist" 1 "$RC"
reset; FAKE_CURL_SUCCESS_FALSE=1 runtl move ENG-12 Done; check "move: success false" 1 "$RC"; holds "move: success false: a message" [ -n "$ERR" ]

# --- search ----------------------------------------------------------------------------------------------------------------------------
reset; runtl search login; check "search" 0 "$RC"
is "search: the open items, one '<id> <title>' line each" $'ENG-12 Add login\nENG-13 Add logout' "$OUT"
yes "search: the text reaches the request" grep -rqF login "$cd_"/req-*.json
no  "search: nothing is written" test -n "$(req_for issueCreate)$(req_for issueUpdate)"
reset; printf '[]' >"$cd_/issues.json"; runtl search nothing; check "search: no hit" 0 "$RC"; is "search: no hit prints nothing" "" "$OUT"
reset; runtl search 'say "hi" $(touch '"$tmp"'/pwned4) \'; check "search: hostile text" 0 "$RC"
holds "search: hostile text was not run" [ ! -e "$tmp/pwned4" ]
yes "search: the text is a variable, not part of the query text" rv "$(lastreq)" --arg n 'say "hi" $(touch '"$tmp"'/pwned4) \' '([.variables | .. | strings] | any(contains($n))) and ((.query | contains($n)) | not)'
reset; runtl search; check "search: no text" "$EXIT_USAGE" "$RC"; is "search without text: no curl call" 0 "$(ncalls)"
reset; runtl search ""; check "search: empty text" "$EXIT_USAGE" "$RC"; is "search with empty text: no curl call" 0 "$(ncalls)"

# --- failures: an HTTP error, a GraphQL error, a wrong key are exit 1 with a message ---------------------------------------------------
for mode in status gql wrongkey; do
  for c in "show ENG-12" "size ENG-12" "statuses" "search login" "move ENG-12 Done" "create-slice ENG-12" "file-bug Bug" "new" "new S"; do
    reset
    # shellcheck disable=SC2086
    case "$mode" in
      status)   FAKE_CURL_STATUS="$HTTP_SERVER_ERROR" STDIN="$tmp/item.in" runtl $c ;;
      gql)      FAKE_CURL_GQL_ERROR=1 STDIN="$tmp/item.in" runtl $c ;;
      wrongkey) KEYVAL="$wrongtoken" STDIN="$tmp/item.in" runtl $c ;;
    esac
    check "$mode: $c" 1 "$RC"
    holds "$mode: $c: a message on stderr" [ -n "$ERR" ]
    holds "$mode: $c: nothing printed as a result" [ -z "$OUT" ]
  done
done
reset; FAKE_CURL_STATUS="$HTTP_RATE_LIMITED" runtl show ENG-12; check "show: rate limited (HTTP $HTTP_RATE_LIMITED)" 1 "$RC"
reset; STDIN="$tmp/item.in" FAKE_CURL_SUCCESS_FALSE=1 runtl new; check "new: success false" 1 "$RC"; holds "new: success false: a message" [ -n "$ERR" ]

# --- ids and commands are refused before any call ---------------------------------------------------------------------------------------
injection='$(touch '"$tmp"'/pwned5)'
for cmd in show size create-slice move; do
  for bad in "${BAD_IDS[@]}" "$injection"; do
    reset; extra=(); case "$cmd" in move) extra=(Done) ;; esac
    STDIN="$tmp/slice.in" runtl "$cmd" "$bad" ${extra[@]+"${extra[@]}"}; check "$cmd '$bad'" "$EXIT_USAGE" "$RC"
    is "$cmd '$bad': no curl call" 0 "$(ncalls)"; holds "$cmd '$bad': a message" [ -n "$OUT$ERR" ]
  done
  reset; STDIN="$tmp/slice.in" runtl "$cmd"; check "$cmd without N" "$EXIT_USAGE" "$RC"; is "$cmd without N: no curl call" 0 "$(ncalls)"
done
holds "a bad N is never run" [ ! -e "$tmp/pwned5" ]
reset; runtl frobnicate ENG-12; check "unknown command" "$EXIT_USAGE" "$RC"; is "unknown command: no curl call" 0 "$(ncalls)"
holds "unknown command: a usage message" [ -n "$OUT$ERR" ]
contains "usage names move" "move" "$OUT$ERR"; contains "usage names statuses" "statuses" "$OUT$ERR"
reset; runtl; check "no command" "$EXIT_USAGE" "$RC"; is "no command: no curl call" 0 "$(ncalls)"
reset; runtl release-items; check "release-items is an unknown command" "$EXIT_USAGE" "$RC"; is "release-items: no curl call" 0 "$(ncalls)"
reset; NO_KEY=1 runtl frobnicate; check "unknown command without a key" "$EXIT_USAGE" "$RC"

# --- curl or jq missing: exit 2 naming the tool ------------------------------------------------------------------------------------------
nocurl="$tmp/nocurl"; nojq_bin "$nocurl"; ln -sf "$(command -v jq)" "$nocurl/jq"
nojq="$tmp/nojq"; nojq_bin "$nojq"; ln -sf "$bindir/curl" "$nojq/curl"
reset
out="$(cd "$proj" && LINEAR_API_KEY="$token" LINEAR_TEAM=ENG PATH="$nocurl" "$(command -v bash)" "$tl" show ENG-12 2>&1)"; rc=$?
check "curl missing" "$EXIT_USAGE" "$rc"; contains "curl missing: says curl" "curl" "$out"
out="$(cd "$proj" && LINEAR_API_KEY="$token" LINEAR_TEAM=ENG PATH="$nojq" "$(command -v bash)" "$tl" show ENG-12 2>&1)"; rc=$?
check "jq missing" "$EXIT_USAGE" "$rc"; contains "jq missing: says jq" "jq" "$out"

# --- the whole tool never deletes or archives, never edits text, never builds labels or states --------------------------------------------
reset
STDIN="$tmp/slice.in" runtl create-slice ENG-12; STDIN="$tmp/slice.in" runtl file-bug Critical; STDIN="$tmp/item.in" runtl new M
runtl move ENG-12 "In Review"; runtl move ENG-12 Done --close; runtl statuses; runtl search login; runtl show ENG-12; runtl size ENG-12
holds "sweep: every command ran" [ "$(ncalls)" -ge "$MIN_SWEEP_CALLS" ]
for w in delete Delete archive Archive issueLabelCreate workflowStateCreate teamCreate commentCreate; do
  no "sweep: no '$w' in any request" grep -qF "$w" "$cd_"/req-*.json
done
no "sweep: issueUpdate never edits a title or description" rv "$(req_for issueUpdate)" '[.variables | .. | objects | select(has("title") or has("description"))] | length > 0'

# --- no key in any output, log or file --------------------------------------------------------------------------------------
holds "secrets: no call went out without a key" [ "$(grep -cx none "$tmp/all-auth")" = 0 ]
holds "secrets: the key was in no curl argument (the calls log)" [ "$(grep -cF -- "$token" "$tmp/all-calls")" = 0 ]
holds "secrets: no wrong key in a curl argument either" [ "$(grep -cF -- "$wrongtoken" "$tmp/all-calls")" = 0 ]
holds "secrets: no Authorization header on the command line" [ "$(grep -ci authorization "$tmp/all-calls")" = 0 ]
for opt in -v --verbose --trace --trace-ascii --trace-time -i --include -D --dump-header; do
  holds "secrets: curl never got $opt" [ "$(awk -v o="$opt" -v fs="$UNIT_SEPARATOR" 'BEGIN { RS = "\n"; FS = fs } { for (i = 1; i <= NF; i++) if ($i == o) c++ } END { print c + 0 }' "$tmp/all-calls")" = 0 ]
done
holds "secrets: no stdout or stderr of any run held the key" [ "$(grep -cF -- "$token" "$tmp/captured")" = 0 ]
holds "secrets: no stdout or stderr of any run held the wrong key" [ "$(grep -cF -- "$wrongtoken" "$tmp/captured")" = 0 ]
holds "secrets: the key was never in a file under TMPDIR or in a config file during a call" [ ! -s "$tmp/all-leak" ]
holds "secrets: no temporary file is left behind in TMPDIR" [ ! -s "$tmp/left-in-tmpdir" ]
holds "secrets: no file anywhere under the test folder holds the key" [ -z "$(grep -rlF -- "$token" "$tmp" 2>/dev/null)" ]
holds "secrets: nor the wrong key" [ -z "$(grep -rlF -- "$wrongtoken" "$tmp" 2>/dev/null)" ]

[ "$fails" -eq 0 ] || exit 1   # not `exit "$fails"`: 256 failures would wrap to a pass
exit 0
