#!/usr/bin/env bash
# The ship commands run every slice of a parent. First what kit/docs/ship-workflow.md says (key tokens, not sentences), then a
# fixture run the way the workflow orders it: children-snapshot, one brief per open subtask from source.json, slice-run in mode
# ship with the stub worker. A planted instruction in a subtask by someone else reaches no prompt, brief, record, commit or
# output. No network, no real host, model or T3.
# reads: kit/docs kit/bin/slices kit/bin/reader kit/bin/ship kit/bin/stages
source "$(dirname "$0")/../lib/lib.sh"
cd "$src" || exit 1
# shellcheck source=../reader/reader-stub.sh
source "$src/tests/reader/reader-stub.sh"
readonly GAP=200
readonly GAP_SHORT=80
# The grep of a Mac refuses a count over 255, so the 400 characters here are two runs in a row.
readonly WIDE_GAP=".{0,$GAP}.{0,$GAP}"
# exit codes as the workflow text names them (the fixture run takes its own from the library)
readonly EXIT_RUN_AGAIN=3 EXIT_ALL_CLOSED=5 EXIT_ORDER_UNCLEAR=6
readonly SNAPSHOT_TOOL="$src/kit/bin/slices/children-snapshot"
readonly SHIP_MODEL=claude-sonnet-9
readonly FROM_OTHERS="From someone else's text (a reader's summary)"
doc=kit/docs/ship-workflow.md
tools=docs/reference/tools.md
bad() { echo "  $1"; fails=$((fails+1)); }
has() { grep -Eiq -- "$2" <<<"$3" || bad "$1: no match for /$2/"; }
flat() { tr '\n' ' ' <"$1" 2>/dev/null | tr -s ' \t'; }
near() { printf '(%s).{0,%s}(%s)|(%s).{0,%s}(%s)' "$1" "$GAP" "$2" "$2" "$GAP" "$1"; }

# --- the workflow text --------------------------------------------------------------------------------------------------
D="$(flat "$doc")"
has "doc: the order comes from build-order" 'build-order' "$D"
has "doc: without a planning handoff, children-snapshot" 'children-snapshot' "$D"
has "doc: all subtasks closed is a question" "$(near "exit ${EXIT_ALL_CLOSED}" 'question|ask')" "$D"
has "doc: an unclear order is asked once, before anything starts" "$(near "exit ${EXIT_ORDER_UNCLEAR}" 'once|before')" "$D"
has "doc: the confirmed order" '--order-confirmed' "$D"
has "doc: each subtask needs XS or S" "$(near 'subtask' 'XS or S')" "$D"
has "doc: M or above stops for /planning" "$(near 'M or (above|larger)' '/planning')" "$D"
has "doc: an XL stops, with or without subtasks" 'XL.{0,'"$GAP"'}with or without|with or without.{0,'"$GAP"'}XL' "$D"
has "doc: open subtasks count as slices for the route" '--has-subtasks' "$D"
has "doc: a brief per open slice" "$(near 'brief\.md' 'each (open )?slice')" "$D"
has "doc: the session runs slice-run in mode ship" 'slice-run [^`]*--mode ship' "$D"
has "doc: runner t3 in T3 Code" '--runner t3' "$D"
has "doc: its own provider and executed model" "$(near '--runner t3' "provider.{0,${GAP_SHORT}}executed model|executed model")" "$D"
has "doc: runner claude in Claude Code" '--runner claude' "$D"
has "doc: exit ${EXIT_RUN_AGAIN} runs again in the same turn" "$(near "exit ${EXIT_RUN_AGAIN}" 'again')" "$D"
has "doc: exit 4 interrupts the thread" 't3_thread_interrupt' "$D"
has "doc: and tells slice-run" 'slice-run <?N>? --interrupted' "$D"
has "doc: exit ${EXIT_ALL_CLOSED} is one message with every question" "$(near "exit ${EXIT_ALL_CLOSED}" 'one message')" "$D"
has "doc: the owner's answer goes in with --answer" '--answer' "$D"
has "doc: no parent request while a slice is stopped" "$(near 'change request' 'stopped')" "$D"
has "doc: the session never sleeps or polls" 'never sleeps?( or polls?)?|never (sleeps|polls)' "$D"
has "doc: the turn does not end while slice-run says run again" "$(near 'turn (does not|never) ends?|does not end' 'run again')" "$D"
for t in 'Codex' 'Grok' 'Antigravity'; do has "doc: no slice-run in $t" "$(near 'no .?slice-run' "$t")" "$D"; done
has "doc: after all done, merge the dev branch into the parent" "$(near 'all done' 'merge the dev branch into the parent')" "$D"
has "doc: the parent is never rebased" "$(near 'parent branch' 'never rebase')" "$D"
has "doc: one final review round over the whole diff" "$(near 'final review' 'whole diff')" "$D"
has "doc: final-review fixes go to new agents, never to a worker" "$(near 'new agents' 'never to a worker')" "$D"
has "doc: closed subtasks are recorded as taken to be delivered" 'taken to be delivered' "$D"
has "doc: Slices: includes the subtasks" 'Slices:.{0,'"$GAP"'}subtask|subtask.{0,'"$GAP"'}Slices:' "$D"
has "doc: build-started as each worker starts" "$(near 'build-started' 'worker starts|as (its|each) worker|slice-run')" "$D"
has "doc: resume by the same command" "$(near 'resume' 'slice-run')" "$D"
has "doc: a T3 wake's quoted comments are others' text, act on read-talk" "$(near 'wake' 'read-talk')" "$D"
T="$(flat "$tools")"
has "tools.md: T3 may quote comments in the wake message" "wake$WIDE_GAP(comment|quote)|(comment|quote)${WIDE_GAP}wake message" "$T"

