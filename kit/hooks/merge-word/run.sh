#!/usr/bin/env bash
# merge-word: refuse the land command unless the owner's latest message approves it.
# Registered on PreToolUse for Bash. The land gate (`playtest-verdict`) reads the agent-written playtest.md, never the
# owner's word, so before this hook an agent could land on its own reading of "ready", and a headless autoloop session
# (`kit-bin/stages/loop`) could land too. docs/stages.md: the owner says "merge" in the interactive session, and that session lands.
#
# A cheap test in bash builtins goes first (cheap.sh): a command that could not land or merge starts no program, in any
# folder. The full check then runs under a deadline counted from the hook's start (../push-guard/guard.sh): when it does not
# finish, or a program in it cannot start or fails, the hook answers with a deny that says to run the command again by
# itself. That deny is made with builtins and is not logged.
# A land command is checked against the project of the folder it runs in (a literal `cd`, `pushd`, `env -C`, a subshell,
# `auto-land --project`) and the cwd's project too. A folder outside every kit project is silent, but for the kit's own landing commands. When the folder cannot be
# told (a variable the command does not set, `cd -`, a substitution it cannot read, a folder that is not there yet, a
# session folder that is gone), only a bare "merge" lets a land command through.
# A project's own `land` string is known there only when the command writes that project's folder out, or is the cwd's.
# The kit's own landing commands (`catch-up` without --no-land, `auto-land --now`) are held in any folder, a kit project or not
# (outside one, `auto-land --now` as a merge of a request).
# A land command: the project's own `land` string from agent-kit.json, a script named land.sh, `catch-up` without
# --no-land, or `auto-land` with --now in any place (--now skips its quiet hour, so it is the owner's typed "merge";
# `auto-land` without --now keeps the hour and is not one). lands.pl, next to this file, finds it in command position,
# inside `bash -c`, `sh -c`, `eval`, `env -S`, `$( )` and a heredoc or land script fed to a shell too, behind a wrapper
# (`mise exec`, `with-secret`, `npx`) and after the command's own variables are filled in. `grep land.sh x`,
# `git commit -m "fix land.sh"`, `bash -n land.sh` and `land.sh --help` are not land commands. With no agent-kit.json a
# land.sh or a project's own string is silent (outside the flow), and so is everything with AGENT_KIT_MERGE_WORD=off.
# For a land command it allows when the owner's latest message in the transcript approves explicitly: `owner_order_items`
# in kit/bin/lib.sh says which messages are the owner's, and rest.pl, next to this file, what counts: the whole message in
# a short list of forms. A question, a negation, a quotation, a condition and pasted text never count.
# It also allows what the owner approved before, or answered "yes" to, for the same requests at the same commits (grants.sh,
# asks.pl): that stays until they take it back or the head changes, and a later question leaves it.
# A missing or unreadable transcript is no proof, so the call is denied, and so is one in a Claude Code session that another
# agent opened in a terminal (claude_agent_above in kit/bin/landing/owner-record.sh).
# A message that names an item ("merge #5") approves that item only, and then the command line may hold only
# literal `cd`s and the one land command (../push-guard/alone.pl says what that means and why): anything else could change
# the folder or branch after the hook read it. Every id the call gives must be named, and there must be one: `--item`,
# the branch of the folder the command runs in, ids after the project's `land` string, the catch-up target when it is no
# long-lived branch, and for `auto-land --now CR` the request record of CR (`<git common dir>/agent-kit/requests/`).
# A bare "merge" approves whatever lands, whatever else the line holds.
# A host command that publishes a tag (`gh release create|edit`, `glab release create`, an API write of a release or tag) is
# held by the rules of ../push-guard/tags.sh; reads, `gh release create --verify-tag` and `gh release edit --tag TAG
# --verify-tag` are silent. gh makes a missing tag on the host's default branch, so `gh release create` (and `gh release
# edit --tag`) without --verify-tag is refused. An edit with --verify-tag and no --tag is judged like one without it: gh
# checks an edit's tag only when --tag names it. glab has no such flag: `glab release create` of a tag that is here passes
# on the tag rules, also when the host has no such tag yet and makes it on its default branch.
# After the word, what lands is compared with the commit the owner was shown (review.sh, kit/bin/gates/reviewed).
# A merge of a pull or merge request is held too, in any folder, with or without agent-kit.json (lands.pl, mode merges: `gh pr
# merge` (also --auto), `glab mr merge`, `glab mr create|update --auto-merge`, GitLab's merge option of `git push`, their API
# calls (gh, glab, curl, wget, http, xh), `code-host merge`, the project's code_host.merge, `auto-land --now`;
# `auto-land` without --now is the timer's and is not held; reads and `--disable-auto` are silent). It is allowed by the owner's
# latest message (a bare "merge", or one naming the request) or by a /auto-ship the owner typed that still runs, for
# `code-host merge` of its own request only (request.sh says which names count and which request is the run's). A request it
# cannot read is refused, unless that run is open and nothing narrowed it. A run over several repositories also merges, in
# another repository than the one /auto-ship was typed in, exactly the pairs of item and repository that
# `ship/prerequisites <id> --pairs` lists; there a request whose repository or item cannot be told is refused.
# While a run with an item id is open and that repository is known, a message of the owner that names a request or an item
# by a number alone speaks of that repository, for any command that merges (typed_merge_named): a request of another one
# needs its link or a listed pair. That holds for the message that ends the run too, and for what stays approved from it;
# a yes to the agent's question is not such a message.
# Each deny is appended to $AGENT_KIT_MERGE_WORD_LOG (default ~/.local/state/agent-kit/merge-word.jsonl).
# No jq or perl installed, or bad JSON, means no output and exit 0. Works with bash 3.2 and perl.

