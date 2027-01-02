# shellcheck shell=bash
# shellcheck disable=SC2034,SC2016,SC2154  # the suites read what is set here, lib.sh sets src, commands are literal text
# The fixture of the merge approval's full runs of the hook (tests/merge-word/merge-*.test.sh), sourced after lib.sh: four
# repositories, the records of the reviewed commits (the format of kit/hooks/reviewed-fixture.sh), transcripts in the
# format Claude Code writes and one call of merge-word per `decide`. The phrases are not run here but in one process
# (tests/merge-word/merge-phrases.test.sh): a full run costs many programs, so this fixture itself starts as few as it can.
# Time is a counter: every record, transcript line and later commit takes the next second of one day far in the future, so
# that whatever a real tool records now is older than any line of a transcript.
readonly HOOK="$src/kit/hooks/merge-word/run.sh"
readonly GL_HOST=https://gitlab.example.invalid
readonly A=1 B=2 C=3 D=4
readonly CLOCK_DAY=2099-01-01 SECONDS_PER_MINUTE=60 MINUTES_PER_HOUR=60 CLIENT_VERSION=2
readonly FS=$'\x1f'
nl=$'\n'
tmp="$(cd "$(mktemp -d)" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME"
export AGENT_KIT_MERGE_WORD_LOG="$tmp/merge-word.jsonl" AGENT_KIT_PUSH_GUARD_LOG="$tmp/push-guard.jsonl"
unset AGENT_KIT_MERGE_WORD AGENT_KIT_PROJECT AGENT_KIT_SETTINGS T3CODE_HOME CLAUDE_CONFIG_DIR
export T3CODE_HOME="$tmp/no-t3"
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.invalid GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.invalid
export GIT_AUTHOR_DATE=2019-01-01T00:00:00Z GIT_COMMITTER_DATE=2019-01-01T00:00:00Z
SESSION="$tmp/session"; mkdir -p "$SESSION"   # the folder the session runs in: no repository

# --- The clock. ----------------------------------------------------------------------------------------------------------
CLOCK=0 AT=""
tick() {   # sets AT to the next second
  local s m
  CLOCK=$((CLOCK + 1))
  s=$((CLOCK % SECONDS_PER_MINUTE)) m=$((CLOCK / SECONDS_PER_MINUTE))
  printf -v AT '%sT%02d:%02d:%02d.000Z' "$CLOCK_DAY" "$((m / MINUTES_PER_HOUR))" "$((m % MINUTES_PER_HOUR))" "$s"
}

# --- Repositories, their heads and the records. --------------------------------------------------------------------------
# mk_repo NAME [HOSTURL]: a clone-like folder whose branch feat/NAME holds one commit.
mk_repo() {
  local dir="$tmp/$1"
  git init -q -b main "$dir"; git -C "$dir" commit -q --allow-empty -m init
  git -C "$dir" remote add origin "${2:-$GL_HOST}/g/$1.git"
  git -C "$dir" checkout -q -b "feat/$1"; git -C "$dir" commit -q --allow-empty -m "work of $1"
  read_head "$1" "$dir" "feat/$1"
}
read_head() { eval "HEAD_$1=\"\$(git -C \"\$2\" rev-parse \"\$3\")\""; }   # read_head NAME DIR REV
head_of() { local v="HEAD_$1"; printf '%s' "${!v}"; }
gl_link() { printf '%s/g/%s/-/merge_requests/%s' "$GL_HOST" "$1" "$2"; }
for r in ra rb rc rd; do mk_repo "$r"; done
# Each request has its repository and branch; NAME_OF is the branch's name after feat/.
REPO_OF=(- ra rb rc rd) NAME_OF=(- ra rb rc rd)
LA="$(gl_link ra "$A")" LB="$(gl_link rb "$B")" LC="$(gl_link rc "$C")" LD="$(gl_link rd "$D")"

