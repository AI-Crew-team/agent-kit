#!/usr/bin/env bash
# trackers/lanify.sh: tracker adapter for a Lanify server over its GraphQL API, with `curl` and `jq`.
# `kit-bin/host/lanify` runs it with the token from your secret store, and a project keeps `lanify-tracker.sh` as
# scripts/tracker.sh, which calls that. It also works on its own, copied into a project or run from here, with LANIFY_TOKEN in
# the environment. The contract it follows is `project-adapter.md`. It installs nothing: it needs `curl` and `jq`, and a write
# that carries text needs the kit's `bin/checks/scan-text` (with gitleaks) beside it.
#
# API: Lanify GraphQL, POST <address>/graphql. The agent token identifies the workspace through `agentViewer`. Every value
# (title, description, ids, size, label ids, parent id) travels in GraphQL `variables`, never in the query text.
#
# Environment
#   LANIFY_TOKEN                the agent token. Provide it through the environment from your secret store. The adapter never
#                               reads that store, never prints the token, never puts it on a command line and never writes it
#                               to a file: it goes to curl as an `Authorization: Bearer` header in a curl config read from stdin.
#   AGENT_KIT_LANIFY_URL        the server address (HTTPS, or plain HTTP on loopback only), else the `url=` line of the
#                               machine-local file below.
#   AGENT_KIT_LANIFY_PROJECT    the project key, else `tracker.project` in the agent-kit.json of the repo you run it in (found as
#                               `project-adapter.md` says; AGENT_KIT_PROJECT names another file). An agent-kit.json with no
#                               key is refused. Only where there is no agent-kit.json does the `project=` line of the file count.
#   AGENT_KIT_LANIFY_WORKSPACE  optional workspace slug check, else the `workspace=` line of the file. When set, the adapter
#                               verifies that `agentViewer.workspace.slug` matches it.
#   AGENT_KIT_LANIFY_CONFIG     the machine-local file, default $HOME/.config/agent-kit/lanify. Lines are `key=value`; `#`
#                               starts a comment. The file holds connection settings only, never a token.
#   AGENT_KIT_LANIFY_WRITE      writes are off unless this is exactly `1`.
#
# Commands (N is a Lanify identifier such as LAN-12; letters, digits, `.`, `_` and `-`, not starting with `.`)
#   new [SIZE]        read the item from stdin (first line the title, the rest the description) and create a task in the first
#                     lane whose status is BACKLOG. SIZE is XS S M L XL. Prints the new identifier.
#   show N            print the title on the first line, then the identifier, the lane name, the size, `author: unknown`,
#                     `written-by: unknown`, a blank line and the description. Lanify's API, as this adapter reads it, names no
#                     author and no editor, so no task is shown to be the owner's.
#   size N            print the size, or exit 1 printing nothing when the task has none.
#   create-slice N    read a slice from stdin and create a subtask under N in the backlog lane (`parentId`), whose description
#                     starts "Slice of N.". Prints the new identifier.
#   create-slice N item  the same for a child item of an XL: a top-level task (no `parentId`, so it can have its own subtasks)
#                     whose description starts "Parent: N.". Prints the new identifier.
#   children N        one line per subtask of N, by number: `<identifier>\t<open|closed>\t<blockers>\t<title>`. `closed` is a
#                     done or archived task. The blockers are the tasks of a BLOCKS relation that points at the subtask, else
#                     the ids of its `After:` line, or `-`. It reads each subtask once.
#   file-bug SEV      SEV is `Bug` or `Critical`. Create a task in the backlog lane with the project's label of that name.
#                     The label must exist already (exit 1 when it is missing).
#   statuses          print the lane names, one per line, in lane order.
#   move N STATUS [--close]
#                     move the task to the end of the lane named STATUS (`moveTasks`). An unknown name exits 2 and lists the
#                     known ones. `--close` is accepted and changes nothing: a task is closed by being in a DONE lane.
#   search TEXT       print `<identifier> <title>` for each open (not done) task in the project whose title or description
#                     holds TEXT (not case sensitive).
#   set-spec-link N URL
#                     make the kit's `Spec: ` line in the description read `Spec: URL`, adding it after a blank line when
#                     absent. Only that line changes. The kit's line holds nothing but a link to a `spec.md` under
#                     docs/features/ at a full commit; any other `Spec: ` line is a person's and stays, as does one in a fenced
#                     code block. Two of the kit's, or an unclosed fence with none, are refused. No write when it already matches. Sent with the revision read, then read back.
#   check-spec-link N URL
#                     exit 0 when the description holds exactly that one line, else 1. Writes nothing.
#   description N     print the task's revision on the first line, then the description exactly as Lanify holds it, with no
#                     newline added. Writes nothing.
#   set-description N REVISION
#                     replace the description with stdin, byte for byte; only the description is sent. REVISION is the one
#                     `description N` printed: when the task has another by now, nothing is written (exit 1), and the caller reads
#                     again and redoes the edit. The adapter never takes a newer revision itself. No write when the text is
#                     already the same. A blank stdin, or one that is not UTF-8 text, is refused (exit 2). Sent, then read back. The `Spec: ` line is part of the
#                     description: keep it in the new text.
#                       scripts/tracker.sh description DEM-7 >card.md    # line 1: the revision, say 4
#                       tail -n +2 card.md >new.md                       # edit new.md
#                       AGENT_KIT_LANIFY_WRITE=1 scripts/tracker.sh set-description DEM-7 4 <new.md
#   workspace         print the workspace's slug, its name and what the token may do (READ or READ_WRITE), one per line. It and
#                     `check-server` need no project; `kit-bin/host/lanify-setup` checks a connection with it.
#   check-server      exit 0 when this computer's connection is the server agent-kit.json names in tracker.server, or it names
#                     none; else exit 2. Needs no token and sends no request. `kit-bin/host/lanify` runs it before it reads the token.
#   There is no `moments` command: the moments live in agent-kit.json's tracker.moments.
#
# tracker.server, the server a repo's task numbers belong to
#   Optional in agent-kit.json: the Lanify address, such as "https://api.lanify.app". Two servers can have a project with the same
#   key, so the same number is another task on each. When the connection names another scheme, host or port, every command
#   but `workspace`, which names no task, exits 2 before any request, reads too. The value is only compared with the connection and
#   never used as the address: a repo cannot say where the token goes. No key: no check.
#
# The scan before a write
#   Every text a write would send goes through `bin/checks/scan-text` first: secrets, and the owner's private phrases on a
#   machine that has the list file (its header). The adapter's own token counts as a secret. It sits in the one function that
#   sends a request, and takes every text value of a mutation except the ids and the size, so a new command is scanned too.
#   A hit, or a scan that cannot run, exits 2: nothing is sent, nothing is saved, and the message names the text, the line and
#   the kind, never the match. The line counts in the text as Lanify would get it (a slice's description starts with its
#   "Slice of N." line and a blank one). There is no switch: change the text. Reads and `move` carry no text and are not
#   scanned. A copy of this file without the kit beside it sends no text: use `lanify-tracker.sh`.
#
# Exit codes
#   0  done.
#   1  `size`: no size (nothing printed). A task, label, workspace or project that does not exist. A request that failed: an
#      HTTP status of 400 or more, a GraphQL `errors` array, an unreadable answer or a curl failure (a message is shown, never
#      the token; the codes in `extensions.code` are shown). No LANIFY_TOKEN.
#   2  it could not decide: writes disabled, no command or an unknown one, an id, status, severity, size or text that does not
#      fit, an empty title, a bad or missing address or project. These are refused before any request. A text the scan refused,
#      or could not scan: no mutation is sent.
#
# A write that failed
#   A write (new, create-slice, file-bug, move, set-spec-link, set-description) that exits 1 is saved as one file in ~/.local/state/agent-kit/lanify/failed/: its
#   command, project, folder, whether it was sent, the error, and its stdin. The error message names the file. Nothing reads
#   these files or sends them again: check the task in Lanify first, since a request with no answer may have been applied. A
#   call that exits 2 was refused, not failed, and is not saved.
#
# Never
#   Deletes or archives anything. Creates labels, lanes or projects. Edits a title. Changes a description except by
#   `set-spec-link` (its `Spec: ` line) and `set-description` (the whole text, at the revision read). Retries a mutation.
#   Prints, logs or stores the token. Sends anything to curl with -v, --trace, -i or -D.
set +x
set -eu
unset CDPATH   # a set CDPATH makes `cd` print and can pick another folder
# An exported GIT_* variable makes git look elsewhere than this repo, so agent-kit.json is missed.
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_COMMON_DIR
auth_token="${LANIFY_TOKEN:-}"
unset LANIFY_TOKEN   # no child process gets it