HERE="${BASH_SOURCE[0]%/*}"
[ "$HERE" != "${BASH_SOURCE[0]}" ] || HERE=.
case "$HERE" in /*) ;; *) HERE="$PWD/$HERE" ;; esac
readonly HERE
# First, so that the deadline counts from the start.
# shellcheck source=../push-guard/guard.sh
source "$HERE/../push-guard/guard.sh" || exit 0
# shellcheck source=cheap.sh
source "$HERE/cheap.sh" || exit 0

readonly SWITCH_OFF=off
readonly SWITCH_ON=on
readonly EXTRA_PATH=/opt/homebrew/bin:/usr/local/bin
readonly KIT_BIN_REL=../../bin
readonly LOG_DEFAULT_REL=.local/state/agent-kit/merge-word.jsonl
readonly READER=lands.pl
readonly LONG_LIVED="main master develop dev"
readonly MODE_ALL=all
readonly MODE_ALONE=alone
readonly TAGS_LIB=../push-guard/tags.sh
readonly REVIEW_LIB=review.sh
readonly REQUEST_LIB=request.sh
readonly WORDS_READER=rest.pl
readonly REQUESTS_OPT=--requests
readonly ITEMS_OPT=--items
readonly GRANTS_LIB=grants.sh
readonly BEYOND_QUESTION="the owner's word does not cover this: your last message that names requests did not name it, or they took it back since."
readonly ASK_WITH_LINK="A number alone counts only in the repository it was asked from, and this one was asked from outside any: ask again with the request's link."
readonly ASK_BOTH="The owner answered \"both\", but the question before it did not name exactly two requests."
readonly WORKING_WORDS="\"merge\", \"merge !6\" or \"merge !6 and !7\" (with their own numbers), or \"yes\" to the question code-host ask prints"
readonly QUOTE_CHARS=80
readonly NEXT_AGENT="Next step, you (the agent):"
readonly NEXT_OWNER="Next step, the owner:"
# How to ask once, so that one answer covers every request (kit-docs/change-requests.md).
readonly ASK_ONCE="ask once for every request you want merged: run kit-bin/host/code-host ask <number> [<number>...] (--dir <folder> before the requests of another repository), which records each commit and prints the question, and end your message with it. The owner answers \"yes\" or types \"merge\"."
readonly ASK_UNCLEAR="The owner answered your message, but the answer does not say which merge it approves: it asked about more than the merge without numbers."
readonly ASK_UNNAMED="The owner answered yes, but the question before it named no request the hook can read."
readonly GRANT_CHANGED="The owner approved this merge, but not the commit it holds now: a commit was added after their word, or it was recorded only after the question was sent. If the record only lacks the request's link, run kit-bin/gates/reviewed set --cr <link> and do not ask again."
readonly UNPINNED_START="the merge names no commit"
readonly OWNER_READER_REL=landing/owner-record.sh
readonly UNIT_SEP=$'\x1f'
readonly TR_FROM=a TR_TO=b   # one letter for the other: tr works
readonly KIND_FRONT=front
readonly LOG_UMASK=077
readonly LOG_COMMAND_CHARS=200
readonly UNKNOWN="?"
readonly PAIRS_TOOL=ship/prerequisites
readonly PAIRS_OPT=--pairs
readonly PAIRS_NO_SECTION=3
# What pairs_once keeps in this shell, one place per id and home folder.
PAIRS_KEYS=() PAIRS_ROWS=() PAIRS_WHYS=() PAIRS_RCS=()
readonly PAIR_ROW_RE=$'^([^\t]+)\t([^\t]+)\t(/[^\t]*)$'
readonly PAIR_ROW_ID=1
readonly PAIR_ROW_PATH=3
readonly KIND_AUTO=auto
# When the words behind an approval were typed, for typed_merge_named: else the record index of that message.
readonly SAID_NOW=now
readonly SAID_LATEST=latest
readonly BARE_MARK=bare-number
readonly BARE_NOTE="A number alone means the repository /auto-ship was typed in while that run was open, so it does not approve a request of another repository that the run does not list as a prerequisite: name that request by its link."
# The first and last fields of a lands.pl tags row.
readonly TAG_API=api
readonly TAG_ELSEWHERE=elsewhere
readonly TAG_VERIFIED=verified
readonly TAG_GLAB=glab
readonly TAG_EDIT=edit
readonly TAG_UNVERIFIED=unverified
# A record's branch, a NUL, then its item as `jq -r` prints it: one start of jq for both. A NUL inside either value goes
# first, as a shell drops it when it reads them, so that the only NUL is the one between them.
# shellcheck disable=SC2016  # jq variables
readonly ITEM_JQ='def plain: if type == "string" then explode - [0] | implode else . end;
  (.branch // empty | plain), "\u0000", ((.item // empty | plain) | ., "\n")'
# shellcheck disable=SC2016  # jq variables
readonly PAYLOAD_JQ='fromjson? | objects | select(.tool_name == "Bash") | . as $p | ($p.tool_input | objects | .command | strings) as $cmd
  | [(($p.cwd | strings) // ""), (($p.transcript_path | strings) // ""), (($p.agent_id | strings) // ""), $cmd] | join("\u001f")'
readonly ADAPTER_JQ='fromjson? | objects | [((.land | strings) // ""), ((.code_host | objects | .merge | strings) // ""),
  ((.code_host | objects | .driver | strings) // ""), ([.environments | objects | (.dev, .prod) | objects | .branch | strings] | join(" "))] | join("\u001f")'

# lands MODE: lands.pl on MW_CMD (alone: the one land command's kind, folder, change request and ids; all: its tags, detect,
# merges and landings answers, a NUL after each).
lands() {   # lands MODE
  MW_MODE="$1" perl "$HERE/$READER"
}

# The item of the branch checked out in folder DIR, nothing when its name holds none.
branch_item() {   # branch_item DIR
  local branch; branch="$(git -C "$1" symbolic-ref --short -q HEAD)" || return 0
  item_from_name "$branch" || true
}

# The item the request record of DIR's branch holds, for a branch whose name has no id; nothing otherwise.
recorded_item() {   # recorded_item DIR
  local branch common record
  branch="$(git -C "$1" symbolic-ref --short -q HEAD)" || return 0
  ! item_from_name "$branch" >/dev/null || return 0
  common="$(git -C "$1" rev-parse --path-format=absolute --git-common-dir)" || return 0
  record="$common/$LIB_REQUESTS_SUBDIR/$branch.json"
  [ ! -f "$record" ] || jq -r '.item // empty' "$record"
}

# The item ids of the request records in DIR's repository whose change request is CR: the record's item and the item of its
# branch name.
request_items() {   # request_items DIR CR
  local record branch item
  while IFS= read -r record; do
    branch="" item=""
    { IFS= read -r -d '' branch; IFS= read -r -d '' item; } < <(jq -j "$ITEM_JQ" "$record")
    while [[ "$branch" == *$'\n' ]]; do branch="${branch%$'\n'}"; done
    printf '%s' "$item"
    item_from_name "$branch" || true
  done < <(request_records "$1" "$2")
}

# The request record of BRANCH in DIR's repository, when there is one.
branch_record() {   # branch_record DIR BRANCH
  local common
  [ -n "$2" ] || return 0
  common="$(git -C "$1" rev-parse --path-format=absolute --git-common-dir)" || return 0
  [ ! -f "$common/$LIB_REQUESTS_SUBDIR/$2.json" ] || printf '%s\n' "$common/$LIB_REQUESTS_SUBDIR/$2.json"
}

# The request number the record of BRANCH holds, nothing when it holds none.
branch_request() {   # branch_request DIR BRANCH
  local record; record="$(branch_record "$1" "$2")"
  [ -n "$record" ] || return 0
  request_number "$(jq -r '.cr // empty' "$record")"
}

# Exit 0 when every land command of CALLS lands items of NAMED only; else prints the ids of the first that does not.
calls_named() {   # calls_named NAMED CALLS
  local kind dir cr rest i ids line_end=$'\n'
  while IFS=$'\x1f' read -r kind dir cr rest; do
    ids=()
    # Split without a program: one that could not start would lose an id that refuses.
    rest=${rest//$UNIT_SEP/$line_end}
    while IFS= read -r i; do [ -z "$i" ] || ids+=("$i"); done < <(
      printf '%s\n' "$rest"
      if [ "$dir" = "$UNKNOWN" ]; then echo "$UNKNOWN"
      elif [ "$kind" = "$KIND_AUTO" ]; then
        if [ "$cr" = "$UNKNOWN" ]; then echo "$UNKNOWN"; else request_items "$dir" "$cr"; fi
      else branch_item "$dir"; fi)
    # `--item` on a branch with no id: the branch's request record, when there is one, must agree. It only adds an id to
    # a call that already gives one, so it can refuse and never approve.
    if [ "$kind" != "$KIND_AUTO" ] && [ "$dir" != "$UNKNOWN" ] && [ "${#ids[@]}" -gt 0 ]; then
      while IFS= read -r i; do [ -z "$i" ] || ids+=("$i"); done < <(recorded_item "$dir")
    fi
    items_cover "$1" ${ids[@]+"${ids[@]}"} && continue
    printf '%s\n' ${ids[@]+"${ids[@]}"} | sort -u | grep -vxF -- "$UNKNOWN" | paste -sd ' ' -
    return 1
  done <<<"$2"
}

# read_adapter ADAPTER: its land, code_host.merge and code_host.driver strings and its dev and prod branch names into
# AD_LAND, AD_MERGE, AD_DRIVER and AD_NAMES; all empty for no adapter or one that is no JSON.
read_adapter() {
  local row=""
  AD_LAND="" AD_MERGE="" AD_DRIVER="" AD_NAMES=""
  [ -n "$1" ] || return 0
  row="$(jq -Rsr "$ADAPTER_JQ" "$1")" || return 1
  IFS="$UNIT_SEP" read -r -d '' AD_LAND AD_MERGE AD_DRIVER AD_NAMES <<<"$row"
  AD_NAMES="${AD_NAMES%$'\n'}"
}

# owner_order_items (lib.sh) for a caller that compares the commit the message names: here such a message is an approval too.
ordered_items() {   # ordered_items TRANSCRIPT
  [ -r "$1" ] || return 1
  owner_last_message "$1" | perl "$HERE/$WORDS_READER" "$ITEMS_OPT"
}

# land_reason CMD TRANSCRIPT NAMES: prints why the land command CMD is refused, nothing when the owner's word allows it.
land_reason() {   # land_reason CMD TRANSCRIPT NAMES
  local cmd="$1" transcript="$2" names="$3"
  local named why="" landing calls told="$NEXT_AGENT $ASK_ONCE"
  if named="$(ordered_items "$transcript")"; then
    [ -n "$named" ] || return 0
    why="The owner's latest message names item $(paste -sd ' ' - <<<"$named")"
    if calls="$(MW_TARGETS="$LONG_LIVED $names" lands "$MODE_ALONE")"; then
      landing="$(calls_named "$named" "$calls")" && return 0
      why="$why; this command ${landing:+lands item $landing}"
      [ -n "$landing" ] || why="${why}lands an item the hook cannot tell (no --item, and no item id in the branch name or request record it can read)"
    else
      why="$why, and then the hook allows only the land command on its own, with at most a \`cd <absolute or ./ path> &&\` before it: this command line holds more, so it cannot tell what would land"
      told="$NEXT_AGENT run the land command on its own, as a separate call, and anything else before it in its own call."
    fi
  fi

  local reason="merge-word: the land command (${cmd:0:LOG_COMMAND_CHARS}) waits for the owner. Nothing they typed, in their latest message or earlier, approves it: a question, a negation, a quotation, a condition or a \"merge\" they have since taken back does not count, and neither does a headless session's prompt, a subagent's report or your own text. Do not land. $NEXT_AGENT show the /playtest stop block and record its commit (kit-bin/gates/reviewed set); then $ASK_ONCE"
  [ -z "$why" ] || reason="merge-word: the land command (${cmd:0:LOG_COMMAND_CHARS}) waits for the owner. $why. Do not land. $told"
  printf '%s' "$reason"
}

# The number a request reference ends in ("12", "#12", "!12", a link to it), nothing for a branch name.
request_number() {   # request_number REF
  local ref="${1%/}"
  if [[ "$ref" =~ ^[#!]?([0-9]+)$ ]] || [[ "$ref" =~ ^[A-Za-z]+://.*/([0-9]+)([/?#].*)?$ ]]; then printf '%s\n' "${BASH_REMATCH[1]}"; fi
}

# Exit 0 when the lines NAMED (named_requests) approve the merge of request REF, run from folder DIR, in the repository REPO
# the command names (empty: the folder's own): by a link to it, by its number as a request, or by its number or item as an
# id (the item of a branch name, of a request record, or of the branch of DIR when REF is empty).
merge_named() {   # merge_named NAMED REF DIR REPO
  local named="$1" ref="$2" dir="$3" repo="$4" number="" shown="" here line i ids=() branch="" raw linked
  [ "$ref" != "$UNKNOWN" ] || return 1
  [ -n "$ref" ] || [ "$dir" != "$UNKNOWN" ] || return 1
  [ "$dir" != "$UNKNOWN" ] || dir="$MW_CWD"
  # number: the request the command writes; shown: that, or the number the record of its branch holds.
  if [ -z "$ref" ]; then
    branch="$(git -C "$dir" symbolic-ref --short -q HEAD)" || branch=""
    shown="$(branch_request "$dir" "$branch")"
  else
    number="$(request_number "$ref")"
    shown="${number:-$(branch_request "$dir" "$ref")}"
    linked="$(link_repo "$ref")" || return 1
    repo="${linked:-$repo}"
  fi
  raw="$repo"
  if [ -n "$raw" ] && [ "$raw" != "$UNKNOWN" ]; then repo="$(repo_name "$raw")"; repo="${repo:-$UNKNOWN}"; fi
  here="${repo:-$(repo_name "$(git -C "$dir" remote get-url origin 2>/dev/null)")}"
  while IFS= read -r line; do
    case "$line" in
      "$LINK_PREFIX"*"#$shown") line="${line#"$LINK_PREFIX"}"; ! same_repo "${line%#*}" "$here" || return 0 ;;
    esac
  done <<<"$named"
  [ -z "$repo" ] || [ -z "$shown" ] || ! other_repo "$dir" "$shown" "$repo" || return 1
  [ -z "$shown" ] || ! items_cover "$named" "$REQUEST_NAMED$shown" || return 0
  if [ -z "$ref" ]; then
    [ -z "$shown" ] || ! items_cover "$named" "$shown" || return 0
    while IFS= read -r i; do [ -z "$i" ] || ids+=("$i"); done < <(branch_item "$dir"; recorded_item "$dir")
    items_cover "$named" ${ids[@]+"${ids[@]}"}
    return
  fi
  if [ -z "$number" ]; then
    i="$(item_from_name "$ref")" || return 1
    items_cover "$named" "$i"
    return
  fi
  items_cover "$named" "$number" && return 0
  while IFS= read -r i; do [ -z "$i" ] || ! items_cover "$named" "$i" || return 0; done < <(request_items "$dir" "$number")
  return 1
}

