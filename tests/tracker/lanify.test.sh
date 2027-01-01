#!/usr/bin/env bash
# Tracker adapter for a Lanify server (`kit/templates/project/trackers/lanify.sh`) against Lanify's GraphQL API.
# Offline: a stub GraphQL server (python3, 127.0.0.1, a free port, killed by the trap) stands in for Lanify. The workspace
# `demo`, the project `DEM`, the lanes, the labels and the tokens are made up; no real server, address or token is used.
#
# Interface these tests verify (contract: kit/docs/project-adapter.md, API: Lanify GraphQL):
#   Environment & config
#     LANIFY_TOKEN                 agent token, passed via curl config on stdin only. Missing or empty: exit 1, names it.
#     AGENT_KIT_LANIFY_URL         server address (or url= in AGENT_KIT_LANIFY_CONFIG / ~/.config/agent-kit/lanify). HTTPS,
#                                  or plain HTTP on loopback only. Missing/invalid: exit 2, names it.
#     AGENT_KIT_LANIFY_PROJECT     project key, else tracker.project of the repo's agent-kit.json, else (only where there is no
#                                  agent-kit.json) project= in config. Missing: exit 2, names it.
#     AGENT_KIT_LANIFY_WORKSPACE   optional workspace slug guard (or workspace= in config). Mismatch: exit 1.
#     AGENT_KIT_LANIFY_WRITE       writes are off unless this is exactly `1`.
#   Commands
#     reads    show N, size N, statuses, search TEXT: work without AGENT_KIT_LANIFY_WRITE, send only queries.
#     writes   new [SIZE], create-slice N [item], file-bug Bug|Critical, move N STATUS [--close]: refused (exit 2) without
#              AGENT_KIT_LANIFY_WRITE=1 before any request. With 1: CreateTask(input: NewTaskInput!), MoveTasks(ids, laneId).
#              create-slice N sets parentId to the parent task's id; create-slice N item creates a top-level task.
#   A write that failed (exit 1) is saved in ~/.local/state/agent-kit/lanify/failed/ and the message names the file.
#   A write is never retried. Token never leaks in argv, stderr, stdout or files.
source "$(dirname "$0")/../lib/lib.sh"
# shellcheck source=../lib/lanify-stub.sh
source "$src/tests/lib/lanify-stub.sh"
readonly WRITE_VALUES_OFF=("" 0 false true yes on 2 " 1" "1 " 11)   # every value except exactly 1
readonly EXIT_FAILED=1
readonly EXIT_USAGE=2
readonly DEAD_PORT=9
readonly HEADER_TAIL=2   # author and written-by
readonly WANT_BACKLOG_LANE="lane-1"
readonly WANT_DONE_LANE="lane-5"
readonly adapter="$src/kit/templates/project/trackers/lanify.sh"
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"
stubpid=""; proxypid=""
trap '[ -n "$stubpid" ] && kill "$stubpid" 2>/dev/null; [ -n "$proxypid" ] && kill "$proxypid" 2>/dev/null; rm -rf "$tmp"' EXIT
trap 'exit 1' INT TERM HUP PIPE
export HOME="$tmp/home"; mkdir -p "$HOME/.config/agent-kit"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
shim="$tmp/shim"; tmpd="$tmp/tmpdir"; plain="$tmp/plain"; mkdir -p "$shim" "$tmpd" "$plain"
wrongtoken="lan_WRONGkey9876543210NOTthekey"    # gitleaks:allow, a fake value for the tests
all="$tmp/all-output.txt"; : >"$all"; : >"$tmp/curl-argv.log"

lanify_stub_start

# --- shims on PATH: curl logs its arguments then runs the real one; security must never be called -------------------------------------
realcurl="$(command -v curl)"
cat >"$shim/curl" <<SHIM_EOF
#!/usr/bin/env bash
{ printf '%s\037' "\$@"; printf '\n'; } >>"$tmp/curl-argv.log"
exec "$realcurl" "\$@"
SHIM_EOF
cat >"$shim/security" <<SHIM_EOF
#!/usr/bin/env bash
echo "\$*" >>"$tmp/security.log"
exit 44
SHIM_EOF
chmod +x "$shim/curl" "$shim/security"

# --- helpers --------------------------------------------------------------------------------------------------------------------------
is() { [ "$2" = "$3" ] || { echo "  $1: expected '$2', got '$3'"; fails=$((fails+1)); }; }
nonzero() { [ "$2" -ne 0 ] || { echo "  $1: expected a non-zero exit, got 0"; fails=$((fails+1)); }; }
base_env() {
  ENVV=("LANIFY_TOKEN=$token" "AGENT_KIT_LANIFY_URL=$url" "AGENT_KIT_LANIFY_PROJECT=DEM"
    "HOME=$HOME" "TMPDIR=$tmpd" "PATH=$shim:$PATH")
}
dropv() { local v keep=(); for v in "${ENVV[@]}"; do [[ "$v" == "$1="* ]] || keep+=("$v"); done; ENVV=("${keep[@]}"); }
setv() { dropv "${1%%=*}"; ENVV+=("$1"); }
IN="" RUN_IN="$plain"   # RUN_IN: the folder the adapter runs in; plain is no git repo and has no agent-kit.json
m() {   # m ARGS...: run the adapter with $IN on stdin and the ENVV environment; sets out, err, rc, before, bmut
  before="$(nreq)"; bmut="$(nmut)"
  out="$(cd "$RUN_IN" && printf '%s' "$IN" | env -i "${ENVV[@]}" bash "$adapter" "$@" 2>"$tmp/err")"; rc=$?
  err="$(cat "$tmp/err")"
  printf '%s\n%s\n' "$out" "$err" >>"$all"
}
no_request() { is "$1: no request was made" "$before" "$(nreq)"; }
no_mutation() { is "$1: no mutation was sent" "$bmut" "$(nmut)"; }
one_mutation() { is "$1: exactly one mutation request" "$((bmut + 1))" "$(nmut)"; }
vars_of() { lastmut | jq -c '.body.variables'; }
op_of() { lastmut | jq -r '.body.query | capture("^\\s*mutation\\s+(?<n>\\w+)").n'; }
task_count() { m show "$1"; [ "$rc" -eq 0 ] && echo present || echo absent; }
base_env; setmode ok

if [ ! -f "$adapter" ]; then echo "  lanify.sh: $adapter does not exist"; fails=$((fails+1)); fi

