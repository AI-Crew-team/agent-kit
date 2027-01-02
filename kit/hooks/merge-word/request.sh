#!/usr/bin/env bash
# shellcheck disable=SC2034  # run.sh reads the constants, SHIP_ARGS and SHIP_NAMED
# merge-word's check for a merge of a pull or merge request. run.sh sources it, after kit/bin/lib.sh. These functions belong
# in lib.sh, next to owner_merge_items, once that file may change: they read the owner's messages the way it does.
#
# A merge is allowed by one of two things in the transcript:
#   - the owner's latest message approves it (`owner_merge_items`): a bare "merge" approves every request; a message that names
#     requests approves those only. "PR 12", "MR 12", "pull request 12" and "!12" name the request numbered 12 and nothing
#     else; "merge #12" and "merge 12" name the request by number or by its item (branch name or request record); a full link
#     names that one request. A number counts in the folder's repository (its origin, or the link of the request record), not
#     in another one the command names. A command without a number is the folder's branch: its item, or the number its
#     request record holds.
#   - a /auto-ship the owner typed, still running (`ship_run_open`), for `code-host merge` (the front door the skill uses) and
#     nothing else. It opens the run's own request: one that a record or a branch name ties to another item than the command's
#     id is refused (`ship_allows`). A later message that names a request or an item narrows the run to it. /approve-ship
#     never merges, so it opens nothing.
#     With an id, a request in another repository than the one the command was typed in is opened only for a pair that
#     `ship/prerequisites <id> --pairs` prints there (`pair_allows` in run.sh). A message typed while such a run is open, the
#     one that ends it included, means that repository by a number alone, whatever command merges (`typed_merge_named`).
#     The arguments may be the path of a ship plan (kit-docs/ship-workflow.md): the run's id is then the plan's `Item:`
#     line (`ship_plan`).
# Loaded with `source`. Also which repository a request is in (other_repo), which merge-word and the tag rules
# (../push-guard/tags.sh) share.

readonly SHIP_COMMAND=auto-ship
readonly REVIEWED_RECORDS='*.jsonl'
readonly HARMLESS_COMMANDS="compact context cost usage status help model effort fast config"
readonly APPROVAL_PROBE="merge. "
readonly MENTION_WORDS='\b(merg[a-z]*|ship|land|deliver)\b'
readonly RECORD_SEP=$'\x1e'
readonly COMMAND_NAME_GROUP=2
readonly ARGS_GROUP=4
readonly FIELD_SEP=$'\x1f'
readonly SHIP_PLAN_TOOL=../../bin/gates/ship-plan
readonly PLAN_SUFFIX=.md
# Where the workflow writes plans (<private_dir>/ship/). A path of this shape that cannot be read opens nothing.
readonly PLAN_FOLDER_PART=ship/
# Modification and status-change time, the later one: a tool can set the first one back, not the second.
readonly CHANGED_PERL='my @s = stat shift or exit 1; print $s[9] > $s[10] ? $s[9] : $s[10]'
# A full link to a request: groups are the repository (host and path) and the number.
readonly LINK_PERL='[A-Za-z][A-Za-z0-9+.-]*://(?:[^\s/\@]*\@)?([^\s/:]+)(?::\d+)?/([^\s?#]+?)(?:/-)?/(?:pull|pulls|merge_requests)/(\d+)(?:[/?#](?:[^\s.,;!?)]|[.?!](?=\S))*)?'
readonly LINK_REF_RE='^[A-Za-z][A-Za-z0-9+.-]*://(.+)/(pull|pulls|-/merge_requests|merge_requests)/([0-9]+)([/?#].*)?$'
readonly REQUEST_NAMED=REQUESTNO-
readonly LINK_NUMBER_GROUP=3
readonly LINK_NAMED_RE='^LINK([0-9]+)-([0-9]+)$'
readonly LINK_PREFIX=link:
readonly SHIP_ID_RE='^#?(([A-Za-z][A-Za-z0-9]*-)?[0-9]+(\.[0-9]+)*)$'
# jq: a request record names the change request $cr, by its id or by the end of its link.
# shellcheck disable=SC2016  # jq variables
readonly RECORD_CR_JQ='(.cr // "" | tostring) as $c | $c == $cr or ($c | endswith("/" + $cr))'
# The prefix of the jq variable that holds the text of record file number N.
readonly RECORD_VAR=record
# The characters a file may hold for the one run over all records to judge it: none below the first printed one but the
# white space of JSON (tab, line feed, return), and no replacement for bytes that are no UTF-8. jq reads a file from a
# variable and as its input differently there (jq 1.6 on a NUL or an RS byte).
readonly JSON_SPACE_CODES='[9, 10, 13]'
readonly FIRST_PRINTED_CODE=32
readonly REPLACEMENT_CODE=65533
# The numbers of the record files that name $cr. Each file is parsed on its own (fromjson takes exactly one document), so
# one with no final newline changes nothing about its neighbours. A file with another character, or one that does not parse,
# ends the run with an error: request_records then lets each file be read by itself.
# shellcheck disable=SC2016  # jq variables
readonly RECORDS_JQ='def odd: . == '"$REPLACEMENT_CODE"' or (. < '"$FIRST_PRINTED_CODE"' and ([.] - '"$JSON_SPACE_CODES"') != []);
  range(0; $n) as $i | $ARGS.named["\($var)\($i)"] as $text
  | if ($text | explode | any(odd)) then error("unsure") else . end
  | select($text | fromjson | '"$RECORD_CR_JQ"') | $i'
