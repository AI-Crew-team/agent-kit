# shellcheck shell=bash
# shellcheck disable=SC2034,SC2154  # run.sh and review.sh read what this sets, and it reads run.sh's constants
# merge-word's third question, asked only when the two others refused: did the owner approve this before, and does that still
# hold? run.sh sources it, after request.sh and review.sh. It reads the transcript again on each call and keeps no state.
#
# What the owner approved stays approved for those requests at those commits:
#   - "yes" (or numbered answers, or "yes to all") to the agent's question directly before it (asks.pl says which shapes
#     count). The commit is the one recorded by the time the question was sent, never a later record.
#   - a "merge" the owner typed that is no longer the latest message: what it names, or, for a bare one, what the question
#     before it named. Never a request that came up afterwards.
# It ends when a later message takes it back (asks.pl, takes_back), when a message's author cannot be told, or when the
# head changes. A question or a message about something else leaves it.
#
# The question and its time are in a Claude Code transcript (also in T3 Code). The records written for Codex, Grok and
# Antigravity hold the owner's messages only, so there nothing is kept past the latest message.

readonly ASKS_READER=asks.pl
readonly GRANT_STRICT=strict
readonly GRANT_WORD=word
readonly GRANT_DENIED_ALL='*'
# What asks.pl names for a message that answered a question and holds something unread: no request has this number.
readonly GRANT_NOTHING=0
readonly GRANT_STRICT_FLAG=--strict
# The key in GRANT_SINCE of what was typed since the last question, for a bare "merge".
readonly GRANT_BARE_SINCE=bare