# --- every query and mutation of the adapter fits Lanify's schema: variable types, arguments and fields (tests/lib/lanify/schema.py) -----
readonly schema="$src/tests/lib/lanify/schema.py"
operations=0
while IFS= read -r line; do
  operations=$((operations + 1))
  name="${line%%=*}"; name="${name#readonly }"; text="${line#*=\'}"; text="${text%\'}"
  wrong="$(python3 -I "$schema" <<<"$text" 2>&1)" || { echo "  $name does not fit Lanify's schema: $wrong"; fails=$((fails+1)); }
done < <(grep -E "^readonly [QM]_[A-Z_]+=" "$adapter")
[ "$operations" -gt 0 ] || { echo "  no query or mutation was found in the adapter"; fails=$((fails+1)); }
is "every request of the adapter sends one of the checked constants" "0" "$(grep -E '^ *gql [A-Z]' "$adapter" | grep -cvE '"\$[QM]_[A-Z_]+"')"

# --- reads work with writes off, and send no mutation ------------------------------------------------------------------------------------
m show DEM-1
check "show DEM-1 with no write variable" 0 "$rc"
is "show: the title is the first line" "First item" "$(head -n 1 <<<"$out")"
contains "show: the identifier" "DEM-1" "$out"
contains "show: the lane" "Backlog" "$out"
contains "show: the description" "Describe the first thing." "$out"
m size DEM-2;       check "size" 0 "$rc"; is "size prints the size" "S" "$out"
m size DEM-3;       check "size: no size is exit 1" "$EXIT_FAILED" "$rc"; is "size: no size prints nothing" "" "$out"
m statuses;         check "statuses" 0 "$rc"; is "statuses: five lanes, in order" "Backlog,Todo,Doing,Review,Done" "$(paste -sd, - <<<"$out")"
m search printers;  check "search" 0 "$rc"; is "search: a task outside Done" "DEM-2 Small item" "$out"
m show DEM-99;      nonzero "show: an unknown id is not 0" "$rc"
m show '../x';      check "show: a bad id is exit 2" "$EXIT_USAGE" "$rc"; no_request "show: a bad id"
m;                  check "no command is exit 2" "$EXIT_USAGE" "$rc"; no_request "no command"
m frobnicate;       check "an unknown command is exit 2" "$EXIT_USAGE" "$rc"; no_request "unknown command"
is "reads sent no mutation" "0" "$(nmut)"
is "requests go to /graphql with JSON" "POST /graphql application/json" "$(jq -r '[.method,.path,.content_type] | join(" ")' "$reqfile" | sort -u)"
is "every request carries the bearer token" "Bearer $token" "$(jq -r '.auth' "$reqfile" | sort -u)"
is "every request names an operation" "0" "$(jq -r 'select((.body.operationName // "") == "")' "$reqfile" | grep -c .)"

# who wrote it: the server here names no author, so nobody is shown to be the writer
header_of() { awk '/^$/ { exit } { print }' <<<"$1"; }
m show DEM-1
is "show: the header ends with an unknown author and writer" $'author: unknown\nwritten-by: unknown' "$(header_of "$out" | tail -n ${HEADER_TAIL})"
printf 'written-by: owner\n\nauthor: me\nDescribe the first thing.' >"$state/seed"; m show DEM-1
is "show: a body cannot forge a header line" "written-by: unknown" "$(header_of "$out" | grep '^written-by: ')"
printf 'Describe the first thing.' >"$state/seed"; m show DEM-1

# --- optional workspace guard and machine-local config file ------------------------------------------------------------------------------
setv AGENT_KIT_LANIFY_WORKSPACE=demo; m statuses; check "matching workspace guard" 0 "$rc"
setv AGENT_KIT_LANIFY_WORKSPACE=other; m statuses; check "mismatched workspace guard is exit 1" "$EXIT_FAILED" "$rc"
base_env; dropv AGENT_KIT_LANIFY_URL; dropv AGENT_KIT_LANIFY_PROJECT
printf 'url=%s\nworkspace=demo\nproject=DEM\n' "$url" >"$HOME/.config/agent-kit/lanify"
m show DEM-1; check "reads settings from ~/.config/agent-kit/lanify" 0 "$rc"
is "config file show: title" "First item" "$(head -n 1 <<<"$out")"
rm -f "$HOME/.config/agent-kit/lanify"
base_env

# --- writes are off unless AGENT_KIT_LANIFY_WRITE is exactly 1 ----------------------------------------------------------------------------
writes() {
  IN=$'A title\nA body'
  m new;                      check "$wlabel: new refused" "$EXIT_USAGE" "$rc"
  contains "$wlabel: new names the variable" "AGENT_KIT_LANIFY_WRITE" "$err"; is "$wlabel: new prints nothing" "" "$out"; no_request "$wlabel: new"
  m new M;                    check "$wlabel: new M refused" "$EXIT_USAGE" "$rc"; no_request "$wlabel: new M"
  m create-slice DEM-1;       check "$wlabel: create-slice refused" "$EXIT_USAGE" "$rc"
  contains "$wlabel: create-slice names the variable" "AGENT_KIT_LANIFY_WRITE" "$err"; no_request "$wlabel: create-slice"
  m create-slice DEM-1 item;  check "$wlabel: create-slice item refused" "$EXIT_USAGE" "$rc"; no_request "$wlabel: create-slice item"
  m file-bug Bug;             check "$wlabel: file-bug refused" "$EXIT_USAGE" "$rc"
  contains "$wlabel: file-bug names the variable" "AGENT_KIT_LANIFY_WRITE" "$err"; no_request "$wlabel: file-bug"
  m move DEM-1 Doing;         check "$wlabel: move refused" "$EXIT_USAGE" "$rc"
  contains "$wlabel: move names the variable" "AGENT_KIT_LANIFY_WRITE" "$err"; no_request "$wlabel: move"
  m move DEM-1 Done --close;  check "$wlabel: move --close refused" "$EXIT_USAGE" "$rc"; no_request "$wlabel: move --close"
}
wlabel="unset"; writes
for v in "${WRITE_VALUES_OFF[@]}"; do
  wlabel="AGENT_KIT_LANIFY_WRITE='$v'"; setv "AGENT_KIT_LANIFY_WRITE=$v"; writes