# jq: a typed slash command, recorded as tags, as the text "/name args" the owner's-message reader counts. Outside T3 Code a
# message that merely starts with a slash is no command (Claude Code records a typed one as tags), so it is marked.
# shellcheck disable=SC2016  # jq variables
readonly TYPED_JQ='
  def tagged: "^\\s*(?:<command-message>[^<]*</command-message>\\s*)?<command-name>\\s*/?(?<n>[A-Za-z0-9:_-]+)\\s*</command-name>\\s*(?:<command-message>[^<]*</command-message>\\s*)?(?:<command-args>(?<a>.*?)</command-args>)?\\s*$";
  def text_of: .message.content | if type == "string" then . elif type == "array" and length > 0 and all(.[]; .type == "text") then [.[].text] | join("\n") else null end;
  def retag: if .isSidechain == true then . else (text_of) as $c
    | if ($c | type) != "string" then .
      elif ($c | test(tagged; "s")) then .message.content = ($c | capture(tagged; "s") | "/\(.n) \(.a // "")" | gsub("\\s+$"; ""))
      elif .entrypoint != "t3-code" and ($c | test("^\\s*/")) then .message.content = "\u0001" + $c
      else . end end;'

# request_words: reads the owner's text on stdin, prints it with every way of naming a request marked (rest.pl's
# mark_requests does the same for its reader), so that
# owner_merge_items reads it and it is not taken for an item: "PR 12", "MR 12", "pull request 12", "merge request 12" and
# "!12" as "#REQUESTNO-12", and the n-th full link to request 12 as "#LINKn-12".
request_words() {
  LP="$LINK_PERL" MARK="$REQUEST_NAMED" perl -pe 'BEGIN { $link = qr{$ENV{LP}}; $n = 0 }
    s{<?$link>?}{"#LINK" . $n++ . "-$3"}ge;
    s/\bmerge\s+request\s*#?(?=\d)/merge #$ENV{MARK}/gi; s/(?<![A-Za-z])(?:pull\s+request|request|pr|mr)\s*#?(?=\d)/#$ENV{MARK}/gi;
    s/(?<![^\s(])!(?=\d)/#$ENV{MARK}/g'
}

# The full links to a request in the text on stdin, one "host/owner/repo number" line each, in request_words' order.
request_links() {
  LP="$LINK_PERL" perl -ne 'BEGIN { $link = qr{$ENV{LP}} } print lc("$1/$2"), " $3\n" while /$link/g'
}

# owner_typed FILE: one line per owner message of transcript FILE: the index of its record, FIELD_SEP, the time it was typed (empty where the record has none),
# FIELD_SEP, the folder its record carries (empty where it has none), FIELD_SEP, then the text, the owner's typed commands as "/name args", newlines as RECORD_SEP. The owner is who owner_texts in lib.sh says it is; a message T3 cannot place is an empty line.
owner_typed() {   # owner_typed FILE
  jq -nR --argjson early "$LIB_T3_EARLY_S" --slurpfile t3 <(t3_authors "$1") "$LIB_OWNER_JQ $TYPED_JQ"'
    [inputs | fromjson? | select(type == "object") | retag] as $all | $all | owner_marks($t3[0])[]
    | "\(.i)\u001f\(.at // "")\u001f\(($all[.i].cwd | strings | gsub("[\n\u001f]"; "")) // "")\u001f\(.text | gsub("\n"; "\u001e"))"' -r "$1" 2>/dev/null
}

# The record index of the owner's latest message in transcript FILE, as owner_typed and grants.sh number it.
owner_last_index() {   # owner_last_index FILE
  jq -nR --argjson early "$LIB_T3_EARLY_S" --slurpfile t3 <(t3_authors "$1") "$LIB_OWNER_JQ"'
    [inputs | fromjson? | select(type == "object")] | owner_marks($t3[0]) | last | .i // empty' -r "$1" 2>/dev/null
}

# run_heard INDEX: exit 0 when the owner's message at record INDEX was typed while a /auto-ship ran, the message that ended
# it included; SHIP_ARGS and SHIP_HOME are then that run's. The transcript (MW_SAID) is read once.
run_heard() {   # run_heard INDEX
  local index home args
  [ -n "$HEARD_READ" ] || ship_run_open "$MW_SAID" || true
  HEARD_READ=1
  while IFS="$FIELD_SEP" read -r index home args; do
    [ -n "$index" ] && [ "$index" = "$1" ] || continue
    SHIP_HOME="$home" SHIP_ARGS="${args//$RECORD_SEP/$'\n'}"
    return 0
  done <<<"$SHIP_HEARD"
  return 1
}

# approves TEXT [BRANCH...]: owner_merge_items on TEXT as the owner's latest message: prints the items it names, exit 0 when
# it approves a merge. TEXT goes to jq on stdin: a long message is more than one argument of a program may be.
approves() {
  local text="$1" file rc; shift
  file="$(mktemp "${TMPDIR:-/tmp}/merge-word.XXXXXX")" || return 1
  printf '%s' "$text" | jq -Rsc '{type: "user", origin: {kind: "human"}, message: {role: "user", content: .}}' >"$file"
  owner_merge_items "$file" "$@"; rc=$?
  rm -f "$file"
  return "$rc"
}

# named_requests MESSAGE [BRANCH...]: what MESSAGE, as the owner's latest, approves by the strict reader (merge-word's own
# reading of a merge is rest.pl's named_requests): nothing for a bare "merge", else one line
# per item id, REQUESTNO-<number> for a request, or link:<host/owner/repo>#<number>; exit 1 when it is no approval.
named_requests() {
  local message="$1" named links line repo number i; shift
  named="$(approves "$(request_words <<<"$message")" "$@")" || return 1
  [ -n "$named" ] || return 0
  links="$(request_links <<<"$message")"
  while IFS= read -r line; do
    if [[ "$line" =~ $LINK_NAMED_RE ]]; then
      i="${BASH_REMATCH[1]}"
      read -r repo number <<<"$(sed -n "$((i + 1))p" <<<"$links")"
      [ -z "$number" ] || printf '%s%s#%s\n' "$LINK_PREFIX" "$repo" "$number"
    else printf '%s\n' "$line"; fi
  done <<<"$named"
}

# keeps_run TEXT: exit 0 when a message the owner types during a run leaves it going: nothing in it stops, holds off, reverses
# or doubts a merge, as owner_merge_items reads them, and it names no commit it approves. A message about merging must itself approve. SHIP_NAMED then holds what
# it narrows the run to (named_requests), nothing after a bare "merge", and is left alone by a message about something else.
keeps_run() {   # keeps_run TEXT
  local text="$1" named
  [ -n "$text" ] || return 1
  # The run compares no commit, so an approval of one, read or not, ends it: the merge is then judged by that approval.
  if [[ "$text" =~ $COMMIT_RE ]]; then
    named="$(LP="$LINK_PERL" perl "$HERE/$WORDS_READER" "$COMMITS_OPT" <<<"$text")" && [ -z "$named" ] || return 1
  fi
  approves "$APPROVAL_PROBE$(request_words <<<"$text")" >/dev/null || return 1
  grep -Eqi "$MENTION_WORDS" <<<"$text" || return 0
  named="$(named_requests "$text")" || return 1
  SHIP_NAMED="$named"
}

# ship_run_open FILE: exit 0 when the owner's latest typed /auto-ship in transcript FILE still runs: every owner message after it
# is no stop (keeps_run) and no other command (a harmless one, such as /compact, is no stop). Sets SHIP_ARGS to the command's
# arguments, SHIP_AT to the time it was typed, SHIP_HOME to the folder it was typed in and SHIP_NAMED to what a later message narrowed the run to. SHIP_HEARD gets one line per owner message typed while a run was open,
# the one that ended it included: record index, FIELD_SEP, that run's folder, FIELD_SEP, its arguments. Call it in this shell, not in a substitution.
ship_run_open() {   # ship_run_open FILE
  local line index at cwd text name open=1
  SHIP_ARGS="" SHIP_NAMED="" SHIP_AT="" SHIP_HOME="" SHIP_HEARD=""
  while IFS= read -r line; do
    index="${line%%"$FIELD_SEP"*}"
    line="${line#*"$FIELD_SEP"}"
    at="${line%%"$FIELD_SEP"*}"
    text="${line#*"$FIELD_SEP"}"
    cwd="${text%%"$FIELD_SEP"*}"
    text="${text#*"$FIELD_SEP"}"
    text="${text//$RECORD_SEP/$'\n'}"
    if [[ "$text" =~ ^/([A-Za-z0-9_-]+:)?([A-Za-z0-9_-]+)([[:space:]]+(.*))?$ ]]; then
      name="${BASH_REMATCH[COMMAND_NAME_GROUP]}"
      if [ "$name" = "$SHIP_COMMAND" ]; then open=0; SHIP_ARGS="${BASH_REMATCH[ARGS_GROUP]}" SHIP_NAMED="" SHIP_AT="$at" SHIP_HOME="$cwd"
      elif [[ " $HARMLESS_COMMANDS " == *" $name "* ]]; then :
      else open=1; fi
    elif [ "$open" -eq 0 ]; then
      SHIP_HEARD="$SHIP_HEARD$index$FIELD_SEP$SHIP_HOME$FIELD_SEP${SHIP_ARGS//$'\n'/$RECORD_SEP}"$'\n'
      keeps_run "$text" || open=1
    fi
  done < <(owner_typed "$1")
  return "$open"
}

# plan_argument ARGS: the path ARGS as a whole holds, when it names a Markdown file: blanks, one pair of quotes and a
# leading @ (a file mention) taken off, ~/ filled in. Nothing otherwise.
plan_argument() {   # plan_argument ARGS
  local p="$1"
  p="${p#"${p%%[![:space:]]*}"}"
  p="${p%"${p##*[![:space:]]}"}"
  case "$p" in
    \"*\") p="${p#\"}"; p="${p%\"}" ;;
    \'*\') p="${p#\'}"; p="${p%\'}" ;;
  esac
  p="${p#@}"
  # The tilde is text here: the owner typed it, and no shell expanded it.
  # shellcheck disable=SC2088
  case "$p" in "~/"*) p="$HOME/${p#??}" ;; esac
  case "$p" in *$'\n'*) return 0 ;; *"$PLAN_SUFFIX") printf '%s' "$p" ;; esac
}