# One line per owner event of the transcript, as asks.pl reads them: the owner's messages (owner_marks), each with the
# agent's message directly before it, the answers picked in AskUserQuestion, and interrupts.
# shellcheck disable=SC2016  # jq variables
readonly GRANT_EVENTS_JQ='
  def clean: gsub("[\u0000-\u0009\u000b-\u001f]"; " ") | gsub("\n"; "\u001e");
  def blocks: (.message.content? | if type == "array" then . elif type == "string" then [{type: "text", text: .}] else [] end);
  def talk: (.type == "user" or .type == "assistant") and .isSidechain != true;
  def spoke: .type == "assistant" and .isSidechain != true and .isApiErrorMessage != true;
  def queued: .type == "attachment" and .attachment.type == "queued_command" and .isSidechain != true;
  # The text blocks of the agent turn that ends right before record $i: nothing when anything else is between.
  def asked($all; $i):
    {j: ($i - 1), texts: [], done: false}
    | until(.done or .j < 0;
        $all[.j] as $r
        | if ($r | queued) then .done = true
          elif ($r | talk) | not then .j -= 1
          elif $r.type != "assistant" or $r.isApiErrorMessage == true or any($r | blocks[]; .type == "tool_use") then .done = true
          else .texts = ([$r | blocks[] | select(.type == "text") | {text, at: ($r.timestamp // ""), cwd: ($r.cwd // "")}] + .texts)
            | .j -= 1
          end)
    | .texts;
  . as $all
  | (reduce ($all[] | select(.type == "assistant") | blocks[] | select(.type == "tool_use" and .name == "AskUserQuestion") | .id) as $id ({}; .[$id] = true)) as $picks
  | (reduce owner_marks($t3[0])[] as $m ({}; .["\($m.i)"] = $m)) as $marks
  | range(0; $all | length) as $i
  | $all[$i] as $r
  | if $marks["\($i)"] then
      $marks["\($i)"] as $m | asked($all; $i) as $a
      | ["m", ($m.at // ""), ($r.cwd // ""), ($a[0].at // ""), ($a[-1].cwd // ""), ($m.text | clean), ([$a[].text] | join("\n") | clean), ($i | tostring)]
    elif ($r | spoke) then ($r | blocks[] | select(.type == "text") | ["t", ($r.timestamp // ""), ($r.cwd // ""), "", "", (.text | clean), ""])
    elif $r.type == "user" and $r.isSidechain != true then
      ($r | blocks[]
        | if .type == "tool_result" and $picks[.tool_use_id // ""] then
            ["a", "", "", "", "", ([(.content | if type == "array" then [.[] | .text? // ""] | join("\n") else . // "" end) | scan("=\"([^\"]*)\"") | .[0]] | join(". ") | clean), ""]
          elif .type == "text" and (.text | startswith("[Request interrupted by user")) then ["i", "", "", "", "", (.text | clean), ""]
          else empty end)
    else empty end
  | join("\u001f")'

grant_events() {   # grant_events TRANSCRIPT
  jq -nR --argjson early "$LIB_T3_EARLY_S" --slurpfile t3 <(t3_authors "$1") "$LIB_OWNER_JQ
    [inputs | fromjson? | select(type == \"object\")] | $GRANT_EVENTS_JQ" -r "$1" 2>/dev/null
}

# grants_read TRANSCRIPT NAMES: fills GRANTS with one line per approved name, "kind<US>time<US>folder<US>name", GRANT_DENIED
# GRANT_ASKED with what the question before a bare latest "merge" named, GRANT_SAID with the latest words about a merge that are no approval, and GRANT_NOTE with why the latest message's yes counts for nothing.
grants_read() {
  local transcript="$1" names="$2" events rows row type a b c d e text named name one folder denied="" latest=1
  GRANTS="" GRANT_NOTE="" GRANT_ASKED="" GRANT_ASKED_AT="" GRANT_SAID="" GRANT_LATER="" GRANT_SINCE="" GRANT_SCOPED=""
  local bare="" asked="" cover="" where="" since="" latest_at="" typed=""
  GRANT_BARE="" GRANT_GONE="" GRANT_WORD_AT="" GRANT_UNBOUND=""
  [ -n "$transcript" ] && [ -r "$transcript" ] || return 0
  events="$(grant_events "$transcript")" || return 1
  [ -n "$events" ] || return 0
  rows="$(ASKS_BRANCHES="$names" perl "$HERE/$ASKS_READER" <<<"$events")" || return 1
  while IFS= read -r row; do
    [ -n "$row" ] || continue
    IFS="$UNIT_SEP" read -r type a b c d e text <<<"$row"
    case "$type" in
      N) GRANT_NOTE="$a" ;;
      S)
        # Only words that are no approval are quoted: a read one has its own reason.
        # shellcheck disable=SC2086  # the branch names are separate arguments
        (APPROVE_ITEMS=owner_order_items; named_requests "$a" $names >/dev/null) || GRANT_SAID="$a" ;;
      D) denied="$denied$a"$'\n' ;;
      T) GRANT_LATER="$GRANT_LATER$a ; " ;;
      Q) where="$a" asked="$b" cover="$c" GRANT_GONE="$d" since="$e$text" ;;
      G) grant_add "$GRANT_STRICT" "$a" "$b" "$c" "$denied" ;;
      C)
        # a: time of the word, b: of the question, c: the message's folder, d: the question's, e: what the question named,
        # then the record index of the message and its text. Names the owner typed keep that index in their kind.
        typed="${text%%"$UNIT_SEP"*}" text="${text#*"$UNIT_SEP"}"
        if [ "$e" = "$REQUEST_NAMED$GRANT_NOTHING" ]; then
          [ -z "$latest" ] || GRANT_ASKED="$e" GRANT_ASKED_AT="$d" GRANT_SCOPED=1 latest=""
          continue
        fi
        text="${text//$'\x1e'/$'\n'}"
        # shellcheck disable=SC2086  # the branch names are separate arguments
        named="$(APPROVE_ITEMS=owner_order_items; named_requests "$text" $names)" || continue
        if [ -n "$latest" ]; then
          latest_at="$a"
          if [ -z "$named" ]; then bare=1
          else
            # A number that was asked about means that request: the linked one, or that of the repository it was asked in.
            GRANT_ASKED="$(asked_only "$named" "$e")" GRANT_ASKED_AT="$d"
            [ -z "$GRANT_ASKED" ] || GRANT_SCOPED=1
          fi
        fi
        latest=""
        if [ -n "$named" ]; then
          while IFS= read -r name; do
            [ -n "$name" ] || continue
            # A number that was asked about means the repository it was asked in, also once the order is an older one.
            one="$(asked_as "$name" "$e")"; folder="$c"
            case " $e " in *" $one "*) folder="$d" ;; esac
            grant_add "$GRANT_WORD$typed" "$a" "$folder" "$one" "$denied"
          done <<<"$named"
        else
          for name in $e; do grant_add "$GRANT_WORD" "$a" "$d" "$name" "$denied"; done
          # A bare word also loses what was named, by branch or item, since the question.
          [ -z "$since" ] || GRANT_SINCE="$GRANT_SINCE$a$UNIT_SEP$since"$'\n'
        fi ;;
    esac
  done <<<"$rows"
  GRANT_BARE="$bare"
  # A number without a link, asked from outside every repository, says no request.
  case " $cover" in *" $REQUEST_NAMED"*) repo_dir "$where" >/dev/null || GRANT_UNBOUND=1 ;; esac
  if [ -n "$bare" ] && [ -n "$asked" ]; then GRANT_ASKED="${cover// /$'\n'}" GRANT_ASKED_AT="$where" GRANT_SCOPED=1; fi
  # What was asked about counts at the time of the message that named it, also under the latest word.
  [ -z "$GRANT_SCOPED" ] || GRANT_WORD_AT="$latest_at"
  [ -z "$bare" ] || [ -z "$since" ] || GRANT_SINCE="$GRANT_SINCE$GRANT_BARE_SINCE$UNIT_SEP$since"$'\n'
}

# NAMED with each number as the request asked about, when every one of them was asked about, else nothing.
asked_only() {   # asked_only NAMED ASKED
  local name one out=""
  while IFS= read -r name; do
    one="$(asked_as "$name" "$2")"
    case " $2 " in *" $one "*) out="$out$one"$'\n' ;; *) return 0 ;; esac
  done <<<"$1"
  printf '%s' "${out%$'\n'}"
}

# A number the owner typed ("!12", "#12") is the request the question linked under that number, when it linked only one.
asked_as() {   # asked_as NAME ASKED
  local one found="" count=0
  case "${1#"$REQUEST_NAMED"}" in ''|*[!0-9]*) printf '%s' "$1"; return 0 ;; esac
  for one in $2; do
    case "$one" in "$LINK_PREFIX"*"#${1#"$REQUEST_NAMED"}") [ "$one" = "$found" ] || count=$((count + 1)); found="$one" ;; esac
  done
  if [ "$count" = 1 ]; then printf '%s' "$found"; else printf '%s' "$1"; fi
}

# grant_add KIND TIME FOLDER NAME DENIED: keeps the name, unless a later message held it back.
grant_add() {
  local number="${4##*[#-]}" line item=""
  [ -n "$2" ] && [ -n "$4" ] || return 0
  case "$4" in "$REQUEST_NAMED"*|"$LINK_PREFIX"*) ;; *) item=1 ;; esac
  while IFS= read -r line; do
    [ -n "$line" ] || continue
    if [ "$line" = "$GRANT_DENIED_ALL" ]; then [ -z "$item" ] || return 0; continue; fi
    [ "${line##*[#-]}" = "$number" ] || continue
    # A held link is that request; a held number is every request of that number.
    case "$line$4" in "$LINK_PREFIX"*"$LINK_PREFIX"*) [ "$line" = "$4" ] || continue ;; esac
    return 0
  done <<<"$5"
  [ -z "$GRANT_LATER" ] || GRANT_SINCE="$GRANT_SINCE$2$UNIT_SEP$GRANT_LATER"$'\n'
  GRANTS="$GRANTS$1$UNIT_SEP$2$UNIT_SEP$3$UNIT_SEP$4"$'\n'
}

# Exit 0 when a message after the approval of time AT names the branch, or the tracker item, recorded for the request REF
# of folder DIR. Only the folder a command runs in has those records, so it is asked there and not while reading.
named_since() {   # named_since AT DIR REF
  local store file branch word number later=""
  while IFS="$UNIT_SEP" read -r word branch; do [ "$word" != "$1" ] || later="$later$branch ; "; done <<<"$GRANT_SINCE"
  [ -n "$later" ] && number="$(request_number "$3")" && [ -n "$number" ] && store="$(repo_dir "$2")" || return 1
  while IFS= read -r file; do
    branch="${file#"$store/$LIB_REVIEWED_SUBDIR/"}"; branch="${branch%.jsonl}"
    jq -enR --arg n "$number" 'any(inputs | fromjson? | objects; (.cr // "" | tostring | capture("(?<n>[0-9]+)/?$").n) == $n)' "$file" >/dev/null 2>&1 || continue
    word="$(item_from_name "$branch")" || word=""
    case "$word" in *[A-Za-z]*) ;; *) word="" ;; esac
    ! grep -qiwF -e "$branch" ${word:+-e "$word"} <<<"$later" || return 0
  done < <(find "$store/$LIB_REVIEWED_SUBDIR" -type f -name '*.jsonl' 2>/dev/null)
  return 1
}