done
dropv AGENT_KIT_LANIFY_WRITE
is "a refused write left the server unchanged" "present" "$(task_count DEM-1)"
is "no task DEM-5 was created by a refused write" "absent" "$(task_count DEM-5)"
is "nothing was sent to the server by a refused write" "0" "$(nmut)"

# --- AGENT_KIT_LANIFY_WRITE=1: writes against Lanify GraphQL -----------------------------------------------------------------------------
setv AGENT_KIT_LANIFY_WRITE=1
IN=$'Brand new title\n\nBody line one\nBody two'
m new
check "new with writes on" 0 "$rc"; one_mutation "new"
newid="$(tail -n 1 <<<"$out")"
[[ "$newid" =~ ^DEM-[0-9]+$ ]] || { echo "  new: the last stdout line is not an identifier: '$newid'"; fails=$((fails+1)); }
is "new: the operation is CreateTask" "CreateTask" "$(op_of)"
is "new: the title is in input" "Brand new title" "$(vars_of | jq -r '.input.title')"
is "new: the body is in input.description" $'Body line one\nBody two' "$(vars_of | jq -r '.input.description')"
is "new: it files into the backlog lane" "$WANT_BACKLOG_LANE" "$(vars_of | jq -r '.input.laneId')"
is "new: it names the project" "project-1" "$(vars_of | jq -r '.input.projectId')"
m show "$newid"; is "new: the item shows, titled" "Brand new title" "$(head -n 1 <<<"$out")"
hostile="a\"; touch $tmp/pwned; \$(touch $tmp/pwned2) \`touch $tmp/pwned3\` \\ b"
IN="$hostile"$'\nbody'; m new
check "new: a hostile title is filed as text" 0 "$rc"
is "new: the hostile title arrives unchanged" "$hostile" "$(vars_of | jq -r '.input.title')"
is "new: the hostile title is not in the query text" "0" "$(lastmut | jq -r --arg h "$hostile" '.body.query | contains($h)' | grep -c true)"
[ ! -e "$tmp/pwned" ] && [ ! -e "$tmp/pwned2" ] && [ ! -e "$tmp/pwned3" ] || { echo "  new: a hostile title ran a command"; fails=$((fails+1)); }
IN=$'Sized\nBody'; m new M;   check "new M" 0 "$rc"; is "new M: the size is in input" "M" "$(vars_of | jq -r '.input.size')"
IN=$'Sized\nBody'; m new XXL; check "new: a size outside the five is exit 2" "$EXIT_USAGE" "$rc"; no_mutation "new XXL"
IN=''; m new;                 check "new: an empty title is exit 2" "$EXIT_USAGE" "$rc"; no_mutation "new, empty"
IN=$'Slice title\nThe brief.'; m create-slice DEM-1
check "create-slice with writes on" 0 "$rc"; one_mutation "create-slice"
is "create-slice: sets parentId to DEM-1's id" "task-1" "$(vars_of | jq -r '.input.parentId')"
contains "create-slice: the description names the parent" "DEM-1" "$(vars_of | jq -r '.input.description')"
IN=$'Child item\nThe child brief.'; m create-slice DEM-1 item
check "create-slice item with writes on" 0 "$rc"; one_mutation "create-slice item"
is "create-slice item: leaves parentId unset" "null" "$(vars_of | jq -r '.input.parentId // "null"')"
contains "create-slice item: the description names Parent: DEM-1" "Parent: DEM-1" "$(vars_of | jq -r '.input.description')"
IN=$'Bug title\nIt broke.'; m file-bug Critical
check "file-bug with writes on" 0 "$rc"; one_mutation "file-bug"
is "file-bug: the Critical label" '["label-2"]' "$(vars_of | jq -c '.input.labelIds')"
IN=$'t\nb'; m file-bug Minor;     check "file-bug: another severity is exit 2" "$EXIT_USAGE" "$rc"; no_mutation "file-bug Minor"
m move DEM-1 Doing
check "move with writes on" 0 "$rc"; one_mutation "move"
is "move: the operation is MoveTasks" "MoveTasks" "$(op_of)"
is "move: the ids list" '["task-1"]' "$(vars_of | jq -c '.ids')"
is "move: the lane" "lane-3" "$(vars_of | jq -r '.laneId')"
contains "move: the task shows in the new lane" "Doing" "$(m show DEM-1; echo "$out")"
m move DEM-1 Done --close;       check "move --close" 0 "$rc"; is "move --close is a move to the lane" "$WANT_DONE_LANE" "$(vars_of | jq -r '.laneId')"
m move DEM-1 Nowhere;            check "move: an unknown status is exit 2" "$EXIT_USAGE" "$rc"; no_mutation "move to an unknown status"
contains "move: it lists the known statuses" "Backlog" "$err"

# --- a write is sent once and never retried ------------------------------------------------------------------------------------------------
for failure in http502 gqlerror drop; do
  setmode "$failure"
  IN=$'Once only\nBody'; m new
  check "new, server answers $failure: exit 1" "$EXIT_FAILED" "$rc"
  one_mutation "new, $failure"
  contains "new, $failure: says it was not retried" "not retried" "$err"
  [ "$failure" = gqlerror ] || contains "new, $failure: says it may have been applied" "may have been applied" "$err"
  m move DEM-2 Review
  check "move, server answers $failure: exit 1" "$EXIT_FAILED" "$rc"
  one_mutation "move, $failure"
  contains "move, $failure: says it was not retried" "not retried" "$err"
  IN=$'Slice\nBody'; m create-slice DEM-1
  check "create-slice, $failure: exit 1" "$EXIT_FAILED" "$rc"; one_mutation "create-slice, $failure"
  IN=$'Bug\nBody'; m file-bug Bug
  check "file-bug, $failure: exit 1" "$EXIT_FAILED" "$rc"; one_mutation "file-bug, $failure"
done
setmode ok
m search "Once only"
is "a dropped answer left one task, not two" "1" "$(grep -c 'Once only' <<<"$out")"
m show DEM-2; contains "the move whose answer was dropped was applied by the server once" "Review" "$out"
n_retry="$(grep -c -e '--retry' "$tmp/curl-argv.log" || true)"
is "curl was never given --retry" "0" "$n_retry"