readonly EXIT_FAILED=1
readonly EXIT_USAGE=2
readonly SLICE_MAX_ARGS=2
readonly MOVE_MAX_ARGS=3
readonly CONNECT_TIMEOUT=10
readonly REQUEST_TIMEOUT=60
readonly NEED_CURL="curl"
readonly NEED_JQ="jq"
readonly SIZES="XS S M L XL"
readonly METHOD_POST="POST"
readonly BODY_FILE="body.json"
readonly RESP_FILE="resp.json"
readonly INPUT_FILE="description.md"
readonly WORK_TEMPLATE="tracker-lanify.XXXXXX"
readonly DEFAULT_TMPDIR="/tmp"
readonly DEFAULT_CONFIG_REL=".config/agent-kit/lanify"
readonly ID_PATTERN='^[A-Za-z0-9._-]+$'
readonly SLICE_KIND_ITEM="item"
readonly FLAG_CLOSE="--close"
readonly SEVERITY_BUG="Bug"
readonly SEVERITY_CRITICAL="Critical"
readonly STATUS_BACKLOG="BACKLOG"
readonly CMD_NEW="new"
readonly CMD_SHOW="show"
readonly CMD_SIZE="size"
readonly CMD_CREATE_SLICE="create-slice"
readonly CMD_FILE_BUG="file-bug"
readonly CMD_CHILDREN="children"
readonly CMD_MOVE="move"
readonly CMD_STATUSES="statuses"
readonly CMD_SEARCH="search"
readonly CMD_WORKSPACE="workspace"
readonly CMD_SET_SPEC_LINK="set-spec-link"
readonly CMD_CHECK_SPEC_LINK="check-spec-link"
readonly SPEC_ARGS=2
readonly CMD_DESCRIPTION="description"
readonly CMD_SET_DESCRIPTION="set-description"
readonly CMD_CHECK_SERVER="check-server"
readonly SERVER_KEY="tracker.server"
readonly SERVER_SET="="   # before a value jq prints, so that an empty string is not read as no key
readonly SERVER_NOT_TEXT="?"
readonly SET_DESCRIPTION_ARGS=2
readonly REVISION_PATTERN='^[0-9]+$'
readonly CODE_STALE="STALE_REVISION"
readonly CODE_FORBIDDEN="FORBIDDEN"
readonly SPEC_LINE_PREFIX="Spec: "
readonly SPEC_URL_PATTERN='^https://[^[:space:][:cntrl:]]+$'
# What the kit itself writes: a spec under docs/features/ at one commit. Any other `Spec: ` line is a person's and stays.
readonly SPEC_KIT_URL='https://[A-Za-z0-9.-]+(:[0-9]+)?(/[^/?#\\\s]+)+/blob/([0-9a-f]{40}|[0-9a-f]{64})/docs/features/[^?#\\\s]+/spec[.]md'
readonly SPEC_SAME="same"
readonly SPEC_CHANGED="changed"
readonly SPEC_AMBIGUOUS="ambiguous"
# A description in, {state, hits, text} out. A fenced line is not the kit's line; every byte but that line stays.
readonly SPEC_JQ='
  (.description // "") as $d
  | ($prefix + $url) as $want
  | ($d | split("\n")) as $lines
  | (reduce range(0; $lines | length) as $i ({fence: null, hits: []};
      ($lines[$i] | rtrimstr("\r")) as $t
      | (($t | capture("^ {0,3}(?<m>`{3,}|~{3,})(?<rest>.*)$")) // null) as $f
      | if .fence == null then
          if $f != null and (($f.m | startswith("~")) or ($f.rest | contains("`") | not)) then .fence = $f.m
          elif $t == $want or (($t | startswith($prefix)) and ($t[($prefix | length):] | test("^[ \\t]*" + $kit + "[ \\t]*$"))) then .hits += [$i]
          else . end
        elif $f != null and ($f.m[0:1] == .fence[0:1]) and ($f.m | length) >= (.fence | length) and ($f.rest | test("^\\s*$")) then .fence = null
        else . end)) as $scan
  | if ($scan.hits | length) > 1 or (($scan.hits | length) == 0 and $scan.fence != null) then {state: $ambiguous}
    elif ($scan.hits | length) == 1 then
      $scan.hits[0] as $i
      | (if ($lines[$i] | endswith("\r")) then "\r" else "" end) as $cr
      | if ($lines[$i] | rtrimstr("\r")) == $want then {state: $same, text: $d}
        else {state: $changed, text: ($lines | .[$i] = $want + $cr | join("\n"))} end
    else
      (if ($d | contains("\r\n")) then "\r\n" else "\n" end) as $nl
      | {state: $changed, text: (
          if $d == "" then $want
          elif ($d | endswith("\n") | not) then $d + $nl + $nl + $want
          elif ($d | test("(\\A|\n)\r?\n\\z")) then $d + $want + $nl
          else $d + $nl + $want + $nl end)}
    end'
readonly KEY_URL="url"
readonly KEY_WORKSPACE="workspace"
readonly KEY_PROJECT="project"
readonly ADAPTER_NAME="agent-kit.json"
readonly SCANNER_REL="../../../bin/checks/scan-text"
readonly SCAN_HIT=1
readonly SCAN_PREFIX="scan-"
# the variables of a mutation that are not text a person wrote; every other string in them is scanned
readonly UNSCANNED_KEYS='["ids","id","laneId","projectId","parentId","labelIds","size"]'
readonly PRIVATE_DIR="private"
readonly FAILED_DIR_REL=".local/state/agent-kit/lanify/failed"
readonly FAILED_UMASK=077
readonly FILE_STAMP="+%Y%m%dT%H%M%SZ"
readonly LINE_STAMP="+%Y-%m-%dT%H:%M:%SZ"
readonly DIED_MARK="died"
readonly NOT_SENT="not sent"
readonly SENT_UNKNOWN="unknown (it was sent and may have been applied: check Lanify before you do it again)"
readonly SENT_REFUSED="Lanify answered with an error (check Lanify before you do it again)"
readonly ERROR_CODE='\A[A-Za-z][A-Za-z0-9_]{0,63}\z'
readonly IPV4_OCTET='(0|[1-9][0-9]?|1[0-9]{2}|2[0-4][0-9]|25[0-5])'
readonly LANIFY_LOOPBACK_URL="^http://(localhost|127\.$IPV4_OCTET\.$IPV4_OCTET\.$IPV4_OCTET|\[::1\])(:[0-9]+)?(/|\$)"
readonly HTTPS_DNS_LABEL='[a-zA-Z0-9]([a-zA-Z0-9-]*[a-zA-Z0-9])?'
readonly HTTPS_HOST="($HTTPS_DNS_LABEL(\.$HTTPS_DNS_LABEL)*\.?|\[[0-9a-fA-F:.]+\])"
readonly LANIFY_HTTPS_URL="^https://$HTTPS_HOST(:[0-9]+)?(/[^?#]*)?\$"
readonly SERVER_VALUE="^https?://$HTTPS_HOST(:[0-9]+)?(/[^?#[:space:][:cntrl:]]*)?\$"

readonly Q_PROJECT='query AgentProject { agentViewer { workspace { id slug projects { id key lanes { id name status position } labels { id name } } } } }'
readonly Q_WORKSPACE='query AgentWorkspace { agentViewer { connection { access } workspace { slug name } } }'
readonly Q_TASK='query TaskByIdentifier($projectId: ID!, $identifier: String!) { taskByIdentifier(projectId: $projectId, identifier: $identifier) { task { id identifier title description revision size lane { id name status } } } }'
readonly Q_SUBTASKS='query TaskSubtasks($projectId: ID!, $identifier: String!) { taskByIdentifier(projectId: $projectId, identifier: $identifier) { task { id } subtasks { identifier title description done archivedAt } } }'
readonly Q_RELATIONS='query TaskRelations($projectId: ID!, $identifier: String!) { taskByIdentifier(projectId: $projectId, identifier: $identifier) { task { id } relations { kind outgoing other { identifier } } } }'
# A subtask and its relations in, its line out. The `After:` line counts only where no blocking link does.
readonly CHILD_JQ='
  def unbracket: until(test("\\([^()]*\\)") | not; gsub("\\([^()]*\\)"; ""));
  def after: [(.description // "" | split("\n")[]) | select(startswith("After:"))][0] // ""
    | ltrimstr("After:") | unbracket
    | [splits(",|&|\\sand\\s") | capture("^\\s*#?(?<id>[A-Za-z0-9._-]*[0-9][A-Za-z0-9._-]*)") | .id | sub("[._-]+$"; "")];
  ([$relations[] | select(.kind == "BLOCKS" and (.outgoing | not)) | .other.identifier]) as $links
  | (if ($links | length) > 0 then $links else after end) as $by
  | "\(.identifier)\t\(if .done or .archivedAt != null then "closed" else "open" end)\t\($by | if length == 0 then "-" else join(",") end)\t\(.title | gsub("[\\p{Cc}]+"; " "))"'
readonly Q_SEARCH='query ProjectTasks($projectId: ID!) { tasks(projectId: $projectId) { identifier title description done } }'
readonly M_CREATE='mutation CreateTask($input: NewTaskInput!) { createTask(input: $input) { id identifier } }'
readonly M_MOVE='mutation MoveTasks($ids: [ID!]!, $laneId: ID!) { moveTasks(ids: $ids, laneId: $laneId) { id identifier } }'
readonly M_UPDATE='mutation UpdateTask($id: ID!, $revision: Int!, $input: TaskPatchInput!) { updateTask(id: $id, revision: $revision, input: $input) { id identifier revision description } }'

WORK=""        # the temporary folder
here="$(cd "$(dirname "$0")" && pwd -P)"
readonly SCANNER="$here/$SCANNER_REL"
WRITE_CMD=""   # set once a write command passed its argument checks: from then on a failure is saved
RAW_INPUT=""   # a write's stdin, as given
PKEY=""
OUTCOME="$NOT_SENT"
ARGS=("$@")
SPEC_URL=""        # the URL being written by set-spec-link
TASK_REVISION=0    # the revision guard for UpdateTask, set by load_task
READ_AGAIN=""      # what a refused set-description tells the caller to do

# save_failed MESSAGE: keeps the write that failed; sets NOTE to what the message says about it
save_failed() {
  local dir="$HOME/$FAILED_DIR_REL" file content
  content="$(
    printf 'saved: %s\ncommand:' "$(date -u "$LINE_STAMP")"; printf ' %q' "${ARGS[@]}"
    printf '\nproject: %s\nfolder: %s\noutcome: %s\nerror: %s\n\n%s\nx' "${PKEY:-unknown}" "$PWD" "$OUTCOME" "$1" "$RAW_INPUT"
  )"
  content="${content%x}"
  [ -z "$auth_token" ] || content="${content//"$auth_token"/[redacted]}"
  if file="$(umask "$FAILED_UMASK"; mkdir -p "$dir" 2>/dev/null && mktemp "$dir/$(date -u "$FILE_STAMP")-$WRITE_CMD.XXXXXX" 2>/dev/null)" \
    && printf '%s' "$content" >"$file"; then
    NOTE=". The write is saved in $file; nothing sends it again"
  else
    NOTE=". The write could not be saved in $dir: keep its text"
  fi
}

# what a failed set-spec-link adds to its message, else nothing
pending_note() {
  [ "$WRITE_CMD" != "$CMD_SET_SPEC_LINK" ] || printf '. Publication is pending: check %s' "$SPEC_URL"
}

die() {
  local code="${2:-$EXIT_USAGE}"
  NOTE=""
  if [ -n "$WRITE_CMD" ] && [ "$code" -eq "$EXIT_FAILED" ]; then save_failed "$1"; fi
  [ -z "$WORK" ] || : >"$WORK/$DIED_MARK"   # a die inside $(...) ends only that subshell: the mark tells finish it was reported
  local pending=""
  [ "$code" -ne "$EXIT_FAILED" ] || pending="$(pending_note)"
  echo "tracker lanify.sh: $1$NOTE$pending" >&2
  exit "$code"
}

finish() {   # the EXIT trap: a write that ended on an error nobody reported, such as an answer jq cannot read, is a failed write too
  local rc=$?
  trap - EXIT
  if [ "$rc" -ne 0 ] && [ -n "$WRITE_CMD" ] && [ -n "$WORK" ] && [ ! -e "$WORK/$DIED_MARK" ]; then
    rc="$EXIT_FAILED"
    save_failed "unreadable answer"
    echo "tracker lanify.sh: Lanify gave an answer this adapter cannot read$NOTE$(pending_note)" >&2
  fi
  [ -z "$WORK" ] || rm -rf "$WORK"
  exit "$rc"
}
trap finish EXIT

usage() {
  echo "usage: lanify.sh new [SIZE] | show N | size N | create-slice N [item] | children N | file-bug Bug|Critical | move N STATUS [--close] | statuses | search TEXT | set-spec-link N URL | check-spec-link N URL | description N | set-description N REVISION | check-server | workspace" >&2
  exit "$EXIT_USAGE"
}

need_tools() {
  command -v "$NEED_CURL" >/dev/null 2>&1 || die "curl is not installed"
  command -v "$NEED_JQ" >/dev/null 2>&1 || die "jq is not installed"
}

cfg_value() {   # cfg_value KEY: the first non-empty `KEY=value` line of the machine-local file, else nothing
  local file="${AGENT_KIT_LANIFY_CONFIG:-$HOME/$DEFAULT_CONFIG_REL}" line val
  [ -f "$file" ] || return 0
  while IFS= read -r line || [ -n "$line" ]; do
    case "$line" in "$1="*) val="${line#"$1"=}"; val="${val%$'\r'}"; if [ -n "$val" ]; then printf '%s\n' "$val"; return 0; fi ;; esac
  done <"$file"
}

project_file() {   # the project's agent-kit.json, or nothing; the order of project-adapter.md, "Where the file is found"
  local top common
  if [ -n "${AGENT_KIT_PROJECT:-}" ] && [ -f "$AGENT_KIT_PROJECT" ]; then printf '%s\n' "$AGENT_KIT_PROJECT"; return 0; fi
  top="$(git rev-parse --show-toplevel 2>/dev/null)" || top="$PWD"
  if [ -f "$top/$ADAPTER_NAME" ]; then printf '%s\n' "$top/$ADAPTER_NAME"; return 0; fi
  common="$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null)" || return 0
  common="$(dirname "$common")/$PRIVATE_DIR/$ADAPTER_NAME"
  if [ -f "$common" ]; then printf '%s\n' "$common"; fi
}

need_project() {   # sets PKEY
  local file
  PKEY="${AGENT_KIT_LANIFY_PROJECT:-}"
  [ -z "$PKEY" ] || return 0
  file="$(project_file)"
  if [ -n "$file" ]; then
    PKEY="$(jq -r '.tracker?.project? | strings' "$file" 2>/dev/null)" || die "$file is not readable JSON"
    [ -n "$PKEY" ] || die "$file has no tracker.project: add this repo's Lanify project key there (or set AGENT_KIT_LANIFY_PROJECT). The machine-local file's project= line does not count in a repo with an $ADAPTER_NAME"
  else
    PKEY="$(cfg_value "$KEY_PROJECT")"
    [ -n "$PKEY" ] || die "AGENT_KIT_LANIFY_PROJECT is not set, there is no $ADAPTER_NAME here and the machine-local file has no project= line"
  fi
}

origin_of() {   # origin_of URL: its scheme, host and port in lower case
  local rest="${1#*://}"
  printf '%s://%s\n' "${1%%://*}" "${rest%%[/?#]*}" | LC_ALL=C tr '[:upper:]' '[:lower:]'
}

resolve_url() {   # sets URL, the connection's address, or nothing
  URL="${AGENT_KIT_LANIFY_URL:-$(cfg_value "$KEY_URL")}"
  URL="${URL%/}"
}

# valid_url: the connection's address is one the token may go to. Requires resolve_url. It prints nothing of the address.
valid_url() {
  case "$URL" in
    *[[:space:][:cntrl:]]*) die "AGENT_KIT_LANIFY_URL has whitespace or a control character" ;;
  esac
  if [[ "$URL" == https://* ]]; then
    [[ "$URL" =~ $LANIFY_HTTPS_URL ]] || die "AGENT_KIT_LANIFY_URL must be an HTTPS server URL with a host and optional port and path"
  elif [[ ! "$URL" =~ $LANIFY_LOOPBACK_URL ]]; then
    die "AGENT_KIT_LANIFY_URL must use HTTPS except on loopback"
  fi
}

# check_server: refuses when agent-kit.json names another server than the connection's. Requires resolve_url.
check_server() {
  local file want
  file="$(project_file)"
  [ -n "$file" ] || return 0
  want="$(jq -r --arg set "$SERVER_SET" --arg other "$SERVER_NOT_TEXT" \
    '.tracker?.server? | if . == null then empty else $set + (if type == "string" then . else $other end) end' "$file" 2>/dev/null)" \
    || die "$file is not readable JSON"
  [ -n "$want" ] || return 0
  want="${want#"$SERVER_SET"}"
  [[ "$want" =~ $SERVER_VALUE ]] || die "$SERVER_KEY in $file is not an http(s) address, such as https://api.lanify.app"
  [ -n "$URL" ] || die "$SERVER_KEY in $file names $(origin_of "$want"), and this computer has no connection: run kit-bin/host/lanify-setup"
  valid_url   # before it is named: an address with a password or a control character is refused without printing it
  [ "$(origin_of "$want")" != "$(origin_of "$URL")" ] || return 0
  die "this repo's task numbers belong to $(origin_of "$want") ($SERVER_KEY in $file), and this computer is connected to $(origin_of "$URL"): nothing was read or written. Connect this computer to $(origin_of "$want"): run the connect command from that Lanify, or kit-bin/host/lanify-setup (without the connector, url= in $HOME/$DEFAULT_CONFIG_REL or AGENT_KIT_LANIFY_URL)"
}

need_settings() {
  resolve_url
  [ "$cmd" = "$CMD_WORKSPACE" ] || check_server
  [ -n "$auth_token" ] || die "LANIFY_TOKEN is not set: provide the agent token through your secret store" "$EXIT_FAILED"
  case "$auth_token" in *[[:cntrl:]]*) die "LANIFY_TOKEN has a control character" ;; esac
  [ -n "$URL" ] || die "AGENT_KIT_LANIFY_URL is not set and the machine-local file has no url= line"
  valid_url
  # The Lanify connector stores its token as `<token> <server>`: it goes to that server only.
  case "$auth_token" in
    *' '*)
      [ "$(origin_of "${auth_token#* }")" = "$(origin_of "$URL")" ] || die "the token is for another server than $URL: run the connect command from Lanify again"
      auth_token="${auth_token%% *}" ;;
  esac
  [ "$cmd" = "$CMD_WORKSPACE" ] || need_project
  SLUG="${AGENT_KIT_LANIFY_WORKSPACE:-$(cfg_value "$KEY_WORKSPACE")}"
}

valid_id() {
  case "${1:-}" in '' | .* | *..*) die "bad id '${1:-}'" ;; esac
  [[ "$1" =~ $ID_PATTERN ]] || die "bad id '$1'"
}

read_item() {   # read_item: stdin into RAW_INPUT, TITLE and BODY
  local input
  input="$(cat; printf x)"; input="${input%x}"; RAW_INPUT="$input"
  TITLE="${input%%$'\n'*}"
  TITLE="${TITLE%$'\r'}"
  case "$input" in
    *$'\n'*) BODY="${input#*$'\n'}" ;;
    *) BODY="" ;;
  esac
  while [ "${BODY#$'\n'}" != "$BODY" ]; do BODY="${BODY#$'\n'}"; done
  [ -n "${TITLE//[[:space:]]/}" ] || die "the title (the first line of stdin) is empty"
}

