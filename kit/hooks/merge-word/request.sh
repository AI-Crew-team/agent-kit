#!/usr/bin/env bash
# merge-word's check for a merge of a pull or merge request. run.sh sources it, after kit/bin/lib.sh. These functions belong
# in lib.sh, next to owner_merge_items, once that file may change: they read the owner's messages the way it does.
#
# A merge is allowed by one of two things in the transcript:
#   - the owner's latest message approves it (`owner_merge_items`): a bare "merge" approves every request; a message that names
#     an id ("merge PR 12", "merge !12", "merge #12", "merge #5") approves the requests it names: by number, by the link or the
#     branch the command gives, or by the item of the request (its branch name or request record). `request_words` turns
#     "PR 12", "MR 12" and "pull request 12" into "#12" first, which owner_merge_items reads.
#   - a /auto-ship the owner typed, still running (`ship_run_open`), for `code-host merge` (the front door the skill uses) and
#     nothing else. /approve-ship never merges, so it opens nothing.
# Loaded with `source`.

readonly SHIP_COMMAND=auto-ship
readonly HARMLESS_COMMANDS="compact context cost usage status help model effort fast config"
readonly APPROVAL_PROBE="merge. "
readonly MENTION_WORDS='\b(merg[a-z]*|ship|land|deliver)\b'
readonly RECORD_SEP=$'\x1e'
readonly COMMAND_NAME_GROUP=2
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

# request_words: reads the owner's text on stdin, prints it with "PR 12", "MR 12", "pull request 12" and "merge request 12" as "#12".
request_words() {
  perl -pe 's/\bmerge\s+request\s*#?(?=\d)/merge #/gi; s/(?<![A-Za-z])(?:pull\s+request|request|pr|mr)\s*#?(?=\d)/#/gi'
}

# owner_typed FILE: one line per owner message of transcript FILE, the owner's typed commands as "/name args", newlines as
# RECORD_SEP. The owner is who owner_texts in lib.sh says it is; a message T3 cannot place is an empty line.
owner_typed() {   # owner_typed FILE
  jq -nR --argjson early "$LIB_T3_EARLY_S" --slurpfile t3 <(t3_authors "$1") "$LIB_OWNER_JQ $TYPED_JQ"'
    [inputs | fromjson? | select(type == "object") | retag] | owner_marks($t3[0])[] | .text | gsub("\n"; "\u001e")' -r "$1" 2>/dev/null
}

# approves TEXT [BRANCH...]: owner_merge_items on TEXT as the owner's latest message: prints the items it names, exit 0 when
# it approves a merge.
approves() {
  local text="$1" file rc; shift
  file="$(mktemp "${TMPDIR:-/tmp}/merge-word.XXXXXX")" || return 1
  jq -nc --arg t "$text" '{type: "user", origin: {kind: "human"}, message: {role: "user", content: $t}}' >"$file"
  owner_merge_items "$file" "$@"; rc=$?
  rm -f "$file"
  return "$rc"
}

# owner_request_items FILE [BRANCH...]: the items the owner's latest message in transcript FILE names, read with "PR 12" and
# "MR 12" as "#12"; nothing for a bare "merge"; exit 1 when it is no approval.
owner_request_items() {
  local file="$1" message; shift
  [ -r "$file" ] || return 1
  message="$(owner_last_message "$file")"
  [ -n "$message" ] || return 1
  approves "$(request_words <<<"$message")" "$@"
}

# keeps_run TEXT: exit 0 when a message the owner types during a run leaves it going: nothing in it stops, holds off, reverses
# or doubts a merge, as owner_merge_items reads them. A message about merging must itself approve.
keeps_run() {   # keeps_run TEXT
  local text="$1"
  [ -n "$text" ] || return 1
  approves "$APPROVAL_PROBE$text" >/dev/null || return 1
  grep -Eqi "$MENTION_WORDS" <<<"$text" || return 0
  approves "$text" >/dev/null
}

# ship_run_open FILE: exit 0 when the owner's latest typed /auto-ship in transcript FILE still runs: every owner message after it
# is no stop (keeps_run) and no other command (a harmless one, such as /compact, is no stop).
ship_run_open() {   # ship_run_open FILE
  local line text name open=1
  while IFS= read -r line; do
    text="${line//$RECORD_SEP/$'\n'}"
    if [[ "$text" =~ ^/([A-Za-z0-9_-]+:)?([A-Za-z0-9_-]+)([[:space:]]|$) ]]; then
      name="${BASH_REMATCH[COMMAND_NAME_GROUP]}"
      if [ "$name" = "$SHIP_COMMAND" ]; then open=0
      elif [[ " $HARMLESS_COMMANDS " == *" $name "* ]]; then :
      else open=1; fi
    elif [ "$open" -eq 0 ] && ! keeps_run "$text"; then open=1
    fi
  done < <(owner_typed "$1")
  return "$open"
}