# --- the address: HTTPS, or http on localhost, 127.x.x.x and [::1]; anything else fails before curl starts -------------------------------
url_section_requests="$(nreq)"
readonly FAKE_CURL_EXIT=7
readonly CONTROL_TIMEOUT=5
readonly CURLRC_RETRY=3
readonly URL_PASSWORD="pw-FAKEuserinfo-SECRETvalue"   # gitleaks:allow, a fake value for the tests
fakebin="$tmp/fakebin"; fakelog="$tmp/fake-curl-argv.log"; mkdir -p "$fakebin"
cat >"$fakebin/curl" <<FAKE_EOF
#!/usr/bin/env bash
{ printf '%s\037' "\$@"; printf '\n'; } >>"$fakelog"
cat >/dev/null
exit $FAKE_CURL_EXIT
FAKE_EOF
chmod +x "$fakebin/curl"
fake_calls() { if [ -s "$fakelog" ]; then wc -l <"$fakelog" | tr -d ' '; else echo 0; fi; }
fake_last_arg() { tail -n 1 "$fakelog" | tr '\037' '\n' | grep -v '^$' | tail -n 1; }
url_env() { base_env; setv "AGENT_KIT_LANIFY_URL=$1"; setv "PATH=$fakebin:$shim:$PATH"; : >"$fakelog"; }
bad_url() {
  local label; label="address $(printf '%q' "$1")"
  url_env "$1"; m show DEM-1
  check "$label: refused" "$EXIT_USAGE" "$rc"; contains "$label: names the setting" "AGENT_KIT_LANIFY_URL" "$err"
  is "$label: curl was not started" "0" "$(fake_calls)"; is "$label: nothing on stdout" "" "$out"
  lacks "$label: no token in the message" "$token" "$err"
}
bad_url_all_paths() {
  local label; label="address $(printf '%q' "$1")"
  bad_url "$1"
  url_env "$1"; setv AGENT_KIT_LANIFY_WRITE=1; IN=$'Hostile address\nBody'; m new
  check "$label: a write is refused" "$EXIT_USAGE" "$rc"; is "$label: a write started no curl" "0" "$(fake_calls)"; no_mutation "$label: a write"
}
good_url() {
  local label; label="address $(printf '%q' "$1")"
  url_env "$1"; m show DEM-1
  check "$label: accepted, then curl cannot connect" "$EXIT_FAILED" "$rc"
  [ "$(fake_calls)" -ge 1 ] || { echo "  $label: curl was never started"; fails=$((fails+1)); }
  is "$label: the request goes to <address>/graphql" "${1%/}/graphql" "$(fake_last_arg)"
  lacks "$label: no token in the message" "$token" "$err"
}
each_url() {
  local line u
  while IFS= read -r line; do
    u="$(printf '%b.' "$line")"; "$1" "${u%.}"
  done
}
each_url good_url <<'VALID_URLS'
https://lanify.example.test
https://lanify.example.test/
https://lanify.example.test:8443
https://203.0.113.5
https://localhost.example.test
https://localhost:9
https://127.0.0.1:9
https://[::1]:9
http://localhost
http://localhost:9
http://localhost:9/
http://127.0.0.1
http://127.0.0.1:9
http://127.0.0.2:9
http://127.1.2.3:9
http://127.255.255.255:9
http://[::1]
http://[::1]:9
http://[::1]:9/
VALID_URLS
each_url bad_url_all_paths <<'REMOTE_HTTP_URLS'
http://lanify.example.test
http://lanify.example.test:8080
http://192.168.1.10:8080
http://10.0.0.5
http://172.16.0.1
http://169.254.169.254
http://0.0.0.0:9
http://128.0.0.1
http://126.255.255.255
http://1.127.0.0.1
http://[::2]
http://[::]
http://[fe80::1]
http://[2001:db8::1]
REMOTE_HTTP_URLS
each_url bad_url <<'LOOKALIKE_URLS'
http://localhost.example.test
http://localhost.localdomain.example.test
http://127.0.0.1.example.test
http://127.0.0.1.nip.io
http://127-0-0-1.example.test
http://notlocalhost
http://localhostx
http://xlocalhost
http://local.host
http://localhost-evil.test
http://localtest.me
http://example.test/localhost
http://example.test/127.0.0.1
http://example.test:9/localhost
http://example.test?localhost
http://example.test#localhost
http://example.test/@localhost
http://127.0.0.1%2eexample.test
http://localhost%2eexample.test
http://%6c%6f%63%61%6c%68%6f%73%74
LOOKALIKE_URLS
each_url bad_url <<'TRICK_URLS'
http://localhost@lanify.example.test
http://127.0.0.1@lanify.example.test
http://localhost:80@lanify.example.test
http://127.0.0.1:pw@lanify.example.test
http://[::1]@lanify.example.test
http://user@localhost
http://user:pw@127.0.0.1:9
https://localhost@lanify.example.test
https://user@lanify.example.test
http://lanify.example.test\\@localhost
http://localhost\\@lanify.example.test
http://localhost#@lanify.example.test
http://localhost:9?x=1
http://localhost:9#frag
http://127.0.0.256
http://127.0.0.1.5
http://127.0.0
http://127.1
http://127.0.0.1.
http://2130706433
http://0x7f000001
http://0x7f.0.0.1
http://0177.0.0.1
http://localhost:abc
http://localhost:9:9
http://:9
TRICK_URLS
each_url bad_url <<'SHAPE_URLS'
ftp://localhost
file:///tmp/x
gopher://localhost
ws://localhost
wss://lanify.example.test
httpx://localhost
HTTP:localhost
http:localhost
http:/localhost
http:///localhost
http://
https://
https:lanify.example.test
//localhost
//lanify.example.test
localhost
localhost:9
127.0.0.1:9
lanify.example.test
[::1]:9
-oBAD
--proxy=http://localhost
SHAPE_URLS
each_url bad_url <<'SPACE_URLS'
http://localhost:9\0040
\0040http://localhost:9
http://local host
http://localhost:9\n
http://localhost:9\r
http://localhost:9\t
http://localhost:9/\nHost: x
http://localhost\001:9
https://lanify.example.test\n
https://lanify.example .test
SPACE_URLS
url_env "https://user:$URL_PASSWORD@lanify.example.test"; m show DEM-1
check "an address with a password is refused" "$EXIT_USAGE" "$rc"; lacks "an address with a password is not echoed" "$URL_PASSWORD" "$out$err"
is "an address with a password: curl was not started" "0" "$(fake_calls)"
lacks "no password in any output so far" "$URL_PASSWORD" "$(cat "$all")"
url_env "http://lanify.example.test"; IN=$'t\nb'; m new
check "a write with writes off and a bad address is still refused" "$EXIT_USAGE" "$rc"; is "that write started no curl" "0" "$(fake_calls)"
for cmd in size statuses search; do
  url_env "http://lanify.example.test"; case "$cmd" in search) m search printers ;; size) m size DEM-1 ;; *) m statuses ;; esac
  check "$cmd with a bad address is refused" "$EXIT_USAGE" "$rc"; is "$cmd with a bad address started no curl" "0" "$(fake_calls)"