repo_dir() { git -C "$1" rev-parse --path-format=absolute --git-common-dir 2>/dev/null; }

# The names of the grants of one kind, time and folder that hold in the repository of folder DIR. A request number means
# the repository the question (or the word) was in; a link says its own; an item id is the project's.
grant_names() {   # grant_names KIND TIME FOLDER DIR
  local kind at folder name here="" there=""
  [ -z "$3" ] || there="$(repo_dir "$3")" || there=""
  [ -z "$4" ] || [ "$4" = "$UNKNOWN" ] || here="$(repo_dir "$4")" || here=""
  while IFS="$UNIT_SEP" read -r kind at folder name; do
    [ "$kind$UNIT_SEP$at$UNIT_SEP$folder" = "$1$UNIT_SEP$2$UNIT_SEP$3" ] || continue
    case "$name" in "$LINK_PREFIX"*) ;; *) { [ -n "$here" ] && [ "$here" = "$there" ]; } || continue ;; esac
    printf '%s\n' "$name"
  done <<<"$GRANTS"
}

grant_keys() { cut -d "$UNIT_SEP" -f1-3 <<<"$GRANTS" | grep . | sort -u; }

# GRANT_SEEN: set when some grant names what this merges, whatever its commit says. GRANT_WHY: why its commit is not covered.
merge_granted() {   # merge_granted KIND REF REPO RUNS_IN PIN
  local dir="$4" key kind at folder named out said
  [ -n "$dir" ] || dir="$MW_CWD"
  [ "$2" != "$UNKNOWN" ] && ! from_long_lived "$dir" "$2" "$6" || return 1
  while IFS= read -r key; do
    [ -n "$key" ] || continue
    IFS="$UNIT_SEP" read -r kind at folder <<<"$key"
    named="$(grant_names "$kind" "$at" "$folder" "$dir")"
    # A yes, and a bare word for what the question named, carry no index: they approve the agent's question, not a number.
    said="${kind#"$GRANT_WORD"}"
    [ "$said" != "$kind" ] || said=""
    [ -n "$named" ] || continue
    if [ -n "$said" ]; then typed_merge_named "$said" "$named" "$2" "$4" "$3" "$4" || continue
    else merge_named "$named" "$2" "$4" "$3" || continue; fi
    # The project's own merge command with no request could land any recorded branch: no approval of a request covers that.
    { [ -n "$2" ] || [ "$1" != "$KIND_OWN" ]; } || continue
    ! named_since "$at" "$dir" "${2:-$(reviewed_request "$dir" "$(branch_of "$dir")")}" || continue
    GRANT_SEEN=1
    out="$(REVIEW_GRANT=1; REVIEW_STRICT="$([ "$kind" = "$GRANT_STRICT" ] && echo "$GRANT_STRICT_FLAG")"; merge_review "$1" "$2" "$3" "$4" "$5" "$at")" || return 1
    [ -n "$out" ] || return 0
    GRANT_WHY="$out"
  done < <(grant_keys)
  return 1
}

