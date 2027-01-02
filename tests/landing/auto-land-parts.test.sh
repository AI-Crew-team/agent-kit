#!/usr/bin/env bash
# kit/bin/landing/auto-land, continued from tests/delivery/auto-land.test.sh: parts of an item, whose request it is, and After lines.
# reads: kit/bin/checks/check-commit kit/bin/checks/check-lock.pl kit/bin/host/cr-record kit/bin/landing/landed-refs kit/bin/landing/landing-message kit/bin/stages/held kit/bin/stages/started kit/docs/new-machine.md
# shellcheck source=../setup/auto-land.sh
source "$(dirname "$0")/../setup/auto-land.sh"

export AGENT_KIT_NOTIFY_SECONDS="$NOTIFY_LIMIT"

# ====================================================================================================================
# A part of an item merges without finishing it
# ====================================================================================================================
readonly PART_TITLE="docs: plan thing"
readonly PART_OF_TRAILER="Part-of: #$ITEM"
readonly PART_WORD="part of item $ITEM"
readonly EXIT_LANDED_REFS_NONE=1
readonly SILENT_FAIL_REASON="the code host's merge failed and said nothing"
# record_part: the request record of the branch, origin other, marked as a part.
record_part() {
  local f
  (cd "$P" && "$CR" add --branch "$BR" --origin other --item "$ITEM" --cr "$CR1" --part --config-dir "$cfg" >/dev/null)
  f="$P/.git/agent-kit/requests/$BR.json"
  jq --arg o "$T_OPENED" '.opened = $o' "$f" >"$f.t" && mv "$f.t" "$f"
}
# part_nothing LABEL: nothing that says the item landed.
part_nothing() {
  local label="$1" body
  body="$(git --git-dir="$O" log -1 --format=%B "refs/heads/$DEV")"
  eq "$label: the subject has no task id suffix" "$PART_TITLE" "$(git --git-dir="$O" log -1 --format=%s "refs/heads/$DEV")"
  lacks "$label: no Refs trailer" "Refs:" "$body"
  contains "$label: the Part-of trailer" "$PART_OF_TRAILER" "$body"
  ( cd "$P" && "$LR" "$ITEM" "origin/$DEV" ) >/dev/null 2>&1; check "$label: landed-refs finds nothing" "$EXIT_LANDED_REFS_NONE" $?
  eq "$label: no outcome row" "" "$(cat "$AGENT_KIT_OUTCOME_LOG" 2>/dev/null)"
  [ ! -e "$tmp/$2-moments.log" ] || { echo "  $label: the landed moment ran"; fails=$((fails+1)); }
  [ -z "$(cd "$P" && "$CR" show "$BR" 2>/dev/null)" ] || { echo "  $label: the record is not forgotten"; fails=$((fails+1)); }
  [ ! -s "$P/.git/agent-kit/auto-land-pending.tsv" ] || { echo "  $label: a pending row is left"; fails=$((fails+1)); }
}
mkproj partmerge; snap 1 ".title = \"$PART_TITLE\""; record_part
sleep "$SLEEP_SECONDS" & sleeper=$!
( cd "$P" && "$STARTED" add --item "$ITEM" --label "$PROC_LABEL" "$sleeper" ) >/dev/null 2>&1
BEFORE="$(dev_tip)"
run; check "part: exit" 0 "$rc"
NEW="$(dev_tip)"
contains "part: the line says part of the item" "partmerge $CR1: merged ${NEW:0:SHORT} ($PART_WORD)" "$out"
eq "part: one new commit on the dev branch" 1 "$(git --git-dir="$O" rev-list --count "$BEFORE..$DEV")"
part_nothing "part" partmerge
kill -0 "$sleeper" 2>/dev/null || { echo "  part: the recorded process was stopped"; fails=$((fails+1)); }
kill "$sleeper" 2>/dev/null; wait "$sleeper" 2>/dev/null
[ ! -e "$W" ] || { echo "  part: the branch's worktree is still there"; fails=$((fails+1)); }
eq "part: the local dev branch equals the remote" "$NEW" "$(git -C "$P" rev-parse "$DEV")"