# The file PATH names: relative to the folder the run was typed in, else to the call's folder, else to that repository's main worktree. Nothing when neither has it.
plan_file() {   # plan_file PATH
  local p="$1" base main
  if [ "${p#/}" != "$p" ]; then [ ! -e "$p" ] && [ ! -L "$p" ] || printf '%s' "$p"; return 0; fi
  main=""
  [ -z "$MW_CWD" ] || main="$(main_worktree "$MW_CWD")" || main=""
  for base in "${SHIP_HOME:-}" "$MW_CWD" "$main"; do
    [ -n "$base" ] || continue
    if [ -e "$base/$p" ] || [ -L "$base/$p" ]; then printf '%s' "$base/$p"; return 0; fi
  done
}

# Exit 0 when FILE is known not to have changed since AT, the time the owner typed the command. An unknown time proves nothing.
plan_unchanged() {   # plan_unchanged FILE AT
  local typed changed
  [ -n "$2" ] || return 1
  typed="$(jq -rn --arg at "$2" '$at | sub("\\.[0-9]+"; "") | fromdate' 2>/dev/null)" || return 1
  changed="$(perl -e "$CHANGED_PERL" "$1")" || return 1
  [ -n "$typed" ] && [ "$changed" -le "$typed" ]
}

# The request record files of DIR's repository whose change request is CR (its id or the end of its link).
request_records() {   # request_records DIR CR
  local common cr="${2#[#!]}" record hits i
  local files=() texts=()
  common="$(git -C "$1" rev-parse --path-format=absolute --git-common-dir)" || return 0
  [ -d "$common/$LIB_REQUESTS_SUBDIR" ] || return 0
  while IFS= read -r record; do
    texts+=(--rawfile "$RECORD_VAR${#files[@]}" "$record")
    files+=("$record")
  done < <(find "$common/$LIB_REQUESTS_SUBDIR" -type f -name '*.json')
  [ "${#files[@]}" -gt 0 ] || return 0
  # One jq for all files: a start costs tens of milliseconds with jq 1.6.
  if hits="$(jq -rn --arg cr "$cr" --arg var "$RECORD_VAR" --argjson n "${#files[@]}" "${texts[@]}" "$RECORDS_JQ")"; then
    while IFS= read -r i; do [ -z "$i" ] || printf '%s\n' "${files[i]}"; done <<<"$hits"
    return 0
  fi
  # That run is unsure or failed: each file by itself, so that one does not hide the others.
  for record in "${files[@]}"; do
    ! jq -e -s --arg cr "$cr" "length == 1 and (.[0] | $RECORD_CR_JQ)" "$record" >/dev/null || printf '%s\n' "$record"
  done
}

# A repository as host/owner/repo (or owner/repo as written), lower case, from a URL or `-R` value; nothing for a local path.
# An SSH host without a dot is an alias of the machine's ssh settings, which says nothing of the host: owner/repo is kept.
repo_name() {   # repo_name TEXT
  local r="$1" host ssh=""
  case "$r" in
    ''|/*|.*|file:*) return 0 ;;
    ssh://*|git+ssh://*) ssh=1; r="${r#*://}"; r="${r#*@}"; host="${r%%/*}"; r="${host%%:*}/${r#*/}" ;;
    *://*) r="${r#*://}"; r="${r#*@}"; host="${r%%/*}"; r="${host%%:*}/${r#*/}" ;;
    *@*:*) ssh=1; r="${r#*@}"; r="${r/://}" ;;
    *:*) host="${r%%:*}"; [[ "$host" == */* ]] || { ssh=1; r="${r/://}"; } ;;
  esac
  [ -z "$ssh" ] || [[ "${r%%/*}" == *.* ]] || r="${r#*/}"
  r="${r%/}"
  printf '%s' "${r%.git}" | tr '[:upper:]' '[:lower:]'
}