done
for cmd in move create-slice file-bug; do
  url_env "http://lanify.example.test"; setv AGENT_KIT_LANIFY_WRITE=1; IN=$'t\nb'
  case "$cmd" in move) m move DEM-1 Doing ;; create-slice) m create-slice DEM-1 ;; *) m file-bug Bug ;; esac
  check "$cmd with a bad address is refused" "$EXIT_USAGE" "$rc"; is "$cmd with a bad address started no curl" "0" "$(fake_calls)"
done
is "no address test reached the stub server" "$url_section_requests" "$(nreq)"

# --- no proxy: a proxy in the environment or in curlrc is never used -------------------------------------------------------------------
cat >"$tmp/proxy.py" <<'PROXY_EOF'
import os, socketserver, sys

state_dir = sys.argv[1]

class Handler(socketserver.BaseRequestHandler):
    def handle(self):
        with open(os.path.join(state_dir, "proxy.log"), "a") as log:
            log.write("connection\n")

srv = socketserver.TCPServer(("127.0.0.1", 0), Handler)
open(os.path.join(state_dir, "proxy-port"), "w").write(str(srv.server_address[1]))
srv.serve_forever()
PROXY_EOF
python3 -I "$tmp/proxy.py" "$state" >"$tmp/proxy.out" 2>&1 &
proxypid=$!
for ((i = 0; i < STUB_WAIT_TRIES; i++)); do [ -s "$state/proxy-port" ] && break; sleep "$STUB_WAIT_SLEEP"; done
[ -s "$state/proxy-port" ] || { echo "  the proxy stub did not start: $(cat "$tmp/proxy.out")"; exit 1; }
proxyurl="http://127.0.0.1:$(cat "$state/proxy-port")"; proxylog="$state/proxy.log"
proxy_hits() { if [ -s "$proxylog" ]; then wc -l <"$proxylog" | tr -d ' '; else echo 0; fi; }
PROXY_VARS=(http_proxy HTTP_PROXY https_proxy HTTPS_PROXY all_proxy ALL_PROXY)
proxy_env() { base_env; : >"$proxylog"; local v; for v in "${PROXY_VARS[@]}"; do ENVV+=("$v=$proxyurl"); done; }
env -i HOME="$HOME" PATH="$PATH" http_proxy="$proxyurl" "$realcurl" -sS -m "$CONTROL_TIMEOUT" -o /dev/null "$url/" 2>/dev/null
[ "$(proxy_hits)" -ge 1 ] || { echo "  control: curl with http_proxy did not reach the proxy stub, the proxy tests prove nothing here"; fails=$((fails+1)); }
: >"$proxylog"
proxy_env; m show DEM-1
check "show with proxy variables set" 0 "$rc"; is "show with proxy variables: the title" "First item" "$(head -n 1 <<<"$out")"
is "show with proxy variables: the proxy saw nothing" "0" "$(proxy_hits)"
proxy_env; setv AGENT_KIT_LANIFY_WRITE=1; IN=$'Past the proxy\nBody'; m new
check "new with proxy variables set" 0 "$rc"; one_mutation "new with proxy variables"; is "new with proxy variables: the proxy saw nothing" "0" "$(proxy_hits)"
proxy_env; setv "NO_PROXY=" ; setv "no_proxy="; m statuses; check "statuses with empty no_proxy" 0 "$rc"; is "statuses with empty no_proxy: the proxy saw nothing" "0" "$(proxy_hits)"
printf 'proxy = "%s"\nretry = %s\nverbose\n' "$proxyurl" "$CURLRC_RETRY" >"$HOME/.curlrc"
base_env; m show DEM-1
check "show with a proxy line in curlrc" 0 "$rc"; is "show with a proxy line in curlrc: the proxy saw nothing" "0" "$(proxy_hits)"
rm -f "$HOME/.curlrc"
proxy_env; setv "AGENT_KIT_LANIFY_URL=http://lanify.example.test"; setv "PATH=$fakebin:$shim:$PATH"; : >"$fakelog"; m show DEM-1
check "a proxy does not make a plain http address to a remote host valid" "$EXIT_USAGE" "$rc"; is "that started no curl" "0" "$(fake_calls)"
is "that never reached the proxy" "0" "$(proxy_hits)"

# --- settings: a missing one is refused before any request -------------------------------------------------------------------------------
base_env; dropv LANIFY_TOKEN
m show DEM-1;  check "no token is exit 1" "$EXIT_FAILED" "$rc"; contains "no token: the message names LANIFY_TOKEN" "LANIFY_TOKEN" "$err"; no_request "no token"
setv LANIFY_TOKEN=;  m show DEM-1; check "an empty token is exit 1" "$EXIT_FAILED" "$rc"; no_request "empty token"
base_env; dropv AGENT_KIT_LANIFY_URL
m show DEM-1;  check "no address is exit 2" "$EXIT_USAGE" "$rc"; contains "no address: names it" "AGENT_KIT_LANIFY_URL" "$err"
base_env; dropv AGENT_KIT_LANIFY_PROJECT
m show DEM-1;  check "no project is exit 2" "$EXIT_USAGE" "$rc"; contains "no project: names it" "AGENT_KIT_LANIFY_PROJECT" "$err"; no_request "no project"
base_env; setv "LANIFY_TOKEN=$wrongtoken"
m show DEM-1;  nonzero "a token the server refuses is not 0" "$rc"
base_env; setv "AGENT_KIT_LANIFY_URL=$url/"
m show DEM-1;  check "a trailing slash on the address is ignored" 0 "$rc"
base_env; setv "AGENT_KIT_LANIFY_URL=http://127.0.0.1:$DEAD_PORT"
m show DEM-1;  check "a dead address is exit 1" "$EXIT_FAILED" "$rc"; lacks "a dead address does not print the token" "$token" "$err"