ensure_work() {   # made in the main shell: a folder made inside $(...) would not be removed
  [ -n "$WORK" ] || WORK="$(mktemp -d "${TMPDIR:-$DEFAULT_TMPDIR}/$WORK_TEMPLATE")" || die "could not make a temporary folder" "$EXIT_FAILED"
}

request_failure() {
  local message="$1" op="$2"
  case "$op" in CreateTask | MoveTasks | UpdateTask) message="$message. The write was not retried and may have been applied" ;; esac
  die "$message" "$EXIT_FAILED"
}

# error_codes: the GraphQL error codes in $RESP, as " (CODE, CODE)", or nothing. Only a plain code is shown, never the server's text.
error_codes() {
  local codes
  codes="$(jq -r --arg re "$ERROR_CODE" '[.errors[]?.extensions?.code? | strings | select(test($re))] | unique | join(", ")' "$RESP" 2>/dev/null)" || return 0
  case "$codes" in '' | *"$auth_token"*) return 0 ;; esac
  printf ' (%s)' "$codes"
}

# scan_outgoing VARIABLES-JSON: every text in a mutation's variables, before it is sent. Exits 2 on a hit or when it cannot scan.
scan_outgoing() {
  local vars="$1" paths path name value before found="" code=0 count=0
  local -a pairs=()
  paths="$(jq -c --argjson skip "$UNSCANNED_KEYS" 'paths(type == "string" and . != "") as $p
    | select(($p | map(strings) | last) as $key | $skip | index($key) | not) | $p' <<<"$vars")" \
    || die "not sent: the text could not be scanned (its fields could not be listed)"
  [ -n "$paths" ] || return 0
  while IFS= read -r path; do
    name="$(jq -rn --argjson p "$path" '$p | map(strings) | last')"
    count=$((count + 1))
    jq -j --argjson p "$path" 'getpath($p)' <<<"$vars" >"$WORK/$SCAN_PREFIX$count" \
      || die "not sent: the text could not be scanned (the $name could not be read)"
    pairs+=("$name" "$WORK/$SCAN_PREFIX$count")
    value="$(cat "$WORK/$SCAN_PREFIX$count")"
    if [[ "$value" == *"$auth_token"* ]]; then
      before="${value%%"$auth_token"*}"; before="${before//[!$'\n']/}"
      found="$found$name, line $((${#before} + 1)): secret"$'\n'
    fi
  done <<<"$paths"
  [ -x "$SCANNER" ] || die "not sent: the text could not be scanned: there is no scan-text beside this adapter. In a project, use the kit's lanify-tracker.sh as scripts/tracker.sh"
  value="$("$SCANNER" "${pairs[@]}" 2>"$WORK/$SCAN_PREFIX$BODY_FILE")" || code=$?
  case "$code" in
    0) [ -n "$found" ] || return 0 ;;
    "$SCAN_HIT") found="$found$value" ;;
    *) die "not sent: the text could not be scanned: $(cat "$WORK/$SCAN_PREFIX$BODY_FILE")" ;;
  esac
  die "not sent, the text holds what must not be posted. Change it and run the command again:"$'\n'"${found%$'\n'}"
}

