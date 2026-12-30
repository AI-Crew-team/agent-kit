# shellcheck shell=bash
# shellcheck disable=SC2034  # OWNER_WHY is what the caller reads
# What the owner typed in a Codex, Grok or Antigravity session, as a transcript the kit's guards can read. Source it after
# lib.sh.
#
# claude_agent_above FILE: see below; merge-word and push-guard ask it for a Claude Code session.
# or_tool_above, or_homes_hold PID, or_same_session NAME ID PID: see below; owner-word and lib.sh ask them.
# owner_record TOOL SESSION TRANSCRIPT OUT
#   TOOL is codex, grok or antigravity, SESSION its session id, TRANSCRIPT the session file the hook names (empty: found by
#   the id). Writes the owner's messages to OUT, one record each in the shape owner_texts (lib.sh) counts as typed by a
#   person, the last with the time it was typed (`timestamp`) where the tool or T3 Code records one; a message whose author cannot be told is an empty one, which approves nothing and ends an earlier approval.
#   Exit 1, with the reason in OWNER_WHY, when nothing proves who typed.
#
# A session T3 Code knows: its database says who wrote each message. The owner's are the ones created by the user on web or
#   mobile; an answer to an agent's question is recorded as the user's too, from the server, and counts as unknown. The last
#   message in the tool's own file must be T3's last one: a session resumed outside T3 has messages T3 does not know.
# Any other session is one in a terminal. It counts when
#   - the tool runs in a terminal, with no headless option, and no other agent is above it (its process, or the markers it
#     leaves in the environment): an agent can open a tool in a terminal of its own and type there; and
#   - the session's own record says it was typed: Codex names its client (codex-tui, user), and its history.jsonl holds only
#     what was typed in the terminal, so a message another program put in the session (`codex queue`) is not in it.
#     Antigravity lists typed conversations in history.jsonl and marks headless ones. Grok marks neither, so there the
#     process alone decides.
# A Codex terminal shares one server with the others by default, and the commands run under that server: the record cannot say
#   which terminal typed. So every Codex in a terminal is looked at, and one that an agent opened refuses them all.
#   `codex --no-daemon` runs without that server.
# A later message from another agent in T3 Code leaves the owner's word as it is, the same as in Claude Code: it approves nothing.
# Known limits: an agent that hides or replaces its processes, forges these files, or resumes a typed Grok session headless to add a
#   message to it is not noticed here. T3 Code's own process above the tool is no agent. A Codex, Grok or Antigravity opening
#   prompt that starts with the name of a headless subcommand ("review the diff") reads as a headless run: ps shows no quotes.

readonly OR_CODEX=codex OR_GROK=grok OR_ANTIGRAVITY=antigravity
readonly OR_MARKER_ON=1
readonly OR_NO_SESSION="its session record cannot be read"
readonly OR_NOT_TYPED="its record does not say that a person typed in it"