# a queued part finishes the same way on the next run
mkproj partqueue; snap 1 ".title = \"$PART_TITLE\""; record_part
echo queued >"$FIX/merge-mode"; run; contains "part queued: the line" "partqueue $CR1: queued" "$out"
eq "part queued: the pending row says part" part "$(cut -f4 "$P/.git/agent-kit/auto-land-pending.tsv")"
msg="$(cd "$P" && "$LM" "$CR1" --item "$ITEM" --body-only --part)"
echo merged >"$FIX/merge-mode"
( cd "$P" && bash "$tmp/driver.sh" merge "$CR1" --message "$msg" ) >/dev/null
NEW="$(dev_tip)"
run; check "part queued: exit" 0 "$rc"
contains "part queued: the line" "partqueue $CR1: merged ${NEW:0:SHORT} ($PART_WORD)" "$out"
part_nothing "part queued" partqueue

# a request that removes shared docs leaves its item open, also when its record does not say so
mkproj partdocs '.feature_docs = "shared"'
shared_dir="docs/features/$ITEM-search"
mkdir -p "$P/$shared_dir"
cp "$src/tests/fixtures/shared-spec.md" "$P/$shared_dir/spec.md"
sed "s/ABC-17/$ITEM/" "$src/tests/fixtures/shared-plan.md" >"$P/$shared_dir/plan.md"
git -C "$P" add docs; git -C "$P" commit -q -m "docs: publish"
published="$(git -C "$P" rev-parse HEAD)"
git -C "$P" commit -q --allow-empty -m "feat: add search" -m "Refs: #$ITEM"
git -C "$P" push -q origin "$DEV"
git -C "$W" reset -q --hard "$DEV"; git -C "$W" rm -q -r docs; git -C "$W" commit -q -m "docs: remove the plan"
git -C "$W" push -q --force origin "$BR" 2>/dev/null
HEAD_SHA="$(git -C "$W" rev-parse HEAD)"
snap 1 ".title = \"$PART_TITLE\" | .body += \"\\n\\nCleanup:  $ITEM 81 $published\""
run; check "part from the text: exit" 0 "$rc"
contains "part from the text: the line" "($PART_WORD)" "$out"
eq "part from the text: the subject has no task id suffix" "$PART_TITLE" "$(git --git-dir="$O" log -1 --format=%s "refs/heads/$DEV")"
contains "part from the text: the Part-of trailer" "$PART_OF_TRAILER" "$(git --git-dir="$O" log -1 --format=%B "refs/heads/$DEV")"

# a part request whose title has the suffix waits
mkproj partsuffix; record_part
dry; check "part with suffix: exit" 0 "$rc"
contains "part with suffix: waits with the landing message line" "partsuffix $CR1: waits: landing message:" "$out"
eq "part with suffix: no merge call" 0 "$(merge_calls)"

# a merge that fails and says nothing is counted and notified
stuck_case silentfail
echo silent >"$FIX/merge-mode"
seeded_run "silent merge failure" 1
check "silent merge failure: exit" "$EXIT_FAILED" "$rc"
contains "silent merge failure: the line" "$(project_name) $CR1: failed: $SILENT_FAIL_REASON" "$out"
in_log "$SILENT_FAIL_REASON" || { echo "  silent merge failure: the notice lacks the reason"; fails=$((fails+1)); }

