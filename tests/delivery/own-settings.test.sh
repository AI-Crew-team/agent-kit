#!/usr/bin/env bash
# A request that changes the check's own settings: its pass is found from the project's main folder (kit/bin/lib.sh
# check_pass_valid, kit/bin/landing/auto-land, kit/bin/gates/playtest-verdict) as long as the dev branch has not changed those
# settings since the request branched off, and a change of `check`, `check_passed` or the `check_inputs` list is left for the
# owner's merge. Passes are made by kit/bin/checks/check-commit in the request's linked
# worktree; auto-land runs in the main folder against a made-up code host.
# Here: rules 1, 2, 4 for a pass of the request's own settings, the workflow request and what is left behind. Rule 3 and a
# dev branch that moved are in tests/landing/own-settings-owner.test.sh.
# reads: kit/bin/host/cr-record
# shellcheck source=../setup/own-settings.sh
source "$(dirname "$0")/../setup/own-settings.sh"

# ====================================================================================================================
# Rules 1 and 4: a pass of the request's own settings is found from the main folder
# ====================================================================================================================
# own_pass LABEL: the request is committed; without a pass it waits, with its own pass the hourly run merges it.
own_pass() {
  commit
  dry; no_pass "$1, before a pass"
  pass
  found "$1"
  dry; would_merge "$1"
}
fresh; edit_adapter --argjson p "$PARTS_NEW" '.parts = $p'; own_pass "changed parts"
fresh; write "$IN_FILE" two; own_pass "changed input file"
fresh; write "$IN_DIR_FILE" two; own_pass "changed file in an input folder"
fresh; write "$IN_DIR_ADDED" one; own_pass "file added to an input folder"
fresh; write "$IN_SPACE" two; own_pass "changed input with a space in its name"
fresh; git -C "$W" rm -q "$IN_SPACE"; own_pass "input the request deletes"
fresh; echo main-only >"$P/$IN_IGNORED"; write "$IN_FILE" two; own_pass "input the request lacks, present in the main folder"

# an input both folders hold and git ignores: the identity of the main folder still counts
fresh; echo same >"$P/$IN_IGNORED"; write "$IN_IGNORED" same; commit; pass
found "ignored input, the main folder's identity"; dry; would_merge "ignored input, the main folder's identity"

# inputs outside the tree are read from disk
fresh; edit_adapter --argjson p "$PARTS_NEW" '.parts = $p'; commit; pass
found "absolute and ~ inputs"
echo two >"$tmp/$PIN_ABS"; not_found "an absolute input changed on disk since the pass"
echo one >"$tmp/$PIN_ABS"; echo two >"$HOME/$PIN_HOME"; not_found "a ~ input changed on disk since the pass"
echo one >"$HOME/$PIN_HOME"; found "the inputs on disk are back"

# each store alone; a week; a later failure
fresh; edit_adapter --argjson p "$PARTS_NEW" '.parts = $p'; commit; pass
marker="$(in_lib "$W" 'check_marker_file "$1"')"; ledger="$P/.git/agent-kit/ledger.tsv"
cp "$marker" "$tmp/marker.saved"; cp "$ledger" "$tmp/ledger.saved"
rm -f "$marker"; found "ledger row alone"
cp "$tmp/marker.saved" "$marker"; rm -f "$ledger"; found "marker alone"
cp "$tmp/ledger.saved" "$ledger"
AGENT_KIT_LEDGER_NOW=$(( $(date +%s) + PASS_MAX_AGE_SECS + 1 )); export AGENT_KIT_LEDGER_NOW
not_found "a pass older than a week"
dry; no_pass "a pass older than a week"
unset AGENT_KIT_LEDGER_NOW
found "the pass within the week"
in_lib "$W" 'check_fail_record "$1" "$(check_identity)"' >/dev/null
not_found "a pass followed by a failure"
cp "$tmp/marker.saved" "$marker"; not_found "a surviving marker of a pass followed by a failure"
dry; no_pass "a pass followed by a failure"

# a real hourly run merges it
mkproj hourly
write "$IN_FILE" two; commit; pass
run; check "hourly merge: exit" 0 "$rc"; contains "hourly merge" "$CR1: merged " "$out"; eq "hourly merge: one merge call" 1 "$(merges)"

# ====================================================================================================================
# Rule 2: a pass under any other identity counts for nothing
# ====================================================================================================================
# stale LABEL: the pass was made for the request's parent; the last commit is in the working files.
stale() {
  commit; dry; no_pass "$1"; not_found "$1"
}
fresh; commit; pass; stale "a pass of the parent only"
fresh; commit; pass; edit_adapter --argjson p "$PARTS_NEW" '.parts = $p'; stale "a pass from before the last commit changed parts"
fresh; commit; pass; write "$IN_FILE" two; stale "a pass from before the last commit changed an input"
fresh; commit; pass; write "$IN_DIR_ADDED" one; stale "a pass from before the last commit added to an input folder"
fresh; commit; pass; write "$IN_SPACE" two; stale "a pass from before the last commit changed the spaced input"
# REV's adapter gives no identity: the parent's pass does not count, and the hourly run leaves it for a person
no_identity() {
  commit; not_found "$1"; dry; waits "$1"
}
fresh; commit; pass; echo 'not json {' >"$W/$ADAPTER"; no_identity "a head with an adapter that is no JSON"
fresh; commit; pass; echo '[1]' >"$W/$ADAPTER"; no_identity "a head with an adapter that is no object"
fresh; commit; pass; cat "$W/$ADAPTER" "$W/$ADAPTER" >"$tmp/two.json"; cp "$tmp/two.json" "$W/$ADAPTER"; no_identity "a head with two objects in its adapter"
fresh; commit; pass; edit_adapter 'del(.check)'; no_identity "a head with no check"; held "a head with no check" "$KEY_CHECK"
fresh; commit; pass; git -C "$W" rm -q "$ADAPTER"; no_identity "a head with no adapter"; held "a head with no adapter" "$KEY_CHECK"