# The repository of the request link REF, nothing when REF is no link.
link_repo() {   # link_repo REF
  local repo
  [[ "$1" =~ $LINK_REF_RE ]] || return 0
  repo="${BASH_REMATCH[1]%/-}"
  repo_name "https://$repo"
}

# Exit 0 when A and B are one repository. One written without a host (`-R o/r`) matches it on any host.
same_repo() {   # same_repo A B
  [ -n "$1" ] && [ -n "$2" ] || return 1
  [ "$1" = "$2" ] && return 0
  if [[ "${1%%/*}" != *.* ]]; then [[ "/$2" == */"$1" ]] && return 0; fi
  if [[ "${2%%/*}" != *.* ]]; then [[ "/$1" == */"$2" ]] && return 0; fi
  return 1
}

# The repositories the records of folder DIR link request NUMBER to, one a line: the request records and the records of the
# reviewed commits (kit-bin/gates/reviewed).
record_repos() {   # record_repos DIR NUMBER
  local record link common
  [ -n "$2" ] || return 0
  while IFS= read -r record; do
    [ -z "$record" ] || link_repo "$(jq -r '.cr // empty' "$record")" || return 1
    echo
  done < <(request_records "$1" "$2")
  common="$(git -C "$1" rev-parse --path-format=absolute --git-common-dir)" || return 0
  [ -d "$common/$LIB_REVIEWED_SUBDIR" ] || return 0
  while IFS= read -r link; do
    ! [[ "$link" =~ $LINK_REF_RE ]] || [ "${BASH_REMATCH[$LINK_NUMBER_GROUP]}" != "$2" ] || { link_repo "$link" && echo; } || return 1
  done < <(find "$common/$LIB_REVIEWED_SUBDIR" -type f -name "$REVIEWED_RECORDS" -exec jq -rR 'fromjson? | objects | .cr // empty' {} +)
}

# Exit 0 when REPO, which a command or the owner names, is another repository than the ones request NUMBER of folder DIR is
# known in: the folder's origin, and the links of its records. Nothing known is nothing to differ from. A name that could not be
# worked out (repo_name's tr failed) is not that: it counts as another repository, so that every caller refuses.
other_repo() {   # other_repo DIR NUMBER REPO
  local known repo
  known="$(repo_name "$(git -C "$1" remote get-url origin 2>/dev/null)")" || return 0
  known="$known $(record_repos "$1" "$2")" || return 0
  [[ "$known" == *[![:space:]]* ]] || return 1
  for repo in $known; do ! same_repo "$3" "$repo" || return 1; done
  return 0
}