# The names of the agents' programs, and what makes a run of one headless: a subcommand (its first word, or a word right after
# an option) or an option anywhere in its command line.
readonly OR_AGENTS="claude codex grok agy gemini"
readonly OR_TOOLS="codex grok agy"   # the ones whose sessions the landing tools ask for the owner's word
readonly OR_CODEX_HEADLESS="exec e app-server mcp-server review"
readonly OR_CLAUDE_TERMINAL='"entrypoint":"cli"'
readonly OR_NEVER='(?!)'   # matches nothing: a headless Claude Code run marks its own records
readonly OR_FROM_AGENT="another agent started it"
readonly OR_NO_PROCESSES="the processes above it cannot be read (ps), so nothing shows a terminal"
# ASK_MODE verdict: what the processes above ASK_PID say of the tool ASK_NAMES. above: the nearest agent's name and PID, and the
# PID of the process it started that leads here.
# terminals: the same verdict over every process of the tool that has a terminal, wherever it runs.
readonly OR_PROCESS_PL='
  my ($pid, $names, $subs, $flags) = @ENV{qw(ASK_PID ASK_NAMES ASK_SUBS ASK_FLAGS)};
  my %own = map { $_ => 1 } split " ", $names;
  my %agent = map { $_ => 1 } split " ", $ENV{ASK_AGENTS};
  my %sub = map { $_ => 1 } split " ", $subs;
  die unless %agent && length $flags;
  my %up;
  while (<STDIN>) { $up{$1} = [$2, $3, $4] if /^\s*(\d+)\s+(\d+)\s+(\S+)\s+(.*)$/ }
  # The program name of a command line, and the words after it.
  my $read = sub {
    my @w = split " ", $_[0]; return "" unless @w;
    my $first = shift @w;
    return ("claude", @w) if $first =~ m{/claude/versions/};
    my ($n) = $first =~ m{([^/]+)$}; $n = "" unless defined $n;
    if ($n =~ /^(?:node|bun|deno|python[\d.]*|bash|sh|zsh)$/ && @w && $w[0] !~ /^-/) { ($n) = shift(@w) =~ m{([^/]+)$}; $n = "" unless defined $n; $n =~ s/\.[cm]?js$// }
    return ($n, @w);
  };
  my $headless = sub {
    my $after_option;
    return 1 if grep { /$flags/ } @_;
    for my $w (@_) {
      if ($w =~ /^-/) { $after_option = 1; next }
      return 1 if $sub{$w};
      return 0 unless $after_option;
      $after_option = 0;
    }
    return 0;
  };
  my $verdict = sub {
    my ($found, $left, $bare, %seen);
    for (my $p = $_[0]; $up{$p} && !$seen{$p}++; $p = $up{$p}[0]) {
      my (undef, $tty, $args) = @{$up{$p}};
      my ($n, @w) = $read->($args);
      if ($own{$n} && !$left) {   # the tool, and the wrapper that started it
        if (!$found) { $found = 1; $bare = 1 if $tty =~ /^[?-]/ }
        return "headless" if $headless->(@w);
        next;
      }
      next unless $found;
      $left = 1;
      return "agent" if $agent{$n};
    }
    return $found && !$bare ? "ok" : "terminal";
  };
  if ($ENV{ASK_MODE} eq "above") {
    my %seen; my $below = $pid;
    for (my $p = $pid; $up{$p} && !$seen{$p}++; $p = $up{$p}[0]) {
      my ($n) = $read->($up{$p}[2]);
      print("$n $p $below"), exit if $agent{$n};
      $below = $p;
    }
  } elsif ($ENV{ASK_MODE} eq "terminals") {
    my %got;
    for my $p (keys %up) { my ($n) = $read->($up{$p}[2]); $got{$verdict->($p)} = 1 if $own{$n} && $up{$p}[1] !~ /^[?-]/ }
    print $got{agent} ? "agent" : $got{ok} ? "ok" : "terminal";
  } else { print $verdict->($pid) }'

# or_processes MODE NAMES SUBCOMMANDS OPTIONS: the answer of OR_PROCESS_PL; exit 1 when the processes cannot be read.
or_processes() {
  local table
  table="$(ps -axo pid=,ppid=,tty=,args= 2>/dev/null)" && [ -n "$table" ] || return 1
  ASK_MODE="$1" ASK_PID="$$" ASK_NAMES="$2" ASK_SUBS="$3" ASK_FLAGS="$4" ASK_AGENTS="$OR_AGENTS" perl -e "$OR_PROCESS_PL" <<<"$table"
}

# or_tool_above: prints "NAME PID CHILD" of the nearest process above this one that is Codex, Grok or Antigravity, nothing when there
# is none or a Claude Code session is nearer (it has its own hook). Unlike the tools' variables a command cannot unset it.
# Exit 1 when the processes cannot be read.
or_tool_above() {
  local got
  got="$(or_processes above "" "" "$OR_NEVER")" || return 1
  [ -n "$got" ] && [[ " $OR_TOOLS " == *" ${got%% *} "* ]] || return 0
  printf '%s\n' "$got"
}

# or_homes_hold PID: exit 0 when the folders the session's record is looked for in are those of the tool's own process PID, not
# ones the command set. Where that process cannot be read, only the default folders hold. Else OWNER_WHY.
or_homes_hold() {
  local env="" account name default mine
  [ -z "$1" ] || env=" $(ps eww -o args= -p "$1" 2>/dev/null) "
  [[ "$env" == *" HOME="* ]] || env=""
  account="$(perl -MUser::pwent -e 'print getpwuid($<)->dir')"
  for name in HOME T3CODE_HOME CODEX_HOME GROK_HOME; do
    case "$name" in
      HOME) default="$account" ;;
      T3CODE_HOME) default="$HOME/$LIB_T3_HOME_REL" ;;
      CODEX_HOME) default="$HOME/.codex" ;;
      *) default="$HOME/.grok" ;;
    esac
    mine="${!name:-$default}"
    if [[ "$env" == *" $name="* ]]; then
      [[ "$env" != *" $name=$mine "* ]] || continue
      [ "$mine" != "$default" ] || [[ "$env" != *" $name= "* ]] || continue
    elif [ "$mine" = "$default" ]; then continue
    fi
    OWNER_WHY="$name is not the one this session started with"
    return 1
  done
}