# The one door for an approval in the owner's own words (the latest message, a narrowed run, an approval kept from an earlier
# message): merge_named, less what only a number or an item says of a request of another repository than the one an open
# /auto-ship was typed in, unless the run lists it as a prerequisite. It only refuses. SAID: when the words were typed
# (SAID_*, or the record index of the message). Sets BARE_HELD when it refuses what merge_named allows.
typed_merge_named() {   # typed_merge_named SAID NAMED REF DIR REPO RUNS_IN
  merge_named "$2" "$3" "$4" "$5" || return 1
  # No /auto-ship anywhere in the transcript: nothing more is run.
  [ -r "${MW_SAID:-}" ] && grep -qF -- "$SHIP_COMMAND" "$MW_SAID" || return 0
  ! merge_named "$(grep "^$LINK_PREFIX" <<<"$2")" "$3" "$4" "$5" || return 0
  ! bare_number_allows "$1" "$3" "$5" "$6" || return 0
  BARE_HELD=1
  return 1
}

# Exit 0 when a number alone may approve this merge: no run with an item id and a known home was open when it was typed, the
# request is one of that home, or it is one of the run's prerequisites. A run open up to that message counts, also when the
# message itself ended it. The run it reads stays in here (the locals).
bare_number_allows() {   # bare_number_allows SAID REF REPO RUNS_IN
  local said="$1" id key SHIP_HOME="${SHIP_HOME:-}" SHIP_ARGS="${SHIP_ARGS:-}" SHIP_NAMED="" SHIP_AT="" SHIP_REFUSED="" SHIP_THERE=""
  if [ "$said" != "$SAID_NOW" ]; then
    [ "$said" != "$SAID_LATEST" ] || said="$(owner_last_index "$MW_SAID")"
    run_heard "$said" || return 0
  fi
  id="$(ship_item "$SHIP_ARGS")"
  [ -n "$id" ] && [ "$id" != "$UNKNOWN" ] && elsewhere "$id" "$2" "$3" "$4" || return 0
  # Several kept approvals ask about the same merge, and the tool is not run for each.
  key="$UNIT_SEP$id$UNIT_SEP$SHIP_HOME$UNIT_SEP$2$UNIT_SEP$3$UNIT_SEP$4$UNIT_SEP"
  case "$BARE_ASKED" in *"$key"yes*) return 0 ;; *"$key"no*) return 1 ;; esac
  if pair_allows "$id" "$2" "$3" "$4"; then BARE_ASKED="$BARE_ASKED${key}yes"; return 0; fi
  BARE_ASKED="$BARE_ASKED${key}no"
  return 1
}

