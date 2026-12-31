# shellcheck shell=bash
# What the drivers that start sessions share (stages/loop, stages/slice-run). Source it; don't run it.
#   proc_start PID             the start time of the process, empty when there is none
#   ps_rows, tree_rows, still_rows, signal_rows, kill_tree PID START, reap PID
#                              a process is a PID with its start time, so a reused PID is never signalled
#   claude_argv PROMPT MODEL SESSION-ID TOOLS STRICT MCP-CONFIG DENIED...
#                              fills CLAUDE_ARGV with the arguments of a headless claude session; an empty MODEL,
#                              SESSION-ID or MCP-CONFIG leaves that option out, STRICT `yes` adds --strict-mcp-config
#   launch_detached [--stdin FILE] OUT ERR RC CMD...
#                              starts CMD in a session of its own, stdin from FILE or /dev/null, stdout and stderr into
#                              OUT and ERR, writes its exit code into RC when it ends, returns at once and sets
#                              LAUNCHED_PID and LAUNCHED_START. CMD goes on when the caller ends.
#   new_session_id             a lower-case UUID for a claude session, or nothing where none can be made
#   note_start DIR ROLE ITEM SID, note_end_failed DIR SID, note_stopped SID
#                              the Lanify note of a claude session (stages/live-note), written from the project folder DIR;
#                              note_stopped answers whether a person stopped the session from Lanify
# A caller that has to hold signals while processes are stopped sets hold_signals and defines release_signals.
# The times are in UTC: in local time a changed time zone would make every recorded start time look like another process.

# shellcheck disable=SC2034  # constants and answers that the sourcing script reads
readonly TREE_GRACE_SECONDS=3
readonly TREE_POLL=0.1
readonly REAP_POLLS=20
readonly TREE_TAB=$'\t'
readonly SETSID_POLLS=40
readonly SETSID_POLL=0.05
readonly PERMISSION_MODE=auto
readonly OUTPUT_FORMAT=stream-json
readonly STRICT_YES=yes
readonly STRICT_NO=no
readonly STAGE_TOOLS="Bash,Read,Edit,Write,Glob,Grep,Agent,Skill,ToolSearch"
readonly SESSION_ID_OPT=--session-id
readonly TOOL_LIVE_NOTE=live-note
readonly NOTE_ROLE_VERB=role NOTE_END_VERB=end NOTE_STOPPED_VERB=stopped NOTE_FAILED=FAILED NOTE_SESSION_OPT=--session
readonly ROLE_BUILD=Build
readonly KERNEL_UUID_FILE=/proc/sys/kernel/random/uuid   # Debian has uuidgen only with the uuid-runtime package
# slice-run runs this many slices of one item at a time, and the loop says so.
readonly MAX_RUNNING=3
# slice-run writes it as a slice's question, and the loop reads it to end as for any stop from Lanify.
readonly PERSON_STOPPED_QUESTION='a person stopped it in Lanify'
# The Bash deny of the callers also blocks `cat agent-kit.json` and `jq ... agent-kit.json`, so a session with Bash is told the way in.
readonly READ_ADAPTER_NOTE="Read agent-kit.json with the Read tool. A Bash command that names agent-kit.json is denied in this session."

declare -F release_signals >/dev/null || release_signals() { hold_signals=0; }

proc_start() { LC_ALL=C TZ=UTC0 ps -o lstart= -p "$1" 2>/dev/null | sed 's/^ *//; s/ *$//'; }
ps_rows() {   # one snapshot: PID, parent PID and start time, tab separated
  LC_ALL=C TZ=UTC0 ps -axo pid=,ppid=,lstart= 2>/dev/null | awk -v t="$TREE_TAB" '{ s = $0; sub(/^ *[0-9]+ +[0-9]+ +/, "", s); sub(/ *$/, "", s); print $1 t $2 t s }'
}
tree_rows() {   # tree_rows PIDS: from a snapshot on stdin, PID<TAB>start of each PID given and of everything below it
  awk -F "$TREE_TAB" -v seeds="$1" -v t="$TREE_TAB" 'BEGIN { n = split(seeds, a, " "); for (i = 1; i <= n; i++) mark[a[i]] = 1 }
    { pid[NR] = $1; par[NR] = $2; st[NR] = $3 }
    END { do { grew = 0; for (i = 1; i <= NR; i++) if (!(pid[i] in mark) && (par[i] in mark)) { mark[pid[i]] = 1; grew = 1 } } while (grew)
      for (i = 1; i <= NR; i++) if (pid[i] in mark) print pid[i] t st[i] }'
}
still_rows() {   # still_rows LIST: the lines of LIST (PID<TAB>start) that run now with that start time
  ps_rows | WANT="$1" awk -F "$TREE_TAB" -v t="$TREE_TAB" 'BEGIN { n = split(ENVIRON["WANT"], a, "\n"); for (i = 1; i <= n; i++) if (a[i] != "") want[a[i]] = 1 }
    ($1 t $3) in want { print $1 t $3 }'
}
signal_rows() {   # signal_rows SIGNAL LIST
  local p _
  while IFS="$TREE_TAB" read -r p _; do [ -z "$p" ] || kill "-$1" "$p" 2>/dev/null; done < <(still_rows "$2")
  return 0
}
# kill_tree PID START: TERM, then KILL, for the process and everything below it, found by PID and checked by start time. The list is taken
# once: a child whose parent died meanwhile is in it. Children born during the grace period are taken in before the KILL.
kill_tree() {
  local list born seeds end held="${hold_signals:-0}"
  [ -n "$2" ] && [ "$(proc_start "$1")" = "$2" ] || return 0
  hold_signals=1
  list="$(ps_rows | tree_rows "$1")"
  signal_rows TERM "$list"
  end=$(($(date +%s) + TREE_GRACE_SECONDS))
  while [ "$(date +%s)" -lt "$end" ]; do [ -n "$(still_rows "$list")" ] || break; sleep "$TREE_POLL"; done
  seeds="$(still_rows "$list" | cut -f 1 | tr '\n' ' ')"
  born="$(ps_rows | tree_rows "$seeds")"
  [ -z "$seeds" ] || signal_rows KILL "$list
$born"
  [ "$held" -eq 1 ] || release_signals
  return 0
}
# reap PID: the exit code of a process that kill_tree stopped. It never waits without a limit: one that could not be stopped gives 1.
reap() {
  local i
  for ((i = 0; i < REAP_POLLS; i++)); do kill -0 "$1" 2>/dev/null || { wait "$1" 2>/dev/null; return; }; sleep "$TREE_POLL"; done
  echo "${0##*/}: process $1 could not be stopped" >&2
  return 1
}