# a broken adapter in the head: a pass under the main folder's identity still counts, the hourly run still waits
main_pass_only() {   # main_pass_only LABEL
  commit; pass_as_main
  found "$1: the main folder's identity"
  dry; waits "$1"; lacks "$1: not for a missing pass" "$REASON_NO_PASS" "$out"
  now_dry; would_merge "$1: --now"
}
fresh; echo 'not json {' >"$W/$ADAPTER"; main_pass_only "a head whose adapter is no JSON"
fresh; echo '[1]' >"$W/$ADAPTER"; main_pass_only "a head whose adapter is no object"

# ====================================================================================================================
# Rule 1: only when the adapter in use is the checked-in one
# ====================================================================================================================
fresh; edit_adapter --argjson p "$PARTS_NEW" '.parts = $p'; commit; pass
base_adapter >"$tmp/elsewhere.json"
AGENT_KIT_PROJECT="$tmp/elsewhere.json"; export AGENT_KIT_PROJECT
not_found "with AGENT_KIT_PROJECT the request's adapter is not read"
unset AGENT_KIT_PROJECT
mkproj private
mkdir -p "$P/private"; echo private/ >>"$P/.git/info/exclude"
git -C "$P" mv "$ADAPTER" "private/$ADAPTER"; git -C "$P" rm -q --cached "private/$ADAPTER"; git -C "$P" commit -q -m "chore: keep the adapter private"
git -C "$W" reset -q --hard "$DEV"
base_adapter | jq --argjson p "$PARTS_NEW" '.parts = $p' >"$W/$ADAPTER"; commit; pass
not_found "with a private adapter the request's adapter is not read"
dry; lacks "private adapter" "$WOULD_MERGE" "$out"

# ====================================================================================================================
# A workflow request: the pass is asked for through playtest-verdict
# ====================================================================================================================
mkproj workflow; edit_adapter --argjson p "$PARTS_NEW" '.parts = $p'; commit "$GREEN"; record workflow
folder="$P/private/features/$ITEM-thing"; mkdir -p "$folder"
printf '## Done when\n1. Thing is there.\n   Proof: test | the thing is added | it is in the file\n## Must not break\nnone (a new file)\n' >"$folder/item.md"
printf '# Playtest\n\n## Only you can check\n\nnone\n\n## Proof\n- 1 | pass | test | - | thing.txt#more | seen\nOpen findings: none\n\nHead: %s\nVerdict: ready\n' "$HEAD_SHA" >"$folder/playtest.md"
dry; contains "workflow, no pass" "$NO_PASS_VERDICT" "$out"
pass
dry; would_merge "workflow, changed parts"
run; check "workflow merge: exit" 0 "$rc"; contains "workflow merge" "$CR1: merged " "$out"

# ====================================================================================================================
# Rule 5: nothing is left behind, uncommitted changes in the main folder stay
# ====================================================================================================================
mkproj clean
edit_adapter --argjson p "$PARTS_NEW" '.parts = $p'; write "$IN_DIR_FILE" two; commit; pass
# uncommitted work in the main folder: its adapter, an input, a staged and an untracked file
jq '.parts = {other: "true"}' "$P/$ADAPTER" >"$tmp/adapter.t"; cp "$tmp/adapter.t" "$P/$ADAPTER"
echo mine >"$P/$IN_FILE"; echo staged >"$P/staged.txt"; git -C "$P" add staged.txt; echo mine >"$P/untracked.txt"
# state: everything auto-land or check_pass_valid must not change. The index is compared by what it holds, not by its bytes.
state() {
  git -C "$P" symbolic-ref HEAD; git -C "$P" rev-parse HEAD
  git -C "$P" status --porcelain --untracked-files=all --ignored
  git -C "$P" diff; git -C "$P" diff --cached
  git -C "$P" worktree list --porcelain
  (cd "$P" && find . -path ./.git/objects -prune -o ! -name index ! -name FETCH_HEAD -print | grep -vE '^\./\.git/(agent-kit|logs|refs)(/|$)' | LC_ALL=C sort)
}
# an adapter with uncommitted edits is not the checked-in one, so the request's own pass does not count
before="$(state)"
not_found "uncommitted settings in the main folder"
dry; contains "uncommitted settings in the main folder" "$REASON_NO_PASS" "$out"
eq "uncommitted settings: auto-land leaves the project as it was" "$before" "$(state)"
git -C "$P" checkout -q -- "$ADAPTER"
before="$(state)"
found "uncommitted work in the main folder"
eq "check_pass_valid leaves the project as it was" "$before" "$(state)"
eq "check_pass_valid leaves no temp files" "" "$(ls -A "$tmp/scratch")"
dry; would_merge "uncommitted work in the main folder"
eq "auto-land leaves the project as it was" "$before" "$(state)"
eq "auto-land leaves no temp files" "" "$(ls -A "$tmp/scratch")"

echo "$fails failed"; exit "$fails"