# or_same_session NAME ID PID: exit 0 unless the process PID, which the tool itself started, has another session id than ID in its
# variable NAME, or none: then the command names a session that is not the one it runs in. Else OWNER_WHY. Codex and Antigravity
# give every command the variable; Grok is not seen doing so, so there a missing one says nothing. macOS does not show the variables
# of its own shells: there only the guard hook, which gets the id from the tool, notices it.
or_same_session() {
  local env own
  env=" $(ps eww -o args= -p "$3" 2>/dev/null) "
  if [[ "$env" == *" $1="* ]]; then
    own="${env##*" $1="}"
    [ "${own%% *}" != "$2" ] || return 0
  elif [ "$1" = GROK_SESSION_ID ] || [[ "$env" != *" HOME="* ]]; then return 0
  fi
  OWNER_WHY="$1 is not the one the tool gave this command"
  return 1
}

# claude_agent_above FILE: exit 0, with the reason in OWNER_WHY, when another agent started the Claude Code session of
# transcript FILE in a terminal of its own: it records what that agent types as typed by a person. The same when the processes
# cannot be read. Only a session in a terminal is looked at (T3 Code's database says who wrote its messages), and T3 Code or a
# shell above it is no agent.
claude_agent_above() {
  local verdict
  [ -r "$1" ] && [ "$(grep -oE '"entrypoint": ?"[^"]*"' "$1" | tail -n 1 | tr -d ' ')" = "$OR_CLAUDE_TERMINAL" ] || return 1
  OWNER_WHY="$OR_FROM_AGENT"
  [ -z "${CODEX_THREAD_ID:-}${CODEX_SANDBOX:-}${GROK_SESSION_ID:-}${ANTIGRAVITY_CONVERSATION_ID:-}" ] || return 0
  verdict="$(or_processes verdict claude "" "$OR_NEVER")" || { OWNER_WHY="$OR_NO_PROCESSES"; return 0; }
  [ "$verdict" = agent ]
}

# or_typed_here TOOL FILE: exit 0 when the tool above this process runs in a terminal of a person's, else OWNER_WHY.
or_typed_here() {
  local names subs="" flags="$OR_NEVER" foreign="" mode=verdict verdict
  case "$1" in
    "$OR_CODEX") names=codex subs="$OR_CODEX_HEADLESS"
      ! or_codex_from "$2" "$OR_CODEX_SHARED" || mode=terminals
      foreign="${GROK_SESSION_ID:-}${ANTIGRAVITY_CONVERSATION_ID:-}" ;;
    "$OR_GROK") names=grok subs=agent flags='^(?:-p|--single|--print|--prompt)'
      foreign="${CODEX_THREAD_ID:-}${CODEX_SANDBOX:-}${ANTIGRAVITY_CONVERSATION_ID:-}" ;;
    *) names="agy antigravity" flags='^(?:-p|--print|--prompt)'
      foreign="${CODEX_THREAD_ID:-}${CODEX_SANDBOX:-}${GROK_SESSION_ID:-}" ;;
  esac
  [ "${CLAUDECODE:-}" != "$OR_MARKER_ON" ] || foreign=1
  if [ -n "$foreign" ]; then OWNER_WHY="it was started from inside another agent's session"; return 1; fi
  if ! verdict="$(or_processes "$mode" "$names" "$subs" "$flags")"; then OWNER_WHY="$OR_NO_PROCESSES"; return 1; fi
  case "$mode $verdict" in
    *" ok") return 0 ;;
    "terminals agent") OWNER_WHY="another agent has Codex open in a terminal, and Codex shares one server between terminals, so the kit cannot tell them apart. Close that one, or start yours with codex --no-daemon" ;;
    *" agent") OWNER_WHY="$OR_FROM_AGENT" ;;
    *" headless") OWNER_WHY="its command line reads as a headless run. If you opened it with a prompt that starts with a subcommand's name, such as \"review\", open it without one and type the prompt there" ;;
    *) OWNER_WHY="it does not run in a terminal" ;;
  esac
  return 1
}