# gql NAME QUERY VARIABLES-JSON: one request. The answer is the file $RESP. Exits 1 on a failure.
gql() {
  local op="$1" query="$2" vars="$3" body raw code curl_status=0 escaped
  local -a transport=(--proto '=https')
  ensure_work
  body="$WORK/$BODY_FILE"; RESP="$WORK/$RESP_FILE"
  # whatever does not open as a query is taken for a write
  case "$query" in "query "*) ;; *) scan_outgoing "$vars" ;; esac
  jq -n --arg n "$op" --arg q "$query" --argjson v "$vars" '{operationName: $n, query: $q, variables: $v}' >"$body"
  if [[ "$URL" =~ $LANIFY_LOOPBACK_URL ]]; then
    transport=(--proto '=http' --noproxy '*')
  fi
  case "$op" in CreateTask | MoveTasks | UpdateTask) OUTCOME="$SENT_UNKNOWN" ;; esac
  escaped="${auth_token//\\/\\\\}"; escaped="${escaped//\"/\\\"}"
  # Disable user curl settings so they cannot enable retries, redirects or traces.
  raw="$(printf 'header = "Authorization: Bearer %s"\n' "$escaped" \
    | curl -q --config - --globoff "${transport[@]}" --http1.1 -s --connect-timeout "$CONNECT_TIMEOUT" -m "$REQUEST_TIMEOUT" \
        -X "$METHOD_POST" -H 'Content-Type: application/json' --data-binary "@$body" \
        -w $'\n%{http_code}' -- "$URL/graphql" 2>/dev/null)" || curl_status=$?
  [ "$curl_status" -eq 0 ] || request_failure "curl failed (exit $curl_status) calling Lanify" "$op"
  code="${raw##*$'\n'}"
  raw="${raw%$'\n'*}"
  printf '%s\n' "${raw//"$auth_token"/[redacted]}" >"$RESP"
  case "$code" in
    2??) ;;
    *) request_failure "Lanify answered HTTP $code$(error_codes)" "$op" ;;
  esac
  jq -e -s 'length == 1 and (.[0] | type == "object")' "$RESP" >/dev/null 2>&1 || request_failure "Lanify returned invalid JSON" "$op"
  if jq -e '(.errors // []) | length > 0' "$RESP" >/dev/null 2>&1; then
    case "$op" in
      CreateTask | MoveTasks | UpdateTask) OUTCOME="$SENT_REFUSED"
        if [ "$WRITE_CMD" = "$CMD_SET_DESCRIPTION" ]; then
          case "$(error_codes)" in *"$CODE_STALE"*) die "nothing written, the card changed during the write$(error_codes). $READ_AGAIN" "$EXIT_FAILED" ;; esac
        fi
        case "$(error_codes)" in *"$CODE_FORBIDDEN"*) die "Lanify refused the write$(error_codes): this token may only read here. In Lanify, open Agents, your agent, and give it read and write access" "$EXIT_FAILED" ;; esac
        die "Lanify returned GraphQL errors$(error_codes). The write was not retried" "$EXIT_FAILED" ;;
      *) die "Lanify returned GraphQL errors$(error_codes)" "$EXIT_FAILED" ;;
    esac
  fi
}