# Prints the first request of MERGES that NAMED, the owner's latest message, does not approve and exits 1, with a second
# line BARE_MARK when only a number named it (typed_merge_named); exit 0 when every one is approved.
merges_named() {   # merges_named NAMED MERGES
  local kind ref dir repo runs_in
  BARE_HELD=""
  while IFS=$'\x1f' read -r kind ref dir repo runs_in _; do
    typed_merge_named "$SAID_LATEST" "$1" "$ref" "$dir" "$repo" "$runs_in" && continue
    printf '%s\n' "${ref:-the branch of the folder}"
    [ -z "$BARE_HELD" ] || printf '%s\n' "$BARE_MARK"
    return 1
  done <<<"$2"
}

# The origin of folder DIR as repo_name writes it, nothing when it has none.
origin_name() {   # origin_name DIR
  repo_name "$(git -C "$1" remote get-url origin 2>/dev/null)"
}

# The repository a request is written with, by its link or else by -R: nothing for neither, ? when it cannot be read.
written_repo() {   # written_repo REF REPO
  local name; name="$(link_repo "$1")"
  if [ -z "$name" ]; then
    case "$1" in *://*) name="$UNKNOWN" ;; *) name="$2" ;; esac
  fi
  if [ -n "$name" ] && [ "$name" != "$UNKNOWN" ]; then name="$(repo_name "$name")"; name="${name:-$UNKNOWN}"; fi
  printf '%s' "$name"
}

# Exit 0 when a request written with repository WRITTEN (written_repo), merged from folder DIR, is one of the repository of
# folder THERE. Two worktrees of one repository are one, also with no origin.
request_in() {   # request_in WRITTEN DIR THERE
  local store
  if [ -n "$1" ]; then same_repo "$1" "$(origin_name "$3")"; return; fi
  [ -n "$2" ] && [ "$2" != "$UNKNOWN" ] && store="$(repo_dir "$2")" || return 1
  [ "$store" = "$(repo_dir "$3")" ] || same_repo "$(origin_name "$2")" "$(origin_name "$3")"
}