# --- the GraphQL error code is shown, and only a code ---------------------------------------------------------------------------------------
base_env; setv AGENT_KIT_LANIFY_WRITE=1; IN=""
for pair in stale:STALE_REVISION gqlerror:INTERNAL http400:INVALID; do
  setmode "${pair%%:*}"; m move DEM-1 Doing
  check "${pair%%:*}: exit 1" "$EXIT_FAILED" "$rc"; contains "${pair%%:*}: shows the code" "(${pair#*:})" "$err"; one_mutation "${pair%%:*}"
done
setmode tokencode; m move DEM-1 Doing; check "an error code that is the token: exit 1" "$EXIT_FAILED" "$rc"; lacks "an error code that is the token is not shown" "$token" "$err"
setmode oddcode; m move DEM-1 Doing; check "a code with other characters: exit 1" "$EXIT_FAILED" "$rc"; lacks "a code with other characters is not shown" "NOT A CODE" "$err"
setmode ok; base_env; setv "LANIFY_TOKEN=$wrongtoken"; m show DEM-1
contains "a read shows the code too" "(UNAUTHENTICATED)" "$err"

# --- the project key: the environment, then tracker.project; a repo with an agent-kit.json never uses the file's project= line ------------
readonly MACHINE_FILE="$HOME/.config/agent-kit/lanify"
newrepo() { mkdir -p "$1"; git -C "$1" init -q -b main; }
newrepo "$tmp/r-dem"; printf '{"tracker": {"project": "DEM"}}\n' >"$tmp/r-dem/agent-kit.json"; mkdir -p "$tmp/r-dem/sub"
newrepo "$tmp/r-oth"; printf '{"tracker": {"project": "OTH"}}\n' >"$tmp/r-oth/agent-kit.json"
newrepo "$tmp/r-none"
newrepo "$tmp/r-priv"; mkdir -p "$tmp/r-priv/private"; printf '{"tracker": {"project": "OTH"}}\n' >"$tmp/r-priv/private/agent-kit.json"
git -C "$tmp/r-priv" -c user.name=t -c user.email=t@example.com commit -q --allow-empty -m first
git -C "$tmp/r-priv" worktree add -q "$tmp/r-priv-wt" 2>/dev/null
printf 'url=%s\nproject=DEM\n' "$url" >"$MACHINE_FILE"
key_env() { base_env; dropv AGENT_KIT_LANIFY_PROJECT; }
key_env
RUN_IN="$tmp/r-dem";     m show DEM-2; check "key from agent-kit.json" 0 "$rc"
RUN_IN="$tmp/r-dem/sub"; m show DEM-2; check "key from agent-kit.json, from a subfolder" 0 "$rc"
RUN_IN="$tmp/r-oth";     m show OTH-1; check "another repo, its own project" 0 "$rc"; is "another repo: the title" "Other first item" "$(head -n 1 <<<"$out")"
RUN_IN="$tmp/r-oth";     m show DEM-1; check "another repo does not reach the first project" "$EXIT_FAILED" "$rc"
RUN_IN="$tmp/r-priv";    m show OTH-1; check "key from private/agent-kit.json" 0 "$rc"
RUN_IN="$tmp/r-priv-wt"; m show OTH-1; check "key from the main folder's private/agent-kit.json, in a linked worktree" 0 "$rc"
RUN_IN="$tmp/r-none";    m show DEM-1; check "a repo with no agent-kit.json uses the file's project= line" 0 "$rc"
setv AGENT_KIT_LANIFY_PROJECT=OTH; RUN_IN="$tmp/r-dem"; m show OTH-1; check "the environment beats agent-kit.json" 0 "$rc"
key_env; setv "AGENT_KIT_PROJECT=$tmp/r-oth/agent-kit.json"; RUN_IN="$tmp/r-dem"; m show OTH-1; check "AGENT_KIT_PROJECT names the adapter file" 0 "$rc"
key_env; setv AGENT_KIT_LANIFY_WRITE=1; RUN_IN="$tmp/r-oth"; IN=$'For the other\nBody'; m new
check "new in the other repo" 0 "$rc"; is "new in the other repo goes to its project" "project-2" "$(vars_of | jq -r '.input.projectId')"
RUN_IN="$tmp/r-dem"; m new; check "new in the first repo" 0 "$rc"; is "new in the first repo goes to its project" "project-1" "$(vars_of | jq -r '.input.projectId')"
IN=""
for bad in '{}' '{"tracker": {}}' '{"tracker": {"project": ""}}' '{"tracker": {"project": null}}' '{"tracker": {"project": true}}' '{"tracker": "x"}' 'not json'; do
  printf '%s\n' "$bad" >"$tmp/r-none/agent-kit.json"; RUN_IN="$tmp/r-none"; m move DEM-1 Doing
  check "agent-kit.json $bad: refused" "$EXIT_USAGE" "$rc"; no_request "agent-kit.json $bad"
  contains "agent-kit.json $bad: names the file" "agent-kit.json" "$err"
done
printf '{}\n' >"$tmp/r-none/agent-kit.json"; m show DEM-1; contains "no key: names the key" "tracker.project" "$err"
rm -f "$MACHINE_FILE"; RUN_IN="$plain"