RECORDS=() REQUEST_RECORDS=()
record_line() {   # record_line DIR BRANCH HEAD LINK: one line of the record of BRANCH, made now
  local file="$1/.git/agent-kit/reviewed/$2.jsonl" link=null
  [ -d "${file%/*}" ] || mkdir -p "${file%/*}"
  [ -z "$4" ] || link="\"$4\""
  tick
  printf '{"repo":null,"branch":"%s","item":null,"cr":%s,"base":null,"head":"%s","at":"%s"}\n' "$2" "$link" "$3" "$AT" >>"$file"
  RECORDS+=("$file")
}
record() {   # record NUMBER...: the head of each request is on record, as `code-host ask` leaves it
  local n r
  for n in "$@"; do
    r="${REPO_OF[$n]}"
    record_line "$tmp/$r" "feat/${NAME_OF[$n]}" "$(head_of "${NAME_OF[$n]}")" "$(gl_link "$r" "$n")"
  done
}
request_record() {   # request_record DIR BRANCH LINK: what open-request leaves
  local file="$1/.git/agent-kit/requests/$2.json"
  mkdir -p "${file%/*}"
  printf '{"cr":"%s"}\n' "$3" >"$file"
  REQUEST_RECORDS+=("$file")
}
forget_records() {
  local f
  for f in ${RECORDS[@]+"${RECORDS[@]}"}; do : >"$f"; done
  [ "${#REQUEST_RECORDS[@]}" = 0 ] || rm -f "${REQUEST_RECORDS[@]}"
  RECORDS=() REQUEST_RECORDS=()
}
# A commit made now on the branch of request NUMBER, and back to the head before it.
new_commit() {
  local name="${NAME_OF[$1]}" dir="$tmp/${REPO_OF[$1]}"
  git -C "$dir" checkout -q "feat/$name"
  OLD_HEAD="$(head_of "$name")"
  tick; GIT_COMMITTER_DATE="$AT" git -C "$dir" commit -q --allow-empty -m 'after the question'
  read_head "$name" "$dir" HEAD
}
old_commit() {
  git -C "$tmp/${REPO_OF[$1]}" reset -q --hard "$OLD_HEAD"
  read_head "${NAME_OF[$1]}" "$tmp/${REPO_OF[$1]}" HEAD
}
merge_cmd() {   # merge_cmd NUMBER [SHA]
  printf 'cd %s && glab mr merge %s --sha %s' "$tmp/${REPO_OF[$1]}" "$1" "${2:-$(head_of "${NAME_OF[$1]}")}"
}