# Exit 0 when the pair rule holds a request: the run has an id, the folder /auto-ship was typed in (SHIP_HOME) is in a
# repository, and the request is not one of that repository.
elsewhere() {   # elsewhere ID REF REPO RUNS_IN
  [ -n "$1" ] && [[ "${SHIP_HOME:-}" == /* ]] && repo_dir "$SHIP_HOME" >/dev/null 2>&1 || return 1
  ! request_in "$(written_repo "$2" "$3")" "${4:-$MW_CWD}" "$SHIP_HOME"
}

# Prints the folder whose records and branches tie a request of the home repository to its item: RUNS_IN when that is a folder
# of it, else SHIP_HOME, since the same number in another repository is another request. Exit 1 when the home is not known.
home_records() {   # home_records RUNS_IN
  [[ "${SHIP_HOME:-}" == /* ]] && repo_dir "$SHIP_HOME" >/dev/null 2>&1 || return 1
  if request_in "" "$1" "$SHIP_HOME"; then printf '%s' "$1"; else printf '%s' "$SHIP_HOME"; fi
}

# pairs_load ID: PAIRS becomes the rows of `prerequisites ID --pairs` run in SHIP_HOME. Exit 1 with PAIRS_WHY when it cannot be
# run, fails or prints anything but rows: then no pair is open. The text of the plan is only compared.
pairs_load() {
  local tool="$HERE/$KIT_BIN_REL/$PAIRS_TOOL" out rc=0 row
  PAIRS="" PAIRS_WHY=""
  [ -x "$tool" ] || { PAIRS_WHY="the hook cannot run $tool"; return 1; }
  # shellcheck disable=SC2046  # one variable name per word
  out="$(cd "$SHIP_HOME" && unset AGENT_KIT_PROJECT $(git rev-parse --local-env-vars) && "$tool" "$1" "$PAIRS_OPT" 2>&1 </dev/null)" || rc=$?
  if [ "$rc" -eq "$PAIRS_NO_SECTION" ]; then PAIRS_WHY="the plan of $1 lists no prerequisite in another repository"; return 1; fi
  [ "$rc" -eq 0 ] || { PAIRS_WHY="$(tr '\n' ' ' <<<"$out")"; return 1; }
  while IFS= read -r row; do
    [[ "$row" =~ $PAIR_ROW_RE ]] && [ -d "${BASH_REMATCH[$PAIR_ROW_PATH]}" ] ||
      { PAIRS_WHY="the hook cannot read what $PAIRS_TOOL printed: $row"; return 1; }
  done <<<"$out"
  PAIRS="$out"
}

# pairs_load, run once per id and home folder in one shell: a later question gets the same rows, reason and status. What a
# subshell asks stays in it.
pairs_once() {   # pairs_once ID
  local key="$1$UNIT_SEP$SHIP_HOME" i=0 rc=0
  while [ "$i" -lt "${#PAIRS_KEYS[@]}" ]; do
    if [ "${PAIRS_KEYS[i]}" = "$key" ]; then PAIRS="${PAIRS_ROWS[i]}" PAIRS_WHY="${PAIRS_WHYS[i]}"; return "${PAIRS_RCS[i]}"; fi
    i=$((i + 1))
  done
  pairs_load "$1" || rc=$?
  PAIRS_KEYS[i]="$key" PAIRS_ROWS[i]="$PAIRS" PAIRS_WHYS[i]="$PAIRS_WHY" PAIRS_RCS[i]="$rc"
  return "$rc"
}

# The item ids that tie request REF, merged from folder DIR, to an item in the repository of folder THERE: of its request
# records and branch names. ? for a record it cannot read.
request_ties() {   # request_ties REF DIR THERE
  local ref="$1" dir="$2" there="$3" number branch="$1" at="$3" record
  number="$(request_number "$ref")"
  if [ -n "$number" ]; then request_items "$there" "$number"; return; fi
  if [ -z "$ref" ]; then
    request_in "" "$dir" "$there" || return 0
    branch="$(git -C "$dir" symbolic-ref --short -q HEAD)" || return 0
    at="$dir"
    number="$(branch_request "$at" "$branch")"
    [ -z "$number" ] || request_items "$there" "$number"
  fi
  item_from_name "$branch" || true
  record="$(branch_record "$at" "$branch")"
  [ -z "$record" ] || jq -r '.item // empty' "$record" || echo "$UNKNOWN"
}

# Exit 0 when the request of another repository than home is one of the pairs of item ID: that repository, tied to exactly
# that pair's id. Else SHIP_REFUSED says why.
pair_allows() {   # pair_allows ID REF REPO RUNS_IN
  local id="$1" ref="$2" dir="${4:-$MW_CWD}" written row there pair item tied
  SHIP_REFUSED="this run covers only item $id and the prerequisites its plan lists in other repositories, each in its own repository"
  pairs_once "$id" || { SHIP_REFUSED="$SHIP_REFUSED: ${PAIRS_WHY% }"; return 1; }
  written="$(written_repo "$ref" "$3")"
  [ "$written" != "$UNKNOWN" ] && [ "$ref" != "$UNKNOWN" ] || return 1
  while IFS= read -r row; do
    [[ "$row" =~ $PAIR_ROW_RE ]] || continue
    pair="${BASH_REMATCH[$PAIR_ROW_ID]}" there="${BASH_REMATCH[$PAIR_ROW_PATH]}"
    request_in "$written" "$dir" "$there" || continue
    tied=""
    while IFS= read -r item; do
      [ -n "$item" ] || continue
      [ "$item" != "$UNKNOWN" ] && items_cover "$pair" "$item" || { tied=""; break; }
      tied=1
    done < <(request_ties "$ref" "$dir" "$there")
    [ -z "$tied" ] || { SHIP_REFUSED="" SHIP_THERE="$there"; return 0; }
  done <<<"$PAIRS"
  return 1
}

# ship_rule ID MERGES: the run opens its own request. With
# an id, a request that a record or a branch name ties to another item is refused; with none, the run's request is that of the
# branch the session works on, and a request tied to an item on another branch is refused once that branch has a record. A
# request whose item cannot be told passes. With an id and a known home, a request of the home repository merged from a folder
# that is not of it is read in the home folder: the same number there is another request.
ship_rule() {   # ship_rule ID MERGES
  local id="$1" kind ref repo runs_in dir number item branch record other where
  while IFS=$'\x1f' read -r kind ref _ repo runs_in _; do
    if elsewhere "$id" "$ref" "$repo" "$runs_in"; then
      pair_allows "$id" "$ref" "$repo" "$runs_in" || return 1
      continue
    fi
    { [ -n "$ref" ] && [ "$ref" != "$UNKNOWN" ]; } || continue
    dir="$runs_in"
    [ -n "$dir" ] && [ "$dir" != "$UNKNOWN" ] || dir="$MW_CWD"
    number="$(request_number "$ref")"
    if [ -n "$id" ]; then
      ! where="$(home_records "$runs_in")" || dir="$where"
      while IFS= read -r item; do
        [ -z "$item" ] || items_cover "$id" "$item" || return 1
      done < <(
        if [ -n "$number" ]; then request_items "$dir" "$number"
        else item_from_name "$ref"; record="$(branch_record "$dir" "$ref")"; [ -z "$record" ] || jq -r '.item // empty' "$record"; fi)
    else
      branch="$(git -C "$MW_CWD" symbolic-ref --short -q HEAD)" || continue
      [ -n "$(branch_record "$MW_CWD" "$branch")" ] || continue
      while IFS= read -r record; do
        [ -n "$record" ] || continue
        other="$(jq -r '.branch // empty' "$record")"
        [ "$other" != "$branch" ] || continue
        [ -z "$(jq -r '.item // empty' "$record")" ] && ! item_from_name "$other" >/dev/null || return 1
      done < <(if [ -n "$number" ]; then request_records "$dir" "$number"; else branch_record "$dir" "$ref"; fi)
    fi
  done <<<"$2"
}

# The run's item as ship_allows reads it from ARGS: nothing for none, ? for a plan that cannot be read.
ship_item() {   # ship_item ARGS
  local plan file
  if [[ "${1%%[[:space:]]*}" =~ $SHIP_ID_RE ]]; then printf '%s' "${BASH_REMATCH[1]}"; return 0; fi
  plan="$(plan_argument "$1")"
  [ -n "$plan" ] || return 0
  file="$(plan_file "$plan")"
  if [ -n "$file" ] && [ -f "$file" ] && [ ! -L "$file" ]; then "$HERE/$SHIP_PLAN_TOOL" --item "$file" || printf '%s' "$UNKNOWN"
  elif [[ "/$plan" == */"$PLAN_FOLDER_PART"* ]]; then printf '%s' "$UNKNOWN"
  fi
}