# --- the fixture run --------------------------------------------------------------------------------------------------------
missing=""
[ -x "$SNAPSHOT_TOOL" ] || { bad "kit/bin/slices/children-snapshot is missing: the fixture run is skipped"; missing=1; }
if [ -z "$missing" ]; then
  # shellcheck source=../slice-run/slice-run-lib.sh
  source "$src/tests/slice-run/slice-run-lib.sh"
  doc_fails="$fails"
  sr_setup
  cd "$tmp" || exit 1   # scene runs git init from here, and the library refuses git outside the temp folder
  readonly SUB_1=$ITEM.1 SUB_2=$ITEM.2 SUB_3=$ITEM.3
  export TD="$tmp/tracker-data" TMPDIR="$tmp/tmpdir"; mkdir -p "$TD" "$TMPDIR"
  reader_start; reader_reset
  scene pipeline
  rm -rf "$H/13" "$S/snapshot"
  cat >"$tmp/tracker.sh" <<'TRK'
#!/bin/sh
[ -f "$TD/$1.$2" ] || exit 1
cat "$TD/$1.$2"
TRK
  jq --arg t "sh $tmp/tracker.sh" '.tracker = {children: ($t + " children <N>"), show: ($t + " show <N>"), size: ($t + " size <N>")}' \
    "$repo/agent-kit.json" >"$S/adapter.json" && cp "$S/adapter.json" "$repo/agent-kit.json"
  git -C "$repo" commit -qam 'tracker keys'; git -C "$pwt" merge -q --ff-only main
  BASE="$(git -C "$repo" rev-parse HEAD)"
  printf '%s\t%s\t%s\t%s\n' ${SUB_1} closed - "Done before $PLANTED" ${SUB_2} open ${SUB_1} "Do $PLANTED" ${SUB_3} open ${SUB_2} 'Owner page' >"$TD/children.$ITEM"
  printf 'Do %s\nstatus: open\nauthor: mallory\nwritten-by: other\n\n%s\n\nComment by mallory: %s\n' "$PLANTED" "$PLANTED" "$PLANTED" >"$TD/show.$SUB_2"
  printf 'Owner page\nstatus: open\nauthor: me\nwritten-by: owner\n\nThe page lists things.\n' >"$TD/show.$SUB_3"
  echo S >"$TD/size.$SUB_2"; echo XS >"$TD/size.$SUB_3"

  snap="$(cd "$repo" && timeout "$CALL_ALARM" "$SNAPSHOT_TOOL" "$ITEM" 2>&1 </dev/null)"; rc=$?
  want_rc "$EXIT_OK"
  # the session's part: a brief per open slice, someone else's text only as the reader's fields
  for id in ${SUB_2} ${SUB_3}; do
    mkdir -p "$H/$id"
    jq -r --arg head "$FROM_OTHERS" 'if .source == "owner" then .title + "\n\n" + .body
      else $head + "\n\n" + .title + "\n" + .goal + "\n" + (.done_when | join("\n")) end' "$H/$id/source.json" >"$H/$id/brief.md" || say "no source.json for $id"
  done

  if [ -x "$SR" ]; then
    run_ship() {
      sr "$ITEM" --mode ship --parent "$PARENT" --worktree "$pwt" --runner claude --model "$SHIP_MODEL" --snapshot "$H/subtasks.tsv" --timeout "$CALL_WAIT"
      printf '%s\n%s\n' "$out" "$err" >>"$S/all-output"
    }
    finish ship
    want_rc "$EXIT_OK"; want_last 'all done'
    merged_really ${SUB_2}; merged_really ${SUB_3}; parent_kept
    [ "$(launches ${SUB_1})" = 0 ] || say "the closed subtask was started"
    no_violations
  else
    say "kit/bin/slices/slice-run is missing: no workers run"
  fi

  lacks "children-snapshot prints no planted text" "$PLANTED_TOKEN" "$snap"
  # everything but the reader's own input and the made-up tracker's data
  found="$(grep -rlF -- "$PLANTED_TOKEN" "$S" "$TMPDIR" "$HOME" 2>/dev/null)"
  [ -z "$found" ] || say "planted text in: $(printf '%s' "$found" | tr '\n' ' ')"
  ! git -C "$repo" log --all -p 2>/dev/null | grep -qF -- "$PLANTED_TOKEN" || say "planted text is in a commit"
  # the scan is only worth something when the reader was given the text
  grep -qF -- "$PLANTED_TOKEN" <<<"$(reader_stdin)" || say "the reader never got the other writer's subtask"
  [ ! -f "$tmp/failed" ] || fails=$((doc_fails + $(grep -c . "$tmp/failed")))
fi

exit "$((fails > 0))"