# --- whose request it is: the timer merges only what this clone's record says its agents opened -------------------------------
readonly NOT_OURS="waits: not opened by this machine's agents"
readonly BAD_RECORD="waits: the request record is unreadable"
record_file() { echo "$P/.git/agent-kit/requests/$BR.json"; }
# left_alone LABEL REASON: a dry run and a real run both give REASON, and nothing is merged.
left_alone() {
  dry; contains "$1: dry run" "$2" "$out"
  run; check "$1: exit" 0 "$rc"; contains "$1: run" "$2" "$out"
  eq "$1: no merge call" 0 "$(merge_calls)"
}
mkproj notours; rm -f "$(record_file)"
left_alone "no record" "$NOT_OURS"
snap 1 '.labels = ["wait-for-owner"]'; dry; contains "no record, held by the label" "waits: label wait-for-owner" "$out"
snap 1 '.merge = "dirty"'; dry; contains "no record, a conflict is not ours to report" "$NOT_OURS" "$out"
snap 1
# the record of an earlier request on a branch of the same name
record other; jq '.cr = "https://host.test/cr/2"' "$(record_file)" >"$tmp/r.t" && mv "$tmp/r.t" "$(record_file)"
left_alone "the record of another request" "$NOT_OURS"
for bad in 'del(.cr)' '.cr = null' '.cr = ""' '.cr = 1'; do
  record other; jq "$bad" "$(record_file)" >"$tmp/r.t" && mv "$tmp/r.t" "$(record_file)"
  left_alone "a record with $bad" "$BAD_RECORD"
done
for bad in 'not json' '[]' ''; do
  printf '%s' "$bad" >"$(record_file)"
  left_alone "a record holding '$bad'" "waits:"
  eq "a record holding '$bad': the reason" 1 "$(/usr/bin/grep -c 'record is unreadable\|playtest\|handoff\|item id' <<<"$out")"
done
# the same request under another spelling of its link is the same request
record other; jq --arg c "$CR1/" '.cr = $c' "$(record_file)" >"$tmp/r.t" && mv "$tmp/r.t" "$(record_file)"
dry; contains "a link with a trailing slash" "would merge" "$out"

# the owner's typed merge needs no record
mkproj notoursnow; rm -f "$(record_file)"
BEFORE="$(dev_tip)"
run --now "$CR1"; check "--now with no record: exit" 0 "$rc"
NEW="$(dev_tip)"
merged_ok "--now with no record"

# the record is shared by every linked worktree
mkproj linkedrec; rm -f "$(record_file)"
(cd "$W" && "$CR" add --branch "$BR" --origin other --cr "$CR1" >/dev/null)
export AGENT_KIT_AUTO_LAND_NOW=$(( $(date +%s) + AFTER_MINUTES * SECONDS_PER_MINUTE ))
dry; contains "recorded from a linked worktree" "would merge" "$out"
export AGENT_KIT_AUTO_LAND_NOW="$NOW_BASE"

# somebody else's request is never reported as stuck; a broken record of this clone is
stuck_case notoursquiet '.' '.checks[0].bucket = "fail"'; rm -f "$(record_file)"
runs_at "$M0" "$M10" "$M60" "$M120"; contains "not ours: the line" "$NOT_OURS" "$out"
eq "not ours: no notice" 0 "$(osa_count)"
eq "not ours: no row" "" "$(stuck_field "$STUCK_FIELD_RUNS")"
stuck_case notourspending; rm -f "$(record_file)"
printf '%s\t%s\t%s\t%s\n' "$CR1" "$BR" "$ITEM" 0 >"$P/.git/agent-kit/auto-land-pending.tsv"
run; contains "not ours, a pending row, open and not queued" "$NOT_OURS" "$out"
eq "not ours, pending: no merge call" 0 "$(merge_calls)"
stuck_case brokenrec; record other; jq 'del(.cr)' "$(record_file)" >"$tmp/r.t" && mv "$tmp/r.t" "$(record_file)"
seeded_run "broken record" 1; contains "broken record: the reason" "$BAD_RECORD" "$out"
eq "broken record: one notice" 1 "$(osa_count)"

# --- After: a request waits until the item it names has landed (kit/bin/gates/may-merge) ------------------------------------------
readonly AWAITED=12
readonly AFTER_REASON="shares the table"
readonly AFTER_LINE="waits: after $AWAITED ($AFTER_REASON): not on $DEV yet"
# after_item LINE: the handoff folder of the request's item with this After line, and the awaited item's folder.
after_item() {
  mkdir -p "$P/private/features/$ITEM-thing" "$P/private/features/$AWAITED-other"
  printf 'Title: t\n%s\n' "$1" >"$P/private/features/$ITEM-thing/item.md"
  printf 'Title: the awaited one\n' >"$P/private/features/$AWAITED-other/item.md"
}
land_awaited() { git -C "$P" commit -q --allow-empty -m "feat: the awaited item (#$AWAITED)" -m "Refs: #$AWAITED"; git -C "$P" push -q origin "$DEV"; }