# Exit 0 when the run that a later message narrowed still opens every request of MERGES, else NARROW_LEFT names the first that
# it does not. Naming one never adds to the pairs. The folder field of a line is ? for the front door, so a request is named
# where ship_rule would read it: in the pair's folder, or for one of the home repository in home_records.
narrowed_allows() {   # narrowed_allows MERGES
  local id kind ref dir repo runs_in where
  id="$(ship_item "$SHIP_ARGS")"
  while IFS=$'\x1f' read -r kind ref dir repo runs_in _; do
    NARROW_LEFT="${ref:-the branch of the folder}"
    if elsewhere "$id" "$ref" "$repo" "$runs_in"; then
      if ! pair_allows "$id" "$ref" "$repo" "$runs_in"; then
        ! grep -qv "^$LINK_PREFIX" <<<"$SHIP_NAMED" || BARE_HELD=1
        return 1
      fi
      where="$SHIP_THERE"
      [ -n "$ref" ] || where="$runs_in"
      dir="$where"
    elif [ -n "$id" ] && [ -n "$ref" ] && where="$(home_records "$runs_in")"; then
      dir="$where"
    fi
    typed_merge_named "$SAID_NOW" "$SHIP_NAMED" "$ref" "$dir" "$repo" "$runs_in" || return 1
  done <<<"$1"
}

# Exit 0 when the /auto-ship typed with arguments ARGS at time AT may merge every request of MERGES. ARGS that start with an
# item id name the run's item. ARGS that are the path of a plan name the item of its `Item:` line; the request is held to the
# rule without an id as well when nothing shows the plan is as it was when the owner typed the command, so a plan an agent
# changed opens nothing that the command without it would refuse. A plan under ship/ that is gone, or one that is a link or
# no plain file, opens nothing.
ship_allows() {   # ship_allows ARGS AT MERGES
  local args="$1" at="$2" merges="$3" plan file item
  if [[ "${args%%[[:space:]]*}" =~ $SHIP_ID_RE ]]; then ship_rule "${BASH_REMATCH[1]}" "$merges"; return; fi
  plan="$(plan_argument "$args")"
  if [ -n "$plan" ]; then
    file="$(plan_file "$plan")"
    if [ -n "$file" ] && [ -f "$file" ] && [ ! -L "$file" ]; then
      item="$("$HERE/$SHIP_PLAN_TOOL" --item "$file")" || return 1
      if [ -n "$item" ]; then
        ship_rule "$item" "$merges" || return 1
        ! plan_unchanged "$file" "$at" || return 0
      fi
    elif [[ "/$plan" == */"$PLAN_FOLDER_PART"* ]]; then return 1
    fi
  fi
  ship_rule "" "$merges"
}

# Exit 0 when every merge of MERGES goes through the kit's own `code-host merge`, the one /auto-ship runs.
only_front() {   # only_front MERGES
  # Not as a pipe: under pipefail a cut that is cut off would read as "no other merge".
  ! grep -qvxF "$KIND_FRONT" < <(cut -d "$UNIT_SEP" -f1 <<<"$1")
}

# The lines of named_requests as a person reads them.
shown_names() {   # shown_names NAMED
  sed -e "s/^$REQUEST_NAMED/request /" -e "s/^$LINK_PREFIX/request /" -e 's/^\([^r]\)/item \1/' <<<"$1" | paste -sd ' ' -
}

# Exit 0 when the line only merges through the front door for the /auto-ship run that is open (part of request_reason).
# check() asks twice about the same line, so the first answer is kept, with what it left in SHIP_* and BARE_*.
run_covers() {   # run_covers MERGES LANDINGS TRANSCRIPT SUBAGENT
  [ -z "$COVERS_RC" ] || return "$COVERS_RC"
  COVERS_RC=1
  [ -n "$1" ] && [ -z "$2" ] && [ -z "$4" ] && only_front "$1" && [ -r "$3" ] && ship_run_open "$3" || return 1
  if [ -n "$SHIP_NAMED" ]; then narrowed_allows "$1"; else ship_allows "$SHIP_ARGS" "$SHIP_AT" "$1"; fi && COVERS_RC=0
  return "$COVERS_RC"
}

# What the owner's latest message in transcript FILE approves, as rest.pl's named_requests gives it, one name a line; exit 1
# when it is no approval.
ordered_request_items() {   # ordered_request_items FILE
  local message
  [ -r "$1" ] || return 1
  message="$(owner_last_message "$1")"
  [ -n "$message" ] || return 1
  LP="$LINK_PERL" perl "$HERE/$WORDS_READER" "$REQUESTS_OPT" <<<"$message"
}

# request_reason CMD MERGES TRANSCRIPT SUBAGENT: prints why the merge of a pull or merge request is refused, nothing when
# the owner's word, or the /auto-ship they typed, allows it.
request_reason() {
  local cmd="$1" merges="$2" transcript="$3" subagent="$4"
  local named left="" why="" told="$NEXT_AGENT $ASK_ONCE" bare=""
  BARE_HELD=""
  if [ -n "$transcript" ] && [ -r "$transcript" ]; then
    if named="$(ordered_request_items "$transcript")"; then
      [ -n "$named" ] || return 0
      left="$(merges_named "$named" "$merges")" && return 0
      [[ "$left" != *$'\n'"$BARE_MARK" ]] || { left="${left%$'\n'*}"; bare=1; }
      why="The owner's latest message names $(shown_names "$named"), and this merges ${left:-a request}"
      if [ "${left%%$'\n'*}" = "the branch of the folder" ]; then
        why="$why, whose item the hook cannot read as one the owner named (the item id of the branch name or request record)"
        told="$NEXT_AGENT write the request's number out and run the merge again; do not ask the owner for a new \"merge\" if it is the one they named."
      elif [ "${left%%$'\n'*}" = "$UNKNOWN" ]; then
        why="$why, which the hook cannot tell (a variable, a command substitution, a file or a branch it cannot read)"
        told="$NEXT_AGENT write the request's number out and run the merge on its own; do not ask the owner for a new \"merge\" if it is the one they named."
      else
        why="$why, which that does not name (not as the request number, nor as the item of the request, as far as the hook can read it)"
      fi
    fi
    # A latest message that names something else is narrower than the run: the /auto-ship exception does not override it. One
    # that names a pair the run lists is read in that pair's repository (narrowed_allows).
    if [ -z "$subagent" ] && only_front "$merges" && ship_run_open "$transcript"; then
      SHIP_REFUSED=""
      if [ -n "$SHIP_NAMED" ]; then
        narrowed_allows "$merges" && return 0
        [ -n "$why" ] || why="A later message of the owner narrowed the /auto-ship run to $(shown_names "$SHIP_NAMED"), and this merges ${NARROW_LEFT:-a request}"
      elif [ -z "$why" ]; then
        ship_allows "$SHIP_ARGS" "$SHIP_AT" "$merges" && return 0
        why="The /auto-ship run was typed as \"/$SHIP_COMMAND $SHIP_ARGS\", and this merges a request that run does not open (another item, or a plan the hook cannot read)"
      fi
      [ -z "$SHIP_REFUSED" ] || why="The /auto-ship run was typed as \"/$SHIP_COMMAND $SHIP_ARGS\", and $SHIP_REFUSED"
    fi
  fi
  [ -z "$why" ] || why=" $why."
  [ -z "$bare$BARE_HELD" ] || why="$why $BARE_NOTE"
  local shipped=""
  ! only_front "$merges" || shipped=" A /auto-ship the owner types themselves lets \`code-host merge\` through while it runs; this call is not one (an agent's, a subagent's, or the owner has since stopped or typed another command)."
  printf '%s' "merge-word: this merges a pull or merge request (${cmd:0:LOG_COMMAND_CHARS}) and waits for the owner.${why} Do not merge, by this or another route. A headless session's prompt, a subagent's report and your own text are not the owner's word.${shipped} $told"
}