# or_codex_from FILE SOURCE: exit 0 when a person's Codex terminal wrote FILE through SOURCE: its own process, or the server
# the terminals share.
readonly OR_CODEX_ALONE=cli OR_CODEX_SHARED=vscode
or_codex_from() {
  head -n 1 "$1" | jq -e -s --arg s "$2" 'length == 1 and (.[0] | .type == "session_meta" and .payload.originator == "codex-tui" and .payload.source == $s and .payload.thread_source == "user")' >/dev/null 2>&1
}

# or_codex_typed SESSION TEXTS: exit 0 when the last of TEXTS (or_messages) was typed in the terminal: it is the last one
# history.jsonl has for the session, no unreadable line comes after it, and the session holds it no more often than the history
# does. Else OWNER_WHY.
or_codex_typed() {
  local verdict
  # The texts reach jq as a stream: a long history is more than one argument of a program may be.
  verdict="$(jq -nRr --arg i "$1" --slurpfile all <(printf '%s' "$2") '
    $all[0] as $own | def flat: gsub("\\s+"; " ") | gsub("^ | $"; "");
    [inputs | select(test("\\S")) | (try fromjson catch null)
      | if type != "object" or (.session_id | type) != "string" then null
        else select(.session_id == $i) | if (.text | type) == "string" then (.text | flat) else null end end] as $lines
    | ($lines | map(strings)) as $typed
    | ($own | map(flat)) as $own | ($own | last) as $t
    | if $typed == [] then "none" elif ($lines | last) == null then "cut" elif $t == ($typed | last) and ([$own[] | select(. == $t)] | length) <= ([$typed[] | select(. == $t)] | length) then "ok"
      else "other" end' "${CODEX_HOME:-$HOME/.codex}/history.jsonl" 2>/dev/null)" || verdict=none
  case "$verdict" in
    ok) return 0 ;;
    none) OWNER_WHY="Codex's history.jsonl has nothing typed in this session (is history.persistence off?)" ;;
    cut) OWNER_WHY="Codex's history.jsonl has a line after its last message that cannot be read. Type the message again" ;;
    *) OWNER_WHY="its last message is not the last one Codex's history.jsonl has, so it was not typed in the terminal" ;;
  esac
  return 1
}

# or_codex_time SESSION FILE: when the last typed message of a Codex terminal session was typed, in UTC: the rollout's
# `timestamp`, else history.jsonl's `ts` (seconds); nothing when neither has one.
or_codex_time() {
  local at
  at="$(jq -nRr 'last(inputs | fromjson? | objects | select(.type == "response_item") | select(.payload.type == "message" and .payload.role == "user")
      | select(any(.payload.internal_chat_message_metadata_passthrough.content_item_kinds[]?; . == "user.text"))) | .timestamp | strings' "$2" 2>/dev/null)"
  [ -n "$at" ] || at="$(jq -nRr --arg i "$1" 'last(inputs | fromjson? | objects | select(.session_id == $i)) | .ts | numbers | todate' "${CODEX_HOME:-$HOME/.codex}/history.jsonl" 2>/dev/null)"
  printf '%s' "$at"
}