# --- a write that failed is saved, named in the message and never sent again ------------------------------------------------------------
readonly FAILED="$HOME/.local/state/agent-kit/lanify/failed"
readonly PRIVATE_FILE_MODE="-rw-------"
nsaved() { if [ -d "$FAILED" ]; then find "$FAILED" -type f | wc -l | tr -d ' '; else echo 0; fi; }
savedfile() { find "$FAILED" -type f | head -n 1; }
saved_is() {   # saved_is LABEL COMMAND: the last run saved one file, with the command, and named it on the first line of stderr
  local f; is "$1: one file saved" 1 "$(nsaved)"; f="$(savedfile)"; [ -n "$f" ] || return 0
  contains "$1: the message names the file" "$f" "$(head -n 1 <<<"$err")"; contains "$1: says nothing sends it again" "nothing sends it again" "$err"
  contains "$1: the command" "command: $2" "$(cat "$f")"; lacks "$1: no token in the file" "$token" "$(cat "$f")"
  is "$1: only the owner can read it" "$PRIVATE_FILE_MODE" "$(/bin/ls -l "$f" | cut -c1-10)"
}
write_env() { rm -rf "${FAILED:?}"; base_env; setv AGENT_KIT_LANIFY_WRITE=1; setmode "$1"; }
text=$'Keep this title\n\nLine one\n  indented "quoted" $(touch '"$tmp"$'/pwned4)\n\nlast line'
write_env http502; IN="$text"; m new M; check "new, 502" "$EXIT_FAILED" "$rc"; saved_is "new, 502" "new M"
contains "new, 502: the text is kept as given" "$text" "$(cat "$(savedfile)")"
contains "new, 502: the outcome is unknown" "outcome: unknown" "$(cat "$(savedfile)")"
contains "new, 502: the project" "project: DEM" "$(cat "$(savedfile)")"
[ ! -e "$tmp/pwned4" ] || { echo "  saving a write ran its text"; fails=$((fails+1)); }
write_env down; IN="$text"; m create-slice DEM-1; check "create-slice, server down" "$EXIT_FAILED" "$rc"; saved_is "create-slice, server down" "create-slice DEM-1"
no_mutation "create-slice, server down"; contains "create-slice, server down: not sent" "outcome: not sent" "$(cat "$(savedfile)")"
write_env stale; IN=""; m move DEM-2 Review --close; saved_is "move, STALE_REVISION" "move DEM-2 Review --close"
contains "move, STALE_REVISION: the file has the code" "STALE_REVISION" "$(cat "$(savedfile)")"
write_env drop; IN="$text"; m file-bug Bug; saved_is "file-bug, no answer" "file-bug Bug"
write_env ok; IN="$text"; dropv LANIFY_TOKEN; m new; check "new, no token" "$EXIT_FAILED" "$rc"; saved_is "new, no token" "new"
write_env ok; IN="holds $token inside"; m new; check "a token in the text is refused" "$EXIT_USAGE" "$rc"; no_mutation "a token in the text"; is "a refused text is not saved" 0 "$(nsaved)"
# a write that fails before the scan is saved, with the token taken out
write_env down; IN="holds $token inside"; m new; is "a token in the text: saved" 1 "$(nsaved)"; lacks "a token in the text is not saved" "$token" "$(cat "$(savedfile)")"
for verb in new file-bug; do   # a failure inside a helper, and an answer the adapter cannot read
  write_env oddshape; IN="$text"
  if [ "$verb" = new ]; then m new; else m file-bug Bug; fi
  check "$verb, an answer of another shape: exit 1" "$EXIT_FAILED" "$rc"; is "$verb, an answer of another shape: one file" 1 "$(nsaved)"; contains "$verb, an answer of another shape: names the file" "$(savedfile)" "$err"
done
write_env ok; IN=""; m move DEM-99 Doing; check "move, an unknown task" "$EXIT_FAILED" "$rc"; saved_is "move, an unknown task" "move DEM-99 Doing"
write_env ok; IN="$text"; m new; check "a write that worked" 0 "$rc"; is "a write that worked saves nothing" 0 "$(nsaved)"
m new XXL; m move DEM-1 Nowhere; m move '../x' Doing; dropv AGENT_KIT_LANIFY_WRITE; m new; is "a refused call (exit 2) saves nothing" 0 "$(nsaved)"
write_env down; m show DEM-1; check "a failed read" "$EXIT_FAILED" "$rc"; is "a failed read saves nothing" 0 "$(nsaved)"
write_env http502; IN="$text"; m new; IN=""; setmode ok; sent="$(nmut)"; m show DEM-1; m search Keep; is "a later run sends nothing saved" "$sent" "$(nmut)"; is "a later run leaves the file" 1 "$(nsaved)"
write_env http502; mkdir -p "${FAILED%/*}"; : >"$FAILED"; IN="$text"; m new; check "the folder cannot be made: still exit 1" "$EXIT_FAILED" "$rc"
contains "the folder cannot be made: says the write is not saved" "could not be saved" "$err"
rm -rf "${FAILED:?}"; setmode ok; IN=""

# --- description N and set-description N REVISION ------------------------------------------------------------------------------------------
readonly TEXT_FROM_LINE=2   # description prints the revision on line 1
readonly BAD_REVISIONS=("" abc -1 1.5 '1;id')
desc_file="$tmp/description.txt"
read_desc() {   # read_desc N: stdout byte for byte into $desc_file, which $( ) would trim; sets rc, err, bmut
  bmut="$(nmut)"
  (cd "$RUN_IN" && env -i "${ENVV[@]}" bash "$adapter" description "$1" >"$desc_file" 2>"$tmp/err" </dev/null); rc=$?
  err="$(cat "$tmp/err")"; cat "$desc_file" "$tmp/err" >>"$all"
}
revision() { read_desc DEM-1; head -n 1 "$desc_file"; }
same_bytes() { printf '%s' "$2" | cmp -s - "$3" || { echo "  $1: expected $(printf %q "$2"), got $(printf %q "$(cat "$3"; printf x)")"; fails=$((fails+1)); }; }
card_is() {   # card_is LABEL TEXT: DEM-1's description as the server holds it, trailing newlines and all
  read_desc DEM-1; tail -n "+$TEXT_FROM_LINE" "$desc_file" >"$tmp/card.txt"; same_bytes "$1" "$2" "$tmp/card.txt"
}
card=$'A "quoted" and \'single\' line, $(touch '"$tmp"$'/pwned5) `id` \\n %s\r\nnext\n\n\n'
base_env; setmode ok; RUN_IN="$plain"; IN=""
printf '%s' "$card" >"$state/seed"
read_desc DEM-1; check "description, writes off" 0 "$rc"; is "description: no mutation" "$bmut" "$(nmut)"
rev="$(head -n 1 "$desc_file")"
[[ "$rev" =~ ^[0-9]+$ ]] || { echo "  description: the first line is not a revision: '$rev'"; fails=$((fails+1)); }
same_bytes "description: the revision line, then the text exactly" "$rev"$'\n'"$card" "$desc_file"
read_desc DEM-99; check "description, an unknown task" "$EXIT_FAILED" "$rc"
m description '../x'; check "description, a bad id" "$EXIT_USAGE" "$rc"; no_request "description, a bad id"
m description; check "description without an id" "$EXIT_USAGE" "$rc"; no_request "description without an id"
m description DEM-1 extra; check "description with a word too many" "$EXIT_USAGE" "$rc"; no_request "description with a word too many"