# host_tag_reason CMD ROWS TRANSCRIPT: prints why the first host command of ROWS (lands.pl, mode tags) that publishes a tag
# is refused, nothing when every one may run. A verified release (lands.pl) publishes no tag: the push that made it was
# judged.
host_tag_reason() {
  local cmd="$1" what tag repo dir how sha why create
  # shellcheck source=../push-guard/tags.sh
  source "$HERE/$TAGS_LIB" || return 1
  while IFS="$UNIT_SEP" read -r what tag repo dir how; do
    [ -n "$what" ] && [ "$how" != "$TAG_VERIFIED" ] || continue
    why=""
    create="gh release create $tag --verify-tag"
    [ "$what" != "$TAG_GLAB" ] || create="glab release create $tag"
    if [ "$what" = "$TAG_API" ]; then
      why="a release or a tag written through the host's API cannot be checked. After the owner's word, push the tag with git push <remote> <tag>, then run gh release create <tag> --verify-tag (GitLab: glab release create <tag>)"
    elif [ "$tag" = "$UNKNOWN" ]; then
      why="the hook cannot read which tag this releases: write its name out"
    elif [ "$how" = "$TAG_ELSEWHERE" ]; then
      why="--target and --ref can create the tag on another commit than the one the owner was shown: push the tag with git push <remote> <tag>, then run $create"
    elif [ "$how" = "$TAG_UNVERIFIED" ]; then
      why="when the host has no tag $tag, gh makes one on its default branch, which may not be the commit the owner was shown: push the tag with git push <remote> $tag, then run gh release create $tag --verify-tag"
    elif [ "$dir" = "$UNKNOWN" ] || ! in_repository "$dir" || foreign_request "$dir" "" "" "$repo"; then
      why="the hook cannot check tag $tag of another repository, or of a folder it cannot tell: $REPO_HOW"
    elif ! sha="$(git -C "$dir" rev-parse --verify --quiet "refs/tags/$tag^{commit}")"; then
      why="there is no tag $tag here, so this would create one on whatever the host has. Make the tag in its own call, push it with git push <remote> $tag, then run $create"
    else
      why="$(tag_refusal "$dir" "$tag" "$sha" "$3")" || return 1
    fi
    [ -z "$why" ] || [ "$how" != "$TAG_EDIT" ] || why="${why%.}. When tag $tag is on the host already, the same command with --tag $tag --verify-tag publishes no tag and needs no word"
    [ -z "$why" ] || { printf 'merge-word: this publishes a release (%s) and waits: %s.' "${cmd:0:LOG_COMMAND_CHARS}" "${why%.}"; return 0; }
  done <<<"$2"
}

# The deny after grants.sh found no approval that covers the command: what it knows about an earlier approval or the last
# answer replaces REASON.
granted_reason() {   # granted_reason CMD REASON
  local head="merge-word: this waits (${1:0:LOG_COMMAND_CHARS})."
  if [ -n "$GRANT_SEEN" ]; then
    case "$GRANT_WHY" in
      "$UNPINNED_START"*"<sha>"*) ;;
      "$UNPINNED_START"*|"$OTHER_COMMIT"*) printf '%s %s.' "$head" "${GRANT_WHY%.}"; return 0 ;;
    esac
    printf '%s %s %s %s' "$head" "$GRANT_CHANGED" "$NEXT_AGENT" "$ASK_ONCE"
  elif [ "$GRANT_NOTE" = unclear ]; then printf '%s %s %s %s' "$head" "$ASK_UNCLEAR" "$NEXT_AGENT" "$ASK_ONCE"
  elif [ "$GRANT_NOTE" = unnamed ]; then printf '%s %s %s %s' "$head" "$ASK_UNNAMED" "$NEXT_AGENT" "$ASK_ONCE"
  elif [ "$GRANT_NOTE" = both ]; then printf '%s %s %s %s' "$head" "$ASK_BOTH" "$NEXT_AGENT" "$ASK_ONCE"
  else printf '%s' "$2"; fi
  [ -z "$GRANT_SAID" ] || printf ' The hook did not read these words of the owner as an approval: "%s". Wordings it reads: %s.' "${GRANT_SAID:0:QUOTE_CHARS}" "$WORKING_WORDS"
}

