#!/usr/bin/env bash
# kit/bin/outcomes/outcome landed N [--commit SHA] [--via TEXT] [--date D]: appends one `landed` event to the outcome log
# ($AGENT_KIT_OUTCOME_LOG, else ~/.local/state/agent-kit/outcomes.jsonl), once per item and commit.
# Fixture repos and ids are made up; the log lives in the temp dir.
source "$(dirname "$0")/../lib/revert-lib.sh"
readonly EXIT_USAGE=2 PARALLEL_WRITERS=25 SNIPPET_CHARS=200 WANT_FIRST_LANDED=2 WANT_NEW_LINES_AFTER_OTHER=2
readonly ITEM_FIRST=5 ITEM_HASH=6 ITEM_MERGE=7 ITEM_SQUASH=8 ITEM_VIA=9 ITEM_NO_DATE=10 ITEM_NO_REFS=98 ITEM_OTHER=55
readonly ITEM_APPEND=70 ITEM_LINKED=71 ITEM_SUBDIR=72 ITEM_DEFAULT_LOG=80 ITEM_DOTTED=20.1
readonly BASH3_VERSION=3.2 RE_BASH3='version 3\.'
need "$outcome"

r="$tmp/repo"; mkrepo "$r"
land "$r" "$ITEM_MERGE"; m7="$LANDED"                 # merge commit with Refs: #7
land "$r" "$ITEM_SQUASH" squash; s8="$LANDED"          # one-parent commit with Refs: #8
echo later >"$r/later.txt"; git -C "$r" add -A; git -C "$r" commit -q -m "A later commit with no trailer"
tip="$(head_of "$r")"

# --- --help ------------------------------------------------------------------------------------------------------------
run "$r" "$outcome" --help; eq "--help exits 0" 0 "$rc"
contains "--help shows usage" "Usage: kit/bin/outcomes/outcome" "$out"

# --- one landed event, every field ----------------------------------------------------------------------------------------
run "$r" "$outcome" landed "$ITEM_FIRST" --commit "$m7" --date 2026-11-03; eq "landed $ITEM_FIRST exits 0" 0 "$rc"
eq "one line written" 1 "$(nevents)"
line="$(head -n 1 "$log" 2>/dev/null)"
eq "keys are exactly project, item, event, date, commit, via" '["commit","date","event","item","project","via"]' "$(jq -c 'keys' <<<"$line" 2>/dev/null)"
eq "project is the main worktree's absolute path" "$r" "$(jq -r '.project' <<<"$line" 2>/dev/null)"
eq "item is the string 5" "string $ITEM_FIRST" "$(jq -r '"\(.item|type) \(.item)"' <<<"$line" 2>/dev/null)"
eq "event" landed "$(jq -r '.event' <<<"$line" 2>/dev/null)"
eq "date is --date's" 2026-11-03 "$(jq -r '.date' <<<"$line" 2>/dev/null)"
eq "commit is --commit's full sha" "$m7" "$(jq -r '.commit' <<<"$line" 2>/dev/null)"
eq "via defaults to playtest" playtest "$(jq -r '.via' <<<"$line" 2>/dev/null)"
eq "the log's folder was created" yes "$([ -d "$tmp/state/deeper" ] && echo yes || echo no)"

# --- the item id --------------------------------------------------------------------------------------------------------------
run "$r" "$outcome" landed "#$ITEM_HASH" --commit "$m7" --date 2026-11-03; eq "a leading # is accepted" 0 "$rc"
eq "the # is stripped" 1 "$(nevents ".item == \"$ITEM_HASH\"")"
run "$r" "$outcome" landed B228 --commit "$m7" --date 2026-11-03; eq "a non-numeric id" 0 "$rc"
eq "B228 is logged as given" 1 "$(nevents '.item == "B228"')"
run "$r" "$outcome" landed "$ITEM_DOTTED" --commit "$m7" --date 2026-11-03; eq "a dotted id" 0 "$rc"
eq "20.1 is logged as given" 1 "$(nevents ".item == \"$ITEM_DOTTED\"")"

# --- --via and the date -------------------------------------------------------------------------------------------------------
run "$r" "$outcome" landed "$ITEM_VIA" --commit "$m7" --via "by hand with spaces" --date 2026-11-04; eq "--via" 0 "$rc"
eq "--via text is stored" "by hand with spaces" "$(events ".item == \"$ITEM_VIA\"" | jq -r '.via' | head -n 1)"
before="$(date +%Y-%m-%d)"
run "$r" "$outcome" landed "$ITEM_NO_DATE" --commit "$m7"; eq "no --date" 0 "$rc"
after="$(date +%Y-%m-%d)"
d10="$(events ".item == \"$ITEM_NO_DATE\"" | jq -r '.date' | head -n 1)"
case "$d10" in "$before"|"$after") ;; *) echo "  no --date: the event is dated '$d10', want today ($before)"; fails=$((fails+1)) ;; esac