new_session_id() {
  local id=""
  if command -v uuidgen >/dev/null 2>&1; then id="$(uuidgen 2>/dev/null)"
  elif [ -r "$KERNEL_UUID_FILE" ]; then id="$(cat "$KERNEL_UUID_FILE" 2>/dev/null)"; fi
  printf '%s' "$id" | tr '[:upper:]' '[:lower:]'
}
# The connector writes <id>.stopped only for a session that has a note, so a claude session gets its note before it starts.
note_start() {   # note_start DIR ROLE ITEM SID
  [ -z "$4" ] || (cd "$1" && "$(kit_tool "$TOOL_LIVE_NOTE")" "$NOTE_ROLE_VERB" "$2" "$3" "$NOTE_SESSION_OPT" "$4") >/dev/null 2>&1 </dev/null || true
}
# The caller ends the session (a time limit, a stall, a signal); its note says so.
note_end_failed() {   # note_end_failed DIR SID
  [ -z "$2" ] || (cd "$1" && "$(kit_tool "$TOOL_LIVE_NOTE")" "$NOTE_END_VERB" "$NOTE_FAILED" "$NOTE_SESSION_OPT" "$2") >/dev/null 2>&1 </dev/null || true
}
note_stopped() { [ -n "$1" ] && "$(kit_tool "$TOOL_LIVE_NOTE")" "$NOTE_STOPPED_VERB" "$1" >/dev/null 2>&1 </dev/null; }

readonly CLAUDE_ARGV_NAMED=6   # the arguments of claude_argv before the denied tools
claude_argv() {
  local prompt="$1" model="$2" sid="$3" tools="$4" strict="$5" mcp="$6"
  shift "$CLAUDE_ARGV_NAMED"
  CLAUDE_ARGV=(-p "$prompt")
  [ -z "$model" ] || CLAUDE_ARGV+=(--model "$model")
  [ -z "$sid" ] || CLAUDE_ARGV+=("$SESSION_ID_OPT" "$sid")
  CLAUDE_ARGV+=(--permission-mode "$PERMISSION_MODE" --output-format "$OUTPUT_FORMAT" --verbose --tools "$tools")
  [ "$strict" != "$STRICT_YES" ] || CLAUDE_ARGV+=(--strict-mcp-config)
  [ -z "$mcp" ] || CLAUDE_ARGV+=(--mcp-config "$mcp")
  [[ ",$tools," != *",Bash,"* ]] || CLAUDE_ARGV+=(--append-system-prompt "$READ_ADAPTER_NOTE")
  CLAUDE_ARGV+=(--disallowedTools "$@")
}

# macOS has no setsid(1), so perl makes the session, runs CMD and writes the exit code through a temp file and a rename.
# shellcheck disable=SC2016  # perl, not the shell
readonly DETACH_PERL='
  use POSIX qw(setsid);
  my $rc = shift @ARGV;
  setsid() != -1 or die "setsid: $!\n";
  my $pid = fork();
  die "fork: $!\n" unless defined $pid;
  if (!$pid) { { no warnings "exec"; exec { $ARGV[0] } @ARGV } print STDERR "cannot run $ARGV[0]: $!\n"; POSIX::_exit(127) }
  waitpid($pid, 0);
  my $code = $? & 127 ? 128 + ($? & 127) : $? >> 8;
  open(my $fh, ">", "$rc.tmp") or die "$rc.tmp: $!\n";
  print $fh "$code\n";
  close $fh or die "$rc.tmp: $!\n";
  rename("$rc.tmp", $rc) or die "$rc: $!\n";
'

# shellcheck disable=SC2034  # LAUNCHED_PID and LAUNCHED_START are the caller's answer
readonly STDIN_OPTION_WORDS=2 LAUNCH_FILE_WORDS=3   # `--stdin FILE`, and `OUT ERR RC`
launch_detached() {
  local in=/dev/null out err rc i
  if [ "${1:-}" = --stdin ]; then in="$2"; shift "$STDIN_OPTION_WORDS"; fi
  out="$1" err="$2" rc="$3"
  shift "$LAUNCH_FILE_WORDS"
  rm -f "$rc"
  perl -e "$DETACH_PERL" -- "$rc" "$@" <"$in" >"$out" 2>"$err" &
  LAUNCHED_PID=$!
  # The caller may signal the group or read the PID at once, so wait until the session exists.
  for ((i = 0; i < SETSID_POLLS; i++)); do
    [ "$(ps -o pgid= -p "$LAUNCHED_PID" 2>/dev/null | tr -d ' ')" != "$LAUNCHED_PID" ] && [ ! -e "$rc" ] || break
    sleep "$SETSID_POLL"
  done
  LAUNCHED_START="$(proc_start "$LAUNCHED_PID")"
}