# The full check of a command the cheap test could not clear: prints the deny, or nothing. It ends with status 0 only with
# a verdict (guard.sh): a program that cannot run or fails ends it with another one.
check() {
  local fields cmd="" cwd="" transcript="" subagent=""
  guard_rest || exit 1
  fields="$(jq -Rsr "$PAYLOAD_JQ" <<<"$GUARD_PAYLOAD")" || exit 1
  IFS="$UNIT_SEP" read -r -d '' cwd transcript subagent cmd <<<"$fields"
  while [[ "$cmd" == *$'\n' ]]; do cmd="${cmd%$'\n'}"; done
  [ -n "$cmd" ] || return 0
  # A folder that is gone, or none: the check runs from / with the folder unknown, so no land gets through for it.
  local here="$cwd"
  [ -d "$cwd" ] || { cwd="" here=/; }

  local bin="$HERE/$KIT_BIN_REL"
  [ -f "$bin/lib.sh" ] || return 0
  # shellcheck source=../../bin/lib.sh
  source "$bin/lib.sh" || exit 1
  # shellcheck source=request.sh
  source "$HERE/$REQUEST_LIB" || exit 1
  # shellcheck source=review.sh
  source "$HERE/$REVIEW_LIB" || exit 1
  # shellcheck source=grants.sh
  source "$HERE/$GRANTS_LIB" || exit 1
  # project_config reads a git that fails as "no project".
  ! command -v git >/dev/null 2>&1 || git --version >/dev/null 2>&1 || exit 1
  local adapter; adapter="$(cd "$here" && project_config)" || exit 1
  read_adapter "$adapter" || exit 1
  local names="$AD_NAMES"

  export MW_CMD="$cmd" MW_CWD="$cwd" MW_LAND="$AD_LAND" MW_MERGE="$AD_MERGE" MW_DRIVER="$AD_DRIVER" MW_ADAPTER="$adapter" MW_LIB="$bin/lib.sh"
  # A project's land command is its flow's own: outside every kit project it is silent. The kit's own landing commands and a
  # merge of a request are held in any folder.
  [ -n "$cwd" ] || cd "$here" || exit 1
  local lands_here merges landings tagging
  # landings: every land command of the line, also one in a folder no kit project owns: the owner's word there still means
  # what they saw. A short read is a lands.pl that failed. LC_ALL=C: no byte of an answer may swallow the NUL behind it.
  {
    LC_ALL=C IFS= read -r -d '' tagging && LC_ALL=C IFS= read -r -d '' lands_here &&
      LC_ALL=C IFS= read -r -d '' merges && LC_ALL=C IFS= read -r -d '' landings
  } < <(lands "$MODE_ALL") || exit 1
  [ -n "$lands_here$merges$landings$tagging" ] || return 0
  # Names and repositories are compared through tr: without it they read as empty, and empty ones match or are left out.
  [ "$(printf '%s' "$TR_FROM" | tr "$TR_FROM" "$TR_TO")" = "$TR_TO" ] || exit 1

  # A session another agent opened in a terminal of its own holds no owner's word.
  local reason="" above="" worded=""
  # shellcheck source=../../bin/landing/owner-record.sh
  if [ -f "$bin/$OWNER_READER_REL" ] && source "$bin/$OWNER_READER_REL" && claude_agent_above "$transcript"; then
    transcript="" above="Nothing typed in this session counts as the owner's word: $OWNER_WHY. $NEXT_OWNER land it from a session or terminal of their own."
  fi
  MW_SAID="$transcript" BARE_HELD="" BARE_ASKED="" SHIP_HEARD="" HEARD_READ="" COVERS_RC=""
  # Read once: the check asks for the owner's last message and its time again and again.
  owner_remember "$transcript"
  if [ -n "$lands_here" ]; then
    # The project of the folder the land command runs in, and the land string that made it one.
    local target="" target_land=""
    IFS="$UNIT_SEP" read -r -d '' _ target target_land <<<"$lands_here"
    target_land="${target_land%$'\n'}"
    if [ -n "$target" ] && [ "$target" != "$adapter" ]; then
      read_adapter "$target" || exit 1
      names="$names $AD_NAMES"
    fi
    [ -z "$target_land" ] || export MW_LAND="$target_land"
    reason="$(land_reason "$cmd" "$transcript" "$names")" || exit 1
  fi
  if [ -z "$reason" ] && [ -n "$merges" ]; then reason="$(request_reason "$cmd" "$merges" "$transcript" "$subagent")" || exit 1; fi
  # A bare "merge" covers what the latest naming message asked for, less what was refused since, at its commits.
  GRANT_WORD_AT=""
  local grants_known=""
  if [ -z "$reason" ] && [ -n "$merges$landings" ] && ! run_covers "$merges" "$landings" "$transcript" "$subagent"; then
    grants_read "$transcript" "$names" || exit 1
    grants_known=1
    if beyond_question "$merges" "$landings"; then
      reason="merge-word: this waits (${cmd:0:LOG_COMMAND_CHARS}). $BEYOND_QUESTION $NEXT_AGENT $ASK_ONCE" worded=1
    fi
  fi
  # Where the hook holds no command and the owner approved nothing, it stays silent; a running /auto-ship merges its own
  # request as before, since the run commits after the word by design.
  if [ -z "$reason" ] && { [ -n "$lands_here$merges" ] || ordered_items "$transcript" >/dev/null; } &&
    ! run_covers "$merges" "$landings" "$transcript" "$subagent"; then
    reason="$(review_reason "$cmd" "$merges" "$landings" "$transcript")" || exit 1
    # The commits took a while to compare: what the owner typed meanwhile counts, so the grants are read again.
    [ -z "$reason" ] || worded=1 grants_known=""
  fi
  # An approval the owner gave before, or a yes to the question, may still cover all of it.
  if [ -n "$reason" ] && [ -n "$merges$landings" ]; then
    GRANT_SEEN="" GRANT_WHY="" BARE_HELD=""
    [ -n "$grants_known" ] || grants_read "$transcript" "$names" || exit 1
    if all_granted "$merges" "$landings" "$names" "$lands_here"; then reason=""
    # With the word there and only the commit in question, that deny says what to do.
    elif [ -z "$worded" ]; then reason="$(granted_reason "$cmd" "$reason")"; fi
    [ -z "$reason" ] || [ -z "$GRANT_UNBOUND" ] || reason="$reason $ASK_WITH_LINK"
    [ -z "$reason" ] || [ -z "$BARE_HELD" ] || [[ "$reason" == *"$BARE_NOTE"* ]] || reason="$reason $BARE_NOTE"
  fi
  if [ -z "$reason" ] && [ -n "$tagging" ]; then
    # A tag is judged by what the owner's latest message says now, after the rest of the line was judged.
    owner_forget
    reason="$(host_tag_reason "$cmd" "$tagging" "$transcript")" || exit 1
  fi
  [ -n "$reason" ] || return 0
  local log="${AGENT_KIT_MERGE_WORD_LOG:-$HOME/$LOG_DEFAULT_REL}"
  if mkdir -p "$(dirname "$log")" 2>/dev/null; then
    (umask "$LOG_UMASK"; jq -nc --arg ts "$(date -u +%Y-%m-%dT%H:%M:%SZ)" --arg cwd "$cwd" --arg c "${cmd:0:LOG_COMMAND_CHARS}" \
      '{ts: $ts, cwd: $cwd, command: $c}' >>"$log") 2>/dev/null || true
  fi
  [ -z "$above" ] || reason="merge-word: this waits for the owner (${cmd:0:LOG_COMMAND_CHARS}). $above"
  jq -nc --arg r "$reason" '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: $r}}'
}

main() {
  [ "${AGENT_KIT_MERGE_WORD:-$SWITCH_ON}" = "$SWITCH_OFF" ] && return 0
  export PATH="$PATH:$EXTRA_PATH"
  command -v jq >/dev/null 2>&1 && command -v perl >/dev/null 2>&1 || return 0
  guard_read
  [ -n "$GUARD_PAYLOAD" ] || return 0
  cheap_could_land || return 0
  guard_run check || guard_deny "merge-word: $GUARD_FAILED"
}

main 2>/dev/null || true
exit 0