# --- Transcript lines, written by one jq call when the hook is asked. ------------------------------------------------------
TLINES=() DIRTY=""
new_session() { T="$tmp/t.$CLOCK.$RANDOM.jsonl"; TLINES=(); DIRTY=1; }
line() { tick; TLINES+=("$1$FS$AT$FS$SESSION$FS$2"); DIRTY=1; }   # line KIND TEXT
owner() { line owner "$1"; }
says() { line says "$1"; }
thinks() { line thinks ""; }
calls() { line calls "$1"; }
result() { line result "$1"; }
attach() { line attach ""; }
relayed() { line relayed "$1"; }        # another session's words
subagent() { line subagent "$1"; }
headless() { line headless "$1"; }      # the prompt of `claude -p`
pasted() { line owner "<pasted_content id=\"1\">${nl}$1${nl}</pasted_content id=\"1\">"; }
interrupted() { line interrupted ""; }
asks_pick() { line asks_pick ""; }
picked() { line picked "$1"; }
notice() { line notice ""; }
queued() { line queued "$1"; }
# The owner's message typed at time TIME, appended now: a queued one.
owner_at() { TLINES+=("owner$FS$1$FS$SESSION$FS$2"); DIRTY=1; }
# Each line ends with a NUL. jq 1.6 (Debian 12) drops the last one and newer versions keep it, so the empty rest is left out
# by its text: cutting off the last part would lose the last line of the transcript there.
# shellcheck disable=SC2016  # jq variables
readonly LINES_JQ='
  split("\u0000")[] | select(. != "") | split("\u001f") as $f | $f[0] as $kind | $f[1] as $at | $f[2] as $cwd | ($f[3] // "") as $t
  | {parentUuid: null, isSidechain: false, userType: "external", cwd: $cwd, sessionId: "s1", version: $v, gitBranch: "",
     uuid: "u\(input_line_number)-\($at)", timestamp: $at, entrypoint: "cli"} as $base
  | def user($c): $base + {type: "user", message: {role: "user", content: $c}};
    def agent($c): $base + {type: "assistant", message: {role: "assistant", content: $c}};
    if $kind == "owner" then user($t) + {origin: {kind: "human"}, promptId: "p"}
    elif $kind == "says" then agent([{type: "text", text: $t}])
    elif $kind == "thinks" then agent([{type: "thinking", thinking: "Yes, merge", signature: "x"}])
    elif $kind == "calls" then agent([{type: "tool_use", id: "t1", name: "Bash", input: {command: $t}}])
    elif $kind == "result" then user([{type: "tool_result", tool_use_id: "t1", content: $t}])
    elif $kind == "attach" then {type: "attachment", isSidechain: false, attachment: {type: "todo_reminder"}, timestamp: $at, sessionId: "s1", entrypoint: "cli"}
    elif $kind == "relayed" then user($t) + {isMeta: true, origin: {kind: "peer"}}
    elif $kind == "subagent" then user($t) + {isSidechain: true, origin: {kind: "human"}}
    elif $kind == "headless" then user($t) + {turnOrigin: "sdk", entrypoint: "sdk-cli"}
    elif $kind == "interrupted" then user([{type: "text", text: "[Request interrupted by user]"}])
    elif $kind == "asks_pick" then agent([{type: "tool_use", id: "q1", name: "AskUserQuestion", input: {}}])
    elif $kind == "picked" then user([{type: "tool_result", tool_use_id: "q1", content: "User has answered your questions: \"Merge now?\"=\"\($t)\". Continue."}])
    elif $kind == "notice" then user("<task-notification>done</task-notification>") + {origin: {kind: "task-notification"}}
    elif $kind == "queued" then {type: "attachment", attachment: {type: "queued_command", prompt: $t}, entrypoint: "cli"}
    else error("no kind \($kind)") end'
write_transcript() {
  [ -n "$DIRTY" ] || return 0
  printf '%s\0' ${TLINES[@]+"${TLINES[@]}"} | jq -Rsc --arg v "$CLIENT_VERSION" "$LINES_JQ" >"$T" || fails=$((fails + 1))
  DIRTY=""
}

# --- The hook. -------------------------------------------------------------------------------------------------------------
json_text() {   # sets JSON to TEXT as a JSON string, without a program
  local s="$1"
  s="${s//\\/\\\\}"; s="${s//\"/\\\"}"; s="${s//$'\n'/\\n}"; s="${s//$'\t'/\\t}"
  JSON="\"$s\""
}
readonly DENY_MARK='"permissionDecision":"deny"'
decide() {   # decide COMMAND [FOLDER]: sets DECISION ("" or deny), REASON (the hook's output, JSON) and OUTPUT
  local cwd tp cmd
  write_transcript
  json_text "${2:-$SESSION}"; cwd="$JSON"; json_text "$T"; tp="$JSON"; json_text "$1"; cmd="$JSON"
  OUTPUT="$(bash "$HOOK" <<<"{\"hook_event_name\":\"PreToolUse\",\"tool_name\":\"Bash\",\"cwd\":$cwd,\"transcript_path\":$tp,\"tool_input\":{\"command\":$cmd}}")"
  DECISION="" REASON="$OUTPUT"
  case "$OUTPUT" in '') ;; *"$DENY_MARK"*) DECISION=deny ;; *) echo "  the hook answered: $OUTPUT"; fails=$((fails + 1)) ;; esac
}
expect() {   # expect ROW WANT COMMAND [FOLDER]: WANT is "" or deny
  decide "$3" "${4:-}"
  [ "$DECISION" = "$2" ] || { echo "  $1: '$3' gave '$DECISION', want '$2' $REASON"; fails=$((fails + 1)); }
}
pass() {   # pass ROW NUMBER...
  local row="$1" n; shift
  for n in "$@"; do decide "$(merge_cmd "$n")"; [ -z "$DECISION" ] || { echo "  $row: request $n was refused: $REASON"; fails=$((fails + 1)); }; done
}
held() {   # held ROW NUMBER...
  local row="$1" n; shift
  for n in "$@"; do decide "$(merge_cmd "$n")"; [ "$DECISION" = deny ] || { echo "  $row: request $n was NOT refused"; fails=$((fails + 1)); }; done
}
reason_has() {   # reason_has ROW TEXT: TEXT as it stands in the reason, quotes included
  json_text "$2"; JSON="${JSON#\"}"; JSON="${JSON%\"}"
  case "$REASON" in *"$JSON"*) ;; *) echo "  $1: the deny lacks '$2': $REASON"; fails=$((fails + 1)) ;; esac
}
finish() {   # finish SUITE
  if [ "$fails" = 0 ]; then echo "$1: all tests pass"; else echo "$1: $fails failed"; fi
  exit "$fails"
}

# --- The setup of most cases: A, B and C recorded, then asked. ------------------------------------------------------------
ask_abc="The three requests are ready.${nl}${nl}- $LA${nl}- $LB${nl}- $LC${nl}${nl}Can I merge $LA, $LB and $LC?"
ask_ab="Can I merge $LA and $LB?"
setup() {   # setup [QUESTION]
  forget_records; record "$A" "$B" "$C"; new_session
  owner 'finish the three changes'; calls ls; result ok; thinks; says "${1:-$ask_abc}"; attach
}