# load_project: the project PKEY of the token's workspace, as JSON in $PROJECT
load_project() {
  local ws_slug
  gql AgentProject "$Q_PROJECT" '{}'
  ws_slug="$(jq -r '.data.agentViewer.workspace.slug // empty' "$RESP")"
  [ -n "$ws_slug" ] || die "Lanify did not return a workspace for this token" "$EXIT_FAILED"
  if [ -n "$SLUG" ] && [ "$ws_slug" != "$SLUG" ]; then
    die "token belongs to workspace '$ws_slug', expected '$SLUG'" "$EXIT_FAILED"
  fi
  PROJECT="$(jq -c --arg k "$PKEY" '[.data.agentViewer.workspace.projects[]? | select(.key == $k)][0] // empty' "$RESP")"
  [ -n "$PROJECT" ] || die "no project with the key '$PKEY' in workspace '$ws_slug'" "$EXIT_FAILED"
  PROJECT_ID="$(jq -r '.id' <<<"$PROJECT")"
}

# load_task N: the task as JSON in $TASK (requires load_project first)
load_task() {
  gql TaskByIdentifier "$Q_TASK" "$(jq -n --arg p "$PROJECT_ID" --arg i "$1" '{projectId: $p, identifier: $i}')"
  TASK="$(jq -c '.data.taskByIdentifier.task // empty' "$RESP")"
  [ -n "$TASK" ] || die "task $1 not found" "$EXIT_FAILED"
}