# The <timestamp> Grok writes before a typed message, "Saturday, Dec 26, 2026, 9:22 PM (UTC+2)", as UTC. It has minutes only,
# so the last second of that minute, or a quick answer would read as made after the word. Nothing for another form.
readonly OR_GROK_TIME_PL='
  use Time::Local qw(timegm);
  my %month; @month{qw(Jan Feb Mar Apr May Jun Jul Aug Sep Oct Nov Dec)} = (0 .. 11);
  my ($MINUTE, $HOUR, $NOON, $LAST_SECOND, $CENTURY) = (60, 3600, 12, 59, 1900);
  local $/; my $stamp = <STDIN> // "";
  my ($mon, $day, $year, $h, $m, $half, $sign, $oh, $om) = $stamp =~
    /\A\w+, (\w{3}) (\d{1,2}), (\d{4}), (\d{1,2}):(\d{2}) ([AP])M \(UTC(?:([+-])(\d{1,2})(?::(\d{2}))?)?\)\s*\z/ or exit;
  exit unless defined $month{$mon} && $h >= 1 && $h <= $NOON && $m < $MINUTE;
  $h = $h % $NOON + ($half eq "P" ? $NOON : 0);
  my $at = eval { timegm($LAST_SECOND, $m, $h, $day, $month{$mon}, $year) } // exit;
  $at -= ($sign eq "-" ? -1 : 1) * ($oh * $HOUR + ($om // 0) * $MINUTE) if defined $sign;
  my @t = gmtime $at;
  printf "%04d-%02d-%02dT%02d:%02d:%02dZ", $t[5] + $CENTURY, $t[4] + 1, $t[3], $t[2], $t[1], $t[0];'

# or_grok_time FILE: when the last typed message of a Grok terminal session was typed, in UTC, or nothing.
or_grok_time() {
  jq -nRr 'last(inputs | fromjson? | objects | select(.role == "user")) | .message.content?
    | if type == "string" then . elif type == "array" then ([.[] | .text? // empty | strings] | join("\n")) else "" end
    | capture("\\A<timestamp>(?<s>[^<]*)</timestamp>") | .s' "$1" 2>/dev/null | perl -e "$OR_GROK_TIME_PL" 2>/dev/null
}

# or_file TOOL SESSION TRANSCRIPT: prints the session file, exit 1 when there is none or it is another session's.
or_file() {
  local tool="$1" id="$2" file="$3" root state places
  if [ -z "$file" ]; then
    case "$tool" in
      "$OR_CODEX") root="${CODEX_HOME:-$HOME/.codex}"; file="$(find "$root/sessions" "$root/archived_sessions" -type f -name "rollout-*-$id.jsonl" 2>/dev/null | head -n 1)" ;;
      "$OR_GROK") file="$(find "${GROK_HOME:-$HOME/.grok}/agent-host/projects" -type f -name "$id.jsonl" 2>/dev/null | head -n 1)" ;;
      *) places=("$HOME/.gemini/antigravity-cli/brain/$id")
        for state in $LIB_T3_STATES; do places+=("${T3CODE_HOME:-$HOME/$LIB_T3_HOME_REL}/$state/$LIB_T3_PROVIDER_PATH"/*/antigravity-acp/brain/"$id"); done
        file="$(find "${places[@]}" -type f -name transcript.jsonl 2>/dev/null | head -n 1)" ;;
    esac
  fi
  case "$file" in *"$id"*) ;; *) return 1 ;; esac
  # Antigravity cuts long messages in the short file.
  if [ "$tool" = "$OR_ANTIGRAVITY" ] && [ -r "${file%.jsonl}_full.jsonl" ]; then file="${file%.jsonl}_full.jsonl"; fi
  [ -f "$file" ] && [ -r "$file" ] || return 1
  printf '%s\n' "$file"
}

# or_messages TOOL FILE: a JSON array of the texts of the user messages in the tool's own file. "" stands for one of an unknown
# shape and for a line that cannot be read: it approves nothing and ends an earlier approval. Codex records its own context as
# user messages too, each part with a kind such as "environments.environment_context": those are left out. Grok marks the end of a
# turn with a record that has a type and no author: that is no message.
or_messages() {
  case "$1" in
    "$OR_CODEX") jq -nRc '[inputs | select(test("\\S")) | (try fromjson catch null)
        | if type != "object" or (.type | type) != "string" then "" else
            select(.type == "response_item") | .payload | if type != "object" then "" else
              if (.type | type) != "string" or (.type == "message" and (.role | type) != "string") then "" else
              select(.type == "message" and .role == "user") | .content as $c
              | (.internal_chat_message_metadata_passthrough | objects | .content_item_kinds | arrays) // [] | . as $k
              | if $k == [] or ($c | type) != "array" or ($k | length) != ($c | length) then ""
                elif all($k[]; type == "string" and test("^[a-z0-9_]+\\.") and (startswith("user.") | not)) then empty
                else [range(0; $k | length) | select($k[.] == "user.text") | $c[.].text? | strings | select(length > 0)] | join("\n") end
              end
            end
          end]' "$2" ;;
    "$OR_GROK") jq -nRc '[inputs | select(test("\\S")) | (try fromjson catch null)
        | if type != "object" or ((.role | type) != "string" and ((.type | type) != "string" or has("message"))) then "" else select(.role == "user")
          | (.message.content? | if type == "string" then . elif type == "array" then ([.[] | .text? // empty | strings] | join("\n")) else "" end)
          | (capture("\\A<timestamp>[^<]*</timestamp>\\n<user_query>\\n(?<t>[\\s\\S]*)\\n</user_query>\\s*\\z") // {t: ""}) | .t end]' "$2" ;;
    *) jq -nRc '[inputs | select(test("\\S")) | (try fromjson catch null)
        | if type != "object" or (.type | type) != "string" then "" else select(.type == "USER_INPUT")
          | if .source == "USER_EXPLICIT" then ((.content | strings) // "") else "" end
          | (capture("\\A\\s*<USER_REQUEST>\\n(?<t>[\\s\\S]*)\\n</USER_REQUEST>") // {t: ""}) | .t end]' "$2" ;;
  esac 2>/dev/null
}

# or_says_typed TOOL SESSION FILE: exit 0 when the session's own record says a person's terminal wrote it.
or_says_typed() {
  local root
  case "$1" in
    "$OR_CODEX") or_codex_from "$3" "$OR_CODEX_ALONE" || or_codex_from "$3" "$OR_CODEX_SHARED" ;;
    "$OR_GROK") return 0 ;;
    *) root="${3%/brain/*}"
      jq -e -s --arg i "$2" 'length == 1 and (.[0] | .conversations[$i].summary | type == "object" and .Headless != true)' "$root/cache/conversation_metadata.json" &&
        jq -nRe --arg i "$2" 'any(inputs | fromjson? | objects; .conversationId == $i)' "$root/history.jsonl" ;;
  esac >/dev/null 2>&1
}

# or_t3_rows SESSION: a JSON object {known, rows: [{row, by, from, text}]} from T3's database, oldest first (a thread with
# no message gives a row of nulls, dropped here; a message without an author stays and counts as unknown); exit 1 when it is there
# and cannot be read. No database is a session T3 does not know. T3 has a database per state (userdata, dev): the one that knows
# the session answers. Two that know it are no answer, and neither is one next to another that cannot be read: that one may know
# a later message.
or_t3_rows() {
  local state one found=""
  for state in $LIB_T3_STATES; do
    one="$(or_t3_state_rows "$state" "$1")" || return 1
    [ "$(jq -r .known <<<"$one")" = true ] || continue
    [ -z "$found" ] || return 1
    found="$one"
  done
  if [ -n "$found" ]; then printf '%s\n' "$found"; return 0; fi
  printf '{"known":false,"rows":[]}\n'
}
or_t3_state_rows() {   # or_t3_state_rows STATE SESSION
  local db="${T3CODE_HOME:-$HOME/$LIB_T3_HOME_REL}/$1/${LIB_T3_DB_REL##*/}" rows
  [ -e "$db" ] || { printf '{"known":false,"rows":[]}\n'; return 0; }
  rows="$(sqlite3 -readonly -cmd ".timeout $LIB_T3_BUSY_MS" "$db" "
    SELECT json_object('row', m.rowid, 'by', json_extract(m.payload_json, '\$.createdBy'), 'from', json_extract(m.payload_json, '\$.creationSource'),
        'text', json_extract(m.payload_json, '\$.text'), 'at', m.created_at)
    FROM (SELECT DISTINCT json_extract(payload_json, '\$.appThreadId') AS thread FROM orchestration_v2_projection_provider_threads
          WHERE json_extract(payload_json, '\$.nativeThreadRef.nativeId') = '$2') s
    LEFT JOIN orchestration_v2_projection_messages m ON m.thread_id = s.thread AND m.role = 'user'
    ORDER BY m.created_at, m.rowid;" 2>/dev/null)" || return 1
  jq -sc '{known: (length > 0), rows: map(select(.row != null))}' <<<"$rows"
}

owner_record() {   # owner_record TOOL SESSION TRANSCRIPT OUT
  local tool="$1" id="$2" out="$4" file own t3 texts at=""
  OWNER_WHY="$OR_NO_SESSION"
  case "$tool" in "$OR_CODEX"|"$OR_GROK"|"$OR_ANTIGRAVITY") ;; *) return 1 ;; esac
  [[ "$id" =~ $LIB_T3_SESSION_ID ]] || return 1
  file="$(or_file "$tool" "$id" "$3")" || return 1
  case "$file" in */subagents/*) OWNER_WHY="it is a subagent's session, which no person types in"; return 1 ;; esac
  own="$(or_messages "$tool" "$file")" && [ -n "$own" ] || return 1
  t3="$(or_t3_rows "$id")" || { OWNER_WHY="T3 Code's database cannot be read, so nothing says who wrote its messages"; return 1; }
  if [ "$(jq -r .known <<<"$t3")" = true ]; then
    texts="$(jq -c --slurpfile all <(printf '%s' "$own") '
      $all[0] as $own | def flat: gsub("\\s+"; " ") | gsub("^ | $"; "");
      def bare: sub("\\A\\s*<t3_code_instructions[\\s\\S]*?</t3_code_instructions>"; "") | flat;
      (.rows | last) as $r | (($own | last) // "" | bare) as $o | (($r.text // "") | flat) as $t
      | if $r == null or ($o != $t and (($o | startswith("[T3 Code: the agent in T3 thread ") and endswith($t)) | not)) then null
        else [.rows[] | select(.by != "agent") | if .by == "user" and (.from == "web" or .from == "mobile") then (.text // "") else "" end] end' <<<"$t3")" || return 1
    if [ "$texts" = null ]; then OWNER_WHY="its last message is not the last one T3 Code knows: it was written outside T3 Code, or has not arrived yet"; return 1; fi
    at="$(jq -r '[.rows[] | select(.by != "agent")] | last | select(.by == "user" and (.from == "web" or .from == "mobile")) | .at // empty' <<<"$t3")"
  else
    or_says_typed "$tool" "$id" "$file" || { OWNER_WHY="$OR_NOT_TYPED"; return 1; }
    or_typed_here "$tool" "$file" || return 1
    [ "$tool" != "$OR_CODEX" ] || or_codex_typed "$id" "$own" || return 1
    texts="$own"
    [ "$tool" != "$OR_CODEX" ] || at="$(or_codex_time "$id" "$file")"
    [ "$tool" != "$OR_GROK" ] || at="$(or_grok_time "$file")"
  fi
  if [ "$texts" = "[]" ]; then OWNER_WHY="the owner typed nothing in it"; return 1; fi
  # A command typed at the start of a message ("/auto-ship 12", in Codex "$auto-ship 12") is recorded as Claude Code records one.
  jq -c --arg at "$at" 'length as $n | to_entries[] | .key as $k | .value | (capture("\\A\\s*[/$](?<n>[A-Za-z0-9:_-]+)(?:\\s+(?<a>[\\s\\S]*))?\\z") // null) as $c
    | {type: "user", origin: {kind: "human"}, message: {role: "user", content:
        (if $c == null then . else "<command-name>/\($c.n)</command-name>\n<command-args>\($c.a // "")</command-args>" end)}}
      + (if $k == $n - 1 and $at != "" then {timestamp: $at} else {} end)' <<<"$texts" >"$out" || return 1
}