stuck_case afterwait; after_item "After: $AWAITED ($AFTER_REASON)"
dry; check "After: dry run" 0 "$rc"; contains "After: dry run waits" "$AFTER_LINE" "$out"
run; check "After: exit" 0 "$rc"; contains "After: waits" "$AFTER_LINE" "$out"
eq "After: no merge call" 0 "$(merge_calls)"
run --now "$CR1"; contains "After: --now asks too" "$AFTER_LINE" "$out"
run --dry-run --now "$CR1"; contains "After: --dry-run --now asks too" "$AFTER_LINE" "$out"
eq "After: --now merged nothing" 0 "$(merge_calls)"
# silent: a wait that clears by itself is never stuck
seeded_run "After: waiting" 0
runs_at "$M0" "$M10" "$M60" "$M120"; eq "After: waiting never notifies" 0 "$(osa_count)"
# the next run after the awaited item landed merges it by itself
land_awaited; BEFORE="$(dev_tip)"
run; check "After, landed: exit" 0 "$rc"; NEW="$(dev_tip)"
merged_ok "After, landed"

# an unreadable line, a self reference and a loop are stuck: someone must act
after_broken() {   # after_broken LABEL NAME LINE [AWAITED-LINE]
  stuck_case "$2"; after_item "$3"
  [ -z "${4:-}" ] || printf '%s\n' "$4" >"$P/private/features/$AWAITED-other/item.md"
  seeded_run "$1" 1; contains "$1: waits" "$CR1: waits: " "$out"
  contains "$1: names the item.md" "features/$ITEM-thing/item.md" "$out"
  eq "$1: no merge call" 0 "$(merge_calls)"
  run --now "$CR1"; contains "$1: --now is refused too" "features/$ITEM-thing/item.md" "$out"
  eq "$1: --now merged nothing" 0 "$(merge_calls)"
}
after_broken "After, unreadable" afterbad "after: $AWAITED ($AFTER_REASON)"
after_broken "After, itself" afterself "After: $ITEM ($AFTER_REASON)"
after_broken "After, loop" afterloop "After: $AWAITED ($AFTER_REASON)" "After: $ITEM ($AFTER_REASON)"

# a request for a part of an item is asked too
mkproj afterpart; after_item "After: $AWAITED ($AFTER_REASON)"
jq '.part = true' "$P/.git/agent-kit/requests/$BR.json" >"$tmp/r.t" && mv "$tmp/r.t" "$P/.git/agent-kit/requests/$BR.json"
snap 1 '.title = "feat: add thing"'
run; contains "After: a part request waits" "$AFTER_LINE" "$out"
eq "After: a part request is not merged" 0 "$(merge_calls)"

# a workflow request is asked before its playtest verdict, and stays silent
for v in pass notready; do
  stuck_case "afterflow-$v"; record workflow; workflow_folder "$v"; after_item "After: $AWAITED ($AFTER_REASON)"
  dry; contains "After, workflow ($v): waits for the other item" "$AFTER_LINE" "$out"
  lacks "After, workflow ($v): the verdict is not the reason" "playtest verdict" "$out"
  seeded_run "After, workflow ($v)" 0
  eq "After, workflow ($v): no merge call" 0 "$(merge_calls)"
done
# a slice brief's own After line changes nothing
mkproj afterbrief; mkdir -p "$P/private/features/$ITEM-thing"
printf 'After: %s (%s)\n' "$AWAITED" "$AFTER_REASON" >"$P/private/features/$ITEM-thing/brief.md"
dry; contains "After: a brief's line holds nothing" "would merge" "$out"

[ "$fails" = 0 ] && echo "auto-land: all tests pass"
exit "$fails"