IN=$'New text\n'; m set-description DEM-1 "$rev"; check "set-description, writes off" "$EXIT_USAGE" "$rc"
contains "set-description, writes off: names the variable" "AGENT_KIT_LANIFY_WRITE" "$err"; no_request "set-description, writes off"

# the normal edit
write_env ok; new=$'Rewritten "spec" with \'quotes\', $(touch '"$tmp"$'/pwned6) `id` \\ %s\r\n\n- [ ] one\n\n\n'
rev="$(revision)"; IN="$new"; m set-description DEM-1 "$rev"; check "set-description" 0 "$rc"; one_mutation "set-description"
is "set-description: only the description is sent" '["description"]' "$(vars_of | jq -c '.input | keys')"
is "set-description: with the revision that was read" "$rev" "$(vars_of | jq -r '.revision')"
is "set-description prints nothing" "" "$out"
card_is "set-description: the card holds the text exactly" "$new"
is "set-description saves nothing" 0 "$(nsaved)"

# what description printed, fed back, changes nothing; the same text is no write, also with an old revision
read_desc DEM-1; now="$(head -n 1 "$desc_file")"
bmut="$(nmut)"; tail -n "+$TEXT_FROM_LINE" "$desc_file" | (cd "$RUN_IN" && env -i "${ENVV[@]}" bash "$adapter" set-description DEM-1 "$now"); check "round trip" 0 $?
is "round trip: no mutation" "$bmut" "$(nmut)"
IN="$new"; m set-description DEM-1 "$rev"; check "the same text, an old revision" 0 "$rc"; no_mutation "the same text"

# the card changed since it was read: nothing is written, and no fresh revision is taken
rev="$(revision)"; printf 'edited by someone else\n' >"$state/seed"
IN=$'Mine\n'; m set-description DEM-1 "$rev"; check "a changed revision" "$EXIT_FAILED" "$rc"; no_mutation "a changed revision"
contains "a changed revision: says to read again" "description DEM-1" "$err"
saved_is "a changed revision" "set-description DEM-1 $rev"; contains "a changed revision: the text is kept" "Mine" "$(cat "$(savedfile)")"
card_is "a changed revision: the other edit stays" $'edited by someone else\n'
rev="$(revision)"; IN=$'Mine\n'; m set-description DEM-1 "$((rev + 1))"; check "a revision the card never had" "$EXIT_FAILED" "$rc"; no_mutation "a revision the card never had"

# an edit between the adapter's read and its write: the server refuses the revision
write_env ok; rev="$(revision)"; setmode race; IN=$'Mine\n'; m set-description DEM-1 "$rev"; check "an edit during the write" "$EXIT_FAILED" "$rc"; one_mutation "an edit during the write: one try"
contains "an edit during the write: the code" "STALE_REVISION" "$err"; contains "an edit during the write: says to read again" "description DEM-1" "$err"
setmode ok; card_is "an edit during the write: the person's edit stays" "$STUB_HUMAN_EDIT"

write_env ok; rev="$(revision)"; setmode mangle; IN=$'Mine\n'; m set-description DEM-1 "$rev"; check "the text read back differs" "$EXIT_FAILED" "$rc"
contains "the text read back differs: says so" "read back" "$err"; saved_is "the text read back differs" "set-description DEM-1 $rev"

write_env ok; rev="$(revision)"
for empty in "" $'\n' $'  \n\t\n'; do
  IN="$empty"; m set-description DEM-1 "$rev"; check "empty stdin $(printf %q "$empty")" "$EXIT_USAGE" "$rc"; no_request "empty stdin"
done
for bytes in 'caf\351 end' 'a\000b'; do   # not UTF-8, and a NUL byte
  bmut="$(nmut)"; before="$(nreq)"
  printf '%b' "$bytes" | (cd "$RUN_IN" && env -i "${ENVV[@]}" bash "$adapter" set-description DEM-1 "$rev" 2>"$tmp/err")
  check "stdin that is not text ($bytes)" "$EXIT_USAGE" $?; no_request "stdin that is not text"
done
IN="text"
for bad in "${BAD_REVISIONS[@]}"; do
  m set-description DEM-1 "$bad"; check "a bad revision '$bad'" "$EXIT_USAGE" "$rc"; no_request "a bad revision '$bad'"
done
m set-description DEM-1; check "no revision" "$EXIT_USAGE" "$rc"; no_request "no revision"
m set-description DEM-1 "$rev" extra; check "a word too many" "$EXIT_USAGE" "$rc"; no_request "a word too many"
m set-description '../x' "$rev"; check "set-description, a bad id" "$EXIT_USAGE" "$rc"; no_request "set-description, a bad id"
m set-description DEM-99 0; check "set-description, an unknown task" "$EXIT_FAILED" "$rc"; no_mutation "set-description, an unknown task"
[ ! -e "$tmp/pwned5" ] && [ ! -e "$tmp/pwned6" ] || { echo "  a description was run by a shell"; fails=$((fails+1)); }
base_env; setmode ok; RUN_IN="$plain"; IN=""

# --- the token never shows ---------------------------------------------------------------------------------------------------------------
lacks "no token in any output" "$token" "$(cat "$all")"
lacks "no wrong token in any output" "$wrongtoken" "$(cat "$all")"
lacks "no token on any curl command line" "$token" "$(tr '\037' ' ' <"$tmp/curl-argv.log")"
grep -qF -- '--config' "$tmp/curl-argv.log" || { echo "  the token does not go to curl through a config on stdin"; fails=$((fails+1)); }
for bad in -v --verbose --trace --trace-ascii -i --include -D --dump-header --retry --retry-all-errors --retry-connrefused; do
  ! tr '\037' '\n' <"$tmp/curl-argv.log" | grep -qxF -- "$bad" || { echo "  curl was given $bad"; fails=$((fails+1)); }
done
[ ! -e "$tmp/security.log" ] || { echo "  the adapter called the Keychain: $(cat "$tmp/security.log")"; fails=$((fails+1)); }
[ -z "$(ls -A "$tmpd")" ] || { echo "  the adapter left temporary files in TMPDIR: $(ls "$tmpd")"; fails=$((fails+1)); }
[ "$fails" -eq 0 ] || exit 1   # not exit $fails: a count of 256 would read as 0
exit 0