# --- the commit default: landed-refs on the local dev branch, else the dev branch tip -----------------------------------------
run "$r" "$outcome" landed "$ITEM_MERGE" --date 2026-11-05; eq "no --commit, item has a Refs trailer" 0 "$rc"
eq "the default is the commit landed-refs finds (full sha)" "$m7" "$(events ".item == \"$ITEM_MERGE\"" | jq -r '.commit' | head -n 1)"
run "$r" "$outcome" landed "$ITEM_SQUASH" --date 2026-11-05; eq "no --commit, one-parent landing" 0 "$rc"
eq "the default is the squash commit" "$s8" "$(events ".item == \"$ITEM_SQUASH\"" | jq -r '.commit' | head -n 1)"
git -C "$r" checkout -q -b side; echo side >"$r/side.txt"; git -C "$r" add -A; git -C "$r" commit -q -m "Work on a side branch"
run "$r" "$outcome" landed "$ITEM_NO_REFS" --date 2026-11-05; eq "no --commit, no Refs trailer, another branch checked out" 0 "$rc"
eq "the default is the local dev branch tip, not HEAD" "$tip" "$(events ".item == \"$ITEM_NO_REFS\"" | jq -r '.commit' | head -n 1)"
git -C "$r" checkout -q develop

# --- the same item and commit is written once ---------------------------------------------------------------------------------
before_n="$(nevents)"
run "$r" "$outcome" landed "$ITEM_FIRST" --commit "$m7" --date 2026-11-03; eq "second write of the same item and commit" 0 "$rc"
contains "says it is already recorded" "outcome: already recorded" "$out"
eq "no second line" "$before_n" "$(nevents)"
run "$r" "$outcome" landed "$ITEM_FIRST" --commit "$m7" --date 2026-12-01 --via other; eq "same item and commit, another date" 0 "$rc"
contains "another date does not make it new" "outcome: already recorded" "$out"
eq "still no second line" "$before_n" "$(nevents)"
run "$r" "$outcome" landed "$ITEM_FIRST" --commit "$s8" --date 2026-11-03; eq "same item, another commit (landed again)" 0 "$rc"
eq "a new commit is a new line" "$((before_n + 1))" "$(nevents)"
eq "item $ITEM_FIRST now has two landed lines" "$WANT_FIRST_LANDED" "$(nevents ".item == \"$ITEM_FIRST\" and .event == \"landed\"")"
run "$r" "$outcome" landed "$ITEM_OTHER" --commit "$m7" --date 2026-11-03; eq "another item, same commit" 0 "$rc"
eq "another item is a new line" "$((before_n + WANT_NEW_LINES_AFTER_OTHER))" "$(nevents)"

# --- the log is appended to, and every line is JSON ----------------------------------------------------------------------------
seed /some/other/project 1 reverted 2026-01-01 "$(sha40 1)"
n="$(nevents)"
run "$r" "$outcome" landed "$ITEM_APPEND" --commit "$m7" --date 2026-11-06; eq "append after a foreign line" 0 "$rc"
eq "one line more" "$((n + 1))" "$(nevents)"
eq "the foreign line is untouched" 1 "$(nevents '.project == "/some/other/project"')"
bad=0; while IFS= read -r l; do jq -e . >/dev/null 2>&1 <<<"$l" || bad=$((bad + 1)); done <"$log"
eq "every line is one JSON object" 0 "$bad"
eq "lines of the log equal its events" "$(nevents)" "$(wc -l <"$log" | tr -d ' ')"

# --- the project is the main worktree, also from a linked worktree and from a subfolder ----------------------------------------
git -C "$r" worktree add -q -b wt-branch "$tmp/linked" develop
run "$tmp/linked" "$outcome" landed "$ITEM_LINKED" --commit "$m7" --date 2026-11-06; eq "from a linked worktree" 0 "$rc"
eq "project is the main worktree, not the linked one" "$r" "$(events ".item == \"$ITEM_LINKED\"" | jq -r '.project' | head -n 1)"
mkdir -p "$r/sub/dir"
run "$r/sub/dir" "$outcome" landed "$ITEM_SUBDIR" --commit "$m7" --date 2026-11-06; eq "from a subfolder" 0 "$rc"
eq "project from a subfolder" "$r" "$(events ".item == \"$ITEM_SUBDIR\"" | jq -r '.project' | head -n 1)"