backlog_lane() {   # backlog_lane: the id of the first lane whose status is BACKLOG
  local id
  id="$(jq -r --arg s "$STATUS_BACKLOG" '[.lanes | sort_by(.position)[] | select(.status == $s)][0].id // empty' <<<"$PROJECT")"
  [ -n "$id" ] || die "the project has no lane with the status $STATUS_BACKLOG" "$EXIT_FAILED"
  printf '%s\n' "$id"
}

label_id() {   # label_id NAME: the id of the project's label of that name
  local id
  id="$(jq -r --arg n "$1" '[.labels[] | select(.name == $n)][0].id // empty' <<<"$PROJECT")"
  [ -n "$id" ] || die "no label named $1 in project '$PKEY': create it in Lanify first" "$EXIT_FAILED"
  printf '%s\n' "$id"
}

# create TITLE DESCRIPTION SIZE LABEL-ID-OR-EMPTY PARENT-ID-OR-EMPTY: createTask in the backlog lane, then print the identifier
create() {
  local vars lane_id
  lane_id="$(backlog_lane)"
  vars="$(jq -n --arg pid "$PROJECT_ID" --arg lane "$lane_id" --arg title "$1" --arg d "$2" --arg s "$3" --arg l "$4" --arg par "$5" \
    '{input: ({projectId: $pid, laneId: $lane, title: $title, description: $d}
     + (if $s != "" then {size: $s} else {} end)
     + (if $l != "" then {labelIds: [$l]} else {} end)
     + (if $par != "" then {parentId: $par} else {} end))}')"
  gql CreateTask "$M_CREATE" "$vars"
  jq -e '(.data.createTask.identifier // "") != ""' "$RESP" >/dev/null \
    || request_failure "Lanify returned a missing or invalid mutation result" CreateTask
  jq -r '.data.createTask.identifier' "$RESP"
}

# update_description N VARIABLES-JSON-OF-{text} REVISION: sends the text, then reads the card back. Requires load_task N.
update_description() {
  gql UpdateTask "$M_UPDATE" "$(jq -c --arg id "$(jq -r '.id' <<<"$TASK")" --argjson rev "$3" \
    '{id: $id, revision: $rev, input: {description: .text}}' <<<"$2")"
  jq -e '(.data.updateTask.identifier // "") != ""' "$RESP" >/dev/null \
    || request_failure "Lanify returned a missing or invalid mutation result" UpdateTask
  load_task "$1"
  jq -e --argjson want "$2" '.description == $want.text' <<<"$TASK" >/dev/null \
    || die "the description read back is not the one sent" "$EXIT_FAILED"
}

# task_revision N: the loaded task's revision
task_revision() {
  jq -er '.revision | numbers' <<<"$TASK" || die "Lanify gave no revision for $1" "$EXIT_FAILED"
}