# The request the reviewed record of BRANCH links, when the branch has no request record.
reviewed_request() {   # reviewed_request DIR BRANCH
  local file
  file="$(repo_dir "$1")/$LIB_REVIEWED_SUBDIR/$2.jsonl"
  [ -f "$file" ] || return 0
  jq -nRr 'last(inputs | fromjson? | objects | .cr // empty) // empty' "$file"
}

# A release request comes from a long-lived branch, and a release takes the word in the latest message, as before.
# Exit 0 when request NUMBER or branch REF of folder DIR is such a one.
from_long_lived() {   # from_long_lived DIR REF NAMES
  local dir="$1" ref="$2" store file branch number names
  names="$3 $(project_branches "$dir")"
  store="$(repo_dir "$dir")/$LIB_REVIEWED_SUBDIR"
  number=""; [ -z "$ref" ] || number="$(request_number "$ref")"
  if [ -z "$ref" ]; then branch="$(branch_of "$dir")" || return 1; is_long_lived "$branch" "$names"; return; fi
  if [ -z "$number" ]; then is_long_lived "$ref" "$names"; return; fi
  while IFS= read -r file; do
    [ -n "$file" ] || continue
    branch="${file#*/"$LIB_REQUESTS_SUBDIR/"}"
    ! is_long_lived "${branch%.json}" "$names" || return 0
  done < <(request_records "$dir" "$number")
  [ -d "$store" ] || return 1
  while IFS= read -r file; do
    jq -enR --arg n "$number" 'any(inputs | fromjson? | objects; (.cr // "" | tostring | capture("(?<n>[0-9]+)/?$").n) == $n)' "$file" >/dev/null 2>&1 || continue
    branch="${file#"$store/"}"
    ! is_long_lived "${branch%.jsonl}" "$names" || return 0
  done < <(find "$store" -type f -name '*.jsonl')
  return 1
}