# --- parallel appends: one write of one line each ----------------------------------------------------------------------------------
rm -f "$log"
pids=()
for i in $(seq 1 "$PARALLEL_WRITERS"); do ( cd "$r" && "$outcome" landed "p$i" --commit "$m7" --date 2026-11-07 >/dev/null 2>&1 ) & pids+=("$!"); done
for p in "${pids[@]}"; do wait "$p"; done
eq "$PARALLEL_WRITERS parallel writers, $PARALLEL_WRITERS lines" "$PARALLEL_WRITERS" "$({ wc -l <"$log"; } 2>/dev/null | tr -d ' ')"
bad=0; while IFS= read -r l; do jq -e '.event == "landed"' >/dev/null 2>&1 <<<"$l" || bad=$((bad + 1)); done 2>/dev/null <"$log"
eq "$PARALLEL_WRITERS parallel writers, no torn line" 0 "$bad"
eq "$PARALLEL_WRITERS distinct items" "$PARALLEL_WRITERS" "$(jq -r '.item' "$log" 2>/dev/null | sort -u | wc -l | tr -d ' ')"

# --- without AGENT_KIT_OUTCOME_LOG: the state folder stage-log uses --------------------------------------------------------------------
out="$( cd "$r" && env -u AGENT_KIT_OUTCOME_LOG "$outcome" landed "$ITEM_DEFAULT_LOG" --commit "$m7" --date 2026-11-08 2>&1 )"; rc=$?
eq "default log, exit" 0 "$rc"
eq "default log is \$HOME/.local/state/agent-kit/outcomes.jsonl" 1 "$(jq -c "select(.item == \"$ITEM_DEFAULT_LOG\")" "$HOME/.local/state/agent-kit/outcomes.jsonl" 2>/dev/null | wc -l | tr -d ' ')"

# --- macOS /bin/bash $BASH3_VERSION: outcome_record with no extra JSON (6 arguments) must work --------------------------------------------------
if /bin/bash --version 2>/dev/null | head -n 1 | grep -q "$RE_BASH3"; then
  rm -f "$log"
  out="$( cd "$r" && /bin/bash "$outcome" landed "$ITEM_MERGE" --commit "$m7" --date 2026-11-09 2>&1 )"; rc=$?
  eq "/bin/bash $BASH3_VERSION: landed $ITEM_MERGE exits 0" 0 "$rc"
  eq "/bin/bash $BASH3_VERSION: one line written" 1 "$(nevents)"
  eq "/bin/bash $BASH3_VERSION: the item is the string $ITEM_MERGE" "$ITEM_MERGE" "$(events | jq -r '.item' 2>/dev/null | head -n 1)"
  eq "/bin/bash $BASH3_VERSION: the event is landed" landed "$(events | jq -r '.event' 2>/dev/null | head -n 1)"
  case "$out" in *"bad substitution"*|*"could not write"*|*"parse error"*) echo "  /bin/bash $BASH3_VERSION: a shell error leaked: $(head -c "$SNIPPET_CHARS" <<<"$out")"; fails=$((fails+1)) ;; esac
else
  echo "  skipped: /bin/bash is not 3.x ($(/bin/bash --version 2>/dev/null | head -n 1)), so the bash $BASH3_VERSION case did not run"
fi

# --- usage errors exit 2 --------------------------------------------------------------------------------------------------------------
rm -f "$log"
run "$r" "$outcome"; eq "no arguments" "$EXIT_USAGE" "$rc"
run "$r" "$outcome" landed; eq "landed without an item" "$EXIT_USAGE" "$rc"
run "$r" "$outcome" landed 'a b'; eq "id with a space" "$EXIT_USAGE" "$rc"
run "$r" "$outcome" landed ../x; eq "id with a slash" "$EXIT_USAGE" "$rc"
run "$r" "$outcome" landed .hidden; eq "id starting with a dot" "$EXIT_USAGE" "$rc"
run "$r" "$outcome" landed "$ITEM_FIRST" --date tomorrow; eq "a --date that is not YYYY-MM-DD" "$EXIT_USAGE" "$rc"
run "$r" "$outcome" landed "$ITEM_FIRST" --commit; eq "--commit without a value" "$EXIT_USAGE" "$rc"
run "$r" "$outcome" landed "$ITEM_FIRST" --bogus; eq "unknown option" "$EXIT_USAGE" "$rc"
run "$r" "$outcome" sold "$ITEM_FIRST"; eq "unknown event word" "$EXIT_USAGE" "$rc"
run "$r" "$outcome" reverted "$ITEM_FIRST" --commit "$m7"; eq "reverted is not a public command" "$EXIT_USAGE" "$rc"
eq "no usage error wrote a line" 0 "$(nevents)"
mkdir -p "$tmp/nogit"
run "$tmp/nogit" "$outcome" landed "$ITEM_FIRST" --commit "$m7"; eq "outside a git worktree" "$EXIT_USAGE" "$rc"
nojq="$tmp/nojq"; nojq_bin "$nojq"
out="$( cd "$r" && PATH="$nojq" "$outcome" landed "$ITEM_FIRST" --commit "$m7" 2>&1 )"; rc=$?; eq "jq missing" "$EXIT_USAGE" "$rc"
contains "jq missing says jq" "jq" "$out"

exit "$fails"