# spec_edit: the loaded task's description with the Spec line set to SPEC_URL, as the JSON of SPEC_JQ
spec_edit() {
  local edit
  edit="$(jq -c --arg url "$SPEC_URL" --arg prefix "$SPEC_LINE_PREFIX" --arg kit "$SPEC_KIT_URL" --arg same "$SPEC_SAME" --arg changed "$SPEC_CHANGED" \
    --arg ambiguous "$SPEC_AMBIGUOUS" "$SPEC_JQ" <<<"$TASK")" || die "could not read the description" "$EXIT_FAILED"
  [ "$(jq -r '.state' <<<"$edit")" != "$SPEC_AMBIGUOUS" ] \
    || die "the description has more than one '$SPEC_LINE_PREFIX' line with a spec link, or an unclosed code fence: nothing changed. Fix it by hand" "$EXIT_FAILED"
  printf '%s\n' "$edit"
}

cmd="${1:-}"
[ $# -eq 0 ] || shift

case "$cmd" in
  "$CMD_NEW" | "$CMD_SHOW" | "$CMD_SIZE" | "$CMD_CREATE_SLICE" | "$CMD_CHILDREN" | "$CMD_FILE_BUG" | "$CMD_MOVE" | "$CMD_STATUSES" | "$CMD_SEARCH" | "$CMD_WORKSPACE" | "$CMD_SET_SPEC_LINK" | "$CMD_CHECK_SPEC_LINK" | "$CMD_DESCRIPTION" | "$CMD_SET_DESCRIPTION" | "$CMD_CHECK_SERVER") ;;
  '') usage ;;
  *) die "unknown command (usage: lanify.sh new | show | size | create-slice | children | file-bug | move | statuses | search | set-spec-link | check-spec-link | description | set-description | check-server | workspace)" ;;
esac
if [ "${AGENT_KIT_LANIFY_WRITE:-}" != 1 ]; then
  case "$cmd" in
    "$CMD_NEW" | "$CMD_CREATE_SLICE" | "$CMD_FILE_BUG" | "$CMD_MOVE" | "$CMD_SET_SPEC_LINK" | "$CMD_SET_DESCRIPTION")
      die "set AGENT_KIT_LANIFY_WRITE=1 to enable writes"
      ;;
  esac
fi
need_tools
# argument checks come before the settings, so a wrong call is refused without a request
case "$cmd" in
  "$CMD_NEW")
    size="${1:-}"
    if [ -n "$size" ]; then
      ok=""; for s in $SIZES; do [ "$s" = "$size" ] && ok=1; done
      [ -n "$ok" ] || die "bad size '$size' (XS S M L XL)"
    fi
    ;;
  "$CMD_SHOW" | "$CMD_SIZE" | "$CMD_CHILDREN") valid_id "${1:-}" ;;
  "$CMD_CREATE_SLICE")
    valid_id "${1:-}"
    case "${2:-}" in '' | "$SLICE_KIND_ITEM") ;; *) die "create-slice takes N, then nothing for a slice or 'item' for a child item of an XL, got '$2'" ;; esac
    [ $# -le "$SLICE_MAX_ARGS" ] || die "create-slice takes N, then nothing or 'item'"
    ;;
  "$CMD_FILE_BUG")
    case "${1:-}" in
      "$SEVERITY_BUG" | "$SEVERITY_CRITICAL") ;;
      *) die "file-bug takes a severity: Bug or Critical, got '${1:-}'" ;;
    esac
    ;;
  "$CMD_MOVE")
    valid_id "${1:-}"
    [ -n "${2:-}" ] || die "usage: lanify.sh move N STATUS [--close]"
    case "${3:-}" in '' | "$FLAG_CLOSE") ;; *) die "usage: lanify.sh move N STATUS [--close]" ;; esac
    [ $# -le "$MOVE_MAX_ARGS" ] || die "usage: lanify.sh move N STATUS [--close]"
    ;;
  "$CMD_STATUSES") [ $# -eq 0 ] || die "usage: lanify.sh statuses" ;;
  "$CMD_WORKSPACE") [ $# -eq 0 ] || die "usage: lanify.sh workspace" ;;
  "$CMD_SEARCH") [ $# -eq 1 ] && [ -n "$1" ] || die "usage: lanify.sh search TEXT" ;;
  "$CMD_SET_SPEC_LINK" | "$CMD_CHECK_SPEC_LINK")
    [ $# -eq "$SPEC_ARGS" ] || die "usage: lanify.sh $cmd N URL"
    valid_id "$1"
    [[ "$2" =~ $SPEC_URL_PATTERN ]] || die "the URL must be one https address with no spaces"
    SPEC_URL="$2"
    ;;
  "$CMD_CHECK_SERVER") [ $# -eq 0 ] || die "usage: lanify.sh check-server" ;;
  "$CMD_DESCRIPTION")
    [ $# -eq 1 ] || die "usage: lanify.sh description N"
    valid_id "$1"
    ;;
  "$CMD_SET_DESCRIPTION")
    [ $# -eq "$SET_DESCRIPTION_ARGS" ] || die "usage: lanify.sh set-description N REVISION"
    valid_id "$1"
    [[ "$2" =~ $REVISION_PATTERN ]] || die "the revision is the number on the first line of: description $1"
    READ_AGAIN="Read it again with: description $1, then redo the edit on that text"
    ;;
esac
case "$cmd" in
  "$CMD_NEW" | "$CMD_CREATE_SLICE" | "$CMD_FILE_BUG") read_item ;;
  "$CMD_SET_DESCRIPTION")
    ensure_work
    cat >"$WORK/$INPUT_FILE"
    RAW_INPUT="$(cat "$WORK/$INPUT_FILE"; printf x)"; RAW_INPUT="${RAW_INPUT%x}"   # the x keeps trailing newlines
    # bash drops a NUL byte and jq replaces a byte that is not UTF-8, both without failing: either would change the text
    if ! printf '%s' "$RAW_INPUT" | cmp -s - "$WORK/$INPUT_FILE" || ! jq -Rsj . "$WORK/$INPUT_FILE" | cmp -s - "$WORK/$INPUT_FILE"; then
      die "stdin is not UTF-8 text, so it would not arrive as it is: nothing is sent"
    fi
    [ -n "${RAW_INPUT//[[:space:]]/}" ] || die "stdin is empty: the new description replaces the old one, so it is not sent"
    ;;
esac
case "$cmd" in
  "$CMD_NEW" | "$CMD_CREATE_SLICE" | "$CMD_FILE_BUG" | "$CMD_MOVE" | "$CMD_SET_SPEC_LINK" | "$CMD_SET_DESCRIPTION")
    WRITE_CMD="$cmd"
    ensure_work
    trap 'die "stopped by a signal" "$EXIT_FAILED"' INT TERM HUP
    ;;