project_branches() {   # project_branches DIR: every environment's branch the folder's project names
  (cd "$1" 2>/dev/null && project_key '[.environments | objects | .[] | objects | .branch | strings] | join(" ")') 2>/dev/null
}

is_long_lived() {   # is_long_lived BRANCH NAMES
  local one
  case "$1" in release/*) return 0 ;; esac
  for one in $LIB_RELEASE_SOURCES $2; do [ "$one" != "$1" ] || return 0; done
  return 1
}

# Exit 0 when a merge or a land goes beyond what the latest bare "merge" covers (GRANT_ASKED), or is of a request the owner
# took back. What the hook cannot tie to a request (a variable for its number, a branch with no linked record) is beyond.
beyond_question() {   # beyond_question MERGES LANDINGS
  local kind ref repo runs_in dir rewritten
  [ -n "$GRANT_SCOPED$GRANT_GONE$GRANT_SINCE" ] || return 1
  while IFS="$UNIT_SEP" read -r kind ref _ repo runs_in _; do
    [ -n "$kind" ] || continue
    [ "$ref" != "$UNKNOWN" ] || return 0
    dir="${runs_in:-$MW_CWD}"
    [ -n "$ref" ] || ref="$(reviewed_request "$dir" "$(branch_of "$dir")")"
    covered "$dir" "$ref" "$runs_in" "$repo" || return 0
  done <<<"$1"
  while IFS="$UNIT_SEP" read -r kind dir _ rewritten; do
    [ -n "$kind" ] || continue
    # A line that changes the branch or the folder before it lands may land anything.
    [ "$rewritten" != 1 ] && [ "$dir" != "$UNKNOWN" ] && in_repository "$dir" || { [ -z "$GRANT_SCOPED" ] && continue; return 0; }
    covered "$dir" "$(reviewed_request "$dir" "$(branch_of "$dir")")" "$dir" "" || return 0
  done <<<"$2"
  return 1
}

# By its number, or by the branch or item a later message named; and in the scope of the word, where it has one.
covered() {   # covered DIR REF RUNS_IN REPO
  local number="" asked
  [ -z "$2" ] || number="$(request_number "$2")"
  [ -z "$number" ] || [[ " $GRANT_GONE " != *" $number "* ]] || return 1
  [ -z "$2" ] || ! named_since "$GRANT_BARE_SINCE" "$1" "$2" || return 1
  [ -n "$GRANT_SCOPED" ] || return 0
  asked="$(asked_in "$1")"
  [ -n "$2" ] && [ -n "$asked" ] && merge_named "$asked" "$2" "$3" "$4"
}

# GRANT_ASKED as it holds in folder DIR: a bare number is a request of the repository the question was asked in.
asked_in() {   # asked_in DIR
  local name here there=""
  here="$(repo_dir "$1")" || here=""
  [ -z "$GRANT_ASKED_AT" ] || there="$(repo_dir "$GRANT_ASKED_AT")" || there=""
  while IFS= read -r name; do
    case "$name" in
      ''|"$LINK_PREFIX"*) ;;
      # Asked from outside every repository, a number alone says no request.
      *) [ -n "$there" ] && [ "$there" = "$here" ] || continue ;;
    esac
    printf '%s\n' "$name"
  done <<<"$GRANT_ASKED"
}

# A land command lands the branch of its folder: an approval of that branch's request (or item) at its HEAD covers it.
land_granted() {   # land_granted KIND FOLDER TARGET REWRITTEN IDS
  local dir="$2" key kind at folder named out branch ref id own
  [ "$dir" != "$UNKNOWN" ] && in_repository "$dir" || return 1
  branch="$(branch_of "$dir")" && ! is_long_lived "$branch" "$6" || return 1
  own="$(branch_item "$dir"; recorded_item "$dir")"
  for id in $5; do
    grep -qixF -- "${id#\#}" <<<"$own" || return 1
  done
  ref="$(reviewed_request "$dir" "$branch")"
  while IFS= read -r key; do
    [ -n "$key" ] || continue
    IFS="$UNIT_SEP" read -r kind at folder <<<"$key"
    named="$(grant_names "$kind" "$at" "$folder" "$dir")"
    [ -n "$named" ] || continue
    merge_named "$named" "" "$dir" "" || { [ -n "$ref" ] && merge_named "$named" "$ref" "$dir" ""; } || continue
    ! named_since "$at" "$dir" "$ref" || continue
    GRANT_SEEN=1
    out="$(REVIEW_GRANT=1; REVIEW_STRICT="$([ "$kind" = "$GRANT_STRICT" ] && echo "$GRANT_STRICT_FLAG")"; land_review "$1" "$2" "$3" "$4" "$at")" || return 1
    [ -n "$out" ] || return 0
    GRANT_WHY="$out"
  done < <(grant_keys)
  return 1
}

# Exit 0 when an earlier approval covers every merge of MERGES and every land of LANDINGS (both as lands.pl gives them).
# HERE_LAND is set when the line holds a land command: then it has to stand alone, as for a word that names an item, since
# anything else on it could change what lands after this was read.
all_granted() {   # all_granted MERGES LANDINGS NAMES HERE_LAND
  local merges="$1" landings="$2" call="" call_kind="" ids="" kind ref repo runs_in pin dir target rewritten
  [ -n "$merges$landings" ] && [ -n "$GRANTS" ] || return 1
  if [ -n "$landings$4" ]; then
    call="$(MW_TARGETS="$LONG_LIVED $3" lands "$MODE_ALONE")" || return 1
    call_kind="${call%%"$UNIT_SEP"*}"
    ids="$(cut -d "$UNIT_SEP" -f4- <<<"$call" | tr "$UNIT_SEP" ' ')"
    # auto-land merges a request, which is judged as one below.
    [ "$call_kind" != "$KIND_AUTO" ] || [ -n "$merges" ] || return 1
    [ "$call_kind" = "$KIND_AUTO" ] || [ -n "$landings" ] || return 1
  fi
  while IFS="$UNIT_SEP" read -r kind ref _ repo runs_in pin; do
    [ -n "$kind" ] || continue
    merge_granted "$kind" "$ref" "$repo" "$runs_in" "$pin" "$3" || return 1
  done <<<"$merges"
  while IFS="$UNIT_SEP" read -r kind dir target rewritten; do
    [ -n "$kind" ] || continue
    land_granted "$kind" "$dir" "$target" "$rewritten" "$ids" "$3" || return 1
  done <<<"$landings"
  return 0
}