esac
if [ "$cmd" = "$CMD_CHECK_SERVER" ]; then
  resolve_url
  check_server
  exit 0
fi
need_settings

case "$cmd" in
  "$CMD_NEW")
    load_project
    create "$TITLE" "$BODY" "$size" "" ""
    ;;

  "$CMD_SHOW")
    load_project
    load_task "$1"
    jq -r 'def line: gsub("[\\p{Cc}]+"; " ");
      "\(.title | line)\nissue: \(.identifier)\nstatus: \(.lane.name | line)\nsize: \(.size // "none")\nauthor: unknown\nwritten-by: unknown\n\n\(.description // "")"' <<<"$TASK"
    ;;

  "$CMD_SIZE")
    load_project
    load_task "$1"
    found="$(jq -r '.size // empty' <<<"$TASK")"
    [ -n "$found" ] || { echo "tracker lanify.sh: $1 has no size" >&2; exit "$EXIT_FAILED"; }
    printf '%s\n' "$found"
    ;;

  "$CMD_CREATE_SLICE")
    load_project
    load_task "$1"
    if [ "${2:-}" = "$SLICE_KIND_ITEM" ]; then
      create "$TITLE" "Parent: $1."$'\n\n'"$BODY" "" "" ""
    else
      parent_id="$(jq -r '.id' <<<"$TASK")"
      create "$TITLE" "Slice of $1."$'\n\n'"$BODY" "" "" "$parent_id"
    fi
    ;;

  "$CMD_CHILDREN")
    load_project
    gql TaskSubtasks "$Q_SUBTASKS" "$(jq -n --arg p "$PROJECT_ID" --arg i "$1" '{projectId: $p, identifier: $i}')"
    jq -e '.data.taskByIdentifier != null' "$RESP" >/dev/null || die "task $1 not found" "$EXIT_FAILED"
    subtasks="$(jq -c '.data.taskByIdentifier.subtasks[]' "$RESP")" || die "Lanify did not list the subtasks" "$EXIT_FAILED"
    lines=""
    while IFS= read -r subtask; do
      [ -n "$subtask" ] || continue
      gql TaskRelations "$Q_RELATIONS" "$(jq -n --arg p "$PROJECT_ID" --argjson t "$subtask" '{projectId: $p, identifier: $t.identifier}')"
      relations="$(jq -c '.data.taskByIdentifier.relations' "$RESP")" || die "Lanify did not list the relations" "$EXIT_FAILED"
      line="$(jq -r --argjson relations "$relations" "$CHILD_JQ" <<<"$subtask")" || die "could not read a subtask" "$EXIT_FAILED"
      lines="$lines$line"$'\n'
    done <<<"$subtasks"
    printf '%s' "$lines"
    ;;

  "$CMD_FILE_BUG")
    load_project
    label="$(label_id "$1")"
    create "$TITLE" "$BODY" "" "$label" ""
    ;;

  "$CMD_MOVE")
    load_project
    load_task "$1"
    tid="$(jq -r '.id' <<<"$TASK")"
    lane_id="$(jq -r --arg s "$2" '[.lanes[] | select(.name == $s)][0].id // empty' <<<"$PROJECT")"
    if [ -z "$lane_id" ]; then
      known="$(jq -r '[.lanes | sort_by(.position)[].name] | join(", ")' <<<"$PROJECT")"
      die "unknown status '$2'; this project has: $known"
    fi
    gql MoveTasks "$M_MOVE" "$(jq -n --arg id "$tid" --arg lane "$lane_id" '{ids: [$id], laneId: $lane}')"
    jq -e '(.data.moveTasks[0].identifier // "") != ""' "$RESP" >/dev/null \
      || request_failure "Lanify returned a missing or invalid mutation result" MoveTasks
    ;;

  "$CMD_CHECK_SPEC_LINK")
    load_project
    load_task "$1"
    edit="$(spec_edit)"
    [ "$(jq -r '.state' <<<"$edit")" = "$SPEC_SAME" ] || exit "$EXIT_FAILED"
    ;;

  "$CMD_SET_SPEC_LINK")
    load_project
    load_task "$1"
    edit="$(spec_edit)"
    [ "$(jq -r '.state' <<<"$edit")" != "$SPEC_SAME" ] || exit 0
    TASK_REVISION="$(task_revision "$1")"
    # JSON in and out keeps trailing newlines, which a shell substitution would drop
    update_description "$1" "$edit" "$TASK_REVISION"
    ;;

  "$CMD_DESCRIPTION")
    load_project
    load_task "$1"
    TASK_REVISION="$(task_revision "$1")"
    printf '%s\n' "$TASK_REVISION"
    jq -j '.description // ""' <<<"$TASK"
    ;;

  "$CMD_SET_DESCRIPTION")
    load_project
    load_task "$1"
    edit="$(printf '%s' "$RAW_INPUT" | jq -Rsc '{text: .}')" || die "could not read the new description" "$EXIT_FAILED"
    # the same text first, so that a second run of a write that worked is no error
    jq -e --argjson want "$edit" '(.description // "") == $want.text' <<<"$TASK" >/dev/null && exit 0
    TASK_REVISION="$(task_revision "$1")"
    [ "$TASK_REVISION" = "$2" ] || die "nothing written, the card changed since revision $2 was read. $READ_AGAIN" "$EXIT_FAILED"
    update_description "$1" "$edit" "$2"
    ;;

  "$CMD_STATUSES")
    load_project
    jq -r '.lanes | sort_by(.position)[].name' <<<"$PROJECT"
    ;;

  "$CMD_WORKSPACE")
    gql AgentWorkspace "$Q_WORKSPACE" '{}'
    jq -er '.data.agentViewer | .workspace.slug, .workspace.name, .connection.access | strings' "$RESP" 2>/dev/null \
      || die "Lanify did not return a workspace for this token" "$EXIT_FAILED"
    ;;

  "$CMD_SEARCH")
    load_project
    gql ProjectTasks "$Q_SEARCH" "$(jq -n --arg p "$PROJECT_ID" '{projectId: $p}')"
    jq -r --arg t "$1" '($t | ascii_downcase) as $q
      | .data.tasks[]? | select(.done | not)
      | select(((.title // "") | ascii_downcase | contains($q)) or ((.description // "") | ascii_downcase | contains($q)))
      | "\(.identifier) \(.title)"' "$RESP"
    ;;
esac
