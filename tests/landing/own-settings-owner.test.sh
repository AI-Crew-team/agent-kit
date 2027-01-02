#!/usr/bin/env bash
# A request that changes the check's own settings, continued from tests/delivery/own-settings.test.sh: a change of `check`, `check_passed` or
# the `check_inputs` list is left for the owner (rule 3), what does not make it wait, and a dev branch that changed the settings.
# reads: kit/bin/checks/check-commit kit/bin/gates/playtest-verdict kit/bin/host/cr-record kit/bin/landing/auto-land kit/bin/lib.sh
# shellcheck source=../setup/own-settings.sh
source "$(dirname "$0")/../setup/own-settings.sh"

# ====================================================================================================================
# Rule 3: a change of check, check_passed or the check_inputs list is left for the owner
# ====================================================================================================================
# owners LABEL KEY... : the request is committed with its own pass; once with no host check, once with a green one.
owners() {
  commit; pass
  held_then_now "$@"
  snap "$GREEN"
  held_then_now "$1, green host check" "${@:2}"
}
fresh; edit_adapter --arg c "$CHECK_OTHER" '.check = $c'; owners "changed check" "$KEY_CHECK"
lacks "changed check names no other key" "$KEY_INPUTS" "${out#*"$PREFIX_WAITS"}"
fresh; edit_adapter --arg c "$PASSED_CMD" '.check_passed = $c'; owners "added check_passed" "$KEY_PASSED"
fresh; edit_adapter '.check_passed = null'; owners "added check_passed: null" "$KEY_PASSED"
fresh; edit_adapter --arg i "$IN_FILE" '.check_inputs += [$i]'; owners "longer check_inputs" "$KEY_INPUTS"
fresh; edit_adapter '.check_inputs |= .[1:]'; owners "shorter check_inputs" "$KEY_INPUTS"
fresh; edit_adapter '.check_inputs |= reverse'; owners "reordered check_inputs" "$KEY_INPUTS"
fresh; edit_adapter 'del(.check_inputs)'; owners "removed check_inputs" "$KEY_INPUTS"
fresh; edit_adapter --arg c "$CHECK_OTHER" --arg p "$PASSED_CMD" '.check = $c | .check_passed = $p | .check_inputs = []'
owners "all three changed" "$KEY_CHECK" "$KEY_PASSED" "$KEY_INPUTS"

# no pass is possible for these: the host's green check must not merge them
green_held() {   # green_held LABEL KEY...
  commit "$GREEN"; dry; held "$@"
}
fresh; edit_adapter 'del(.check)'; green_held "removed check" "$KEY_CHECK"; now_dry; would_merge "removed check: --now"
fresh; git -C "$W" rm -q "$ADAPTER"; green_held "removed adapter" "$KEY_CHECK"

# with the pass missing too, the change is the reason; --now still asks for the pass
fresh; edit_adapter --arg c "$CHECK_OTHER" '.check = $c'; commit
dry; held "changed check, no pass" "$KEY_CHECK"
now_dry; no_pass "changed check, no pass, --now"
fresh; edit_adapter --arg i "$IN_FILE" '.check_inputs += [$i]'; commit
dry; held "longer check_inputs, no pass" "$KEY_INPUTS"

# a real --now merges it
mkproj nowmerge; edit_adapter --arg c "$CHECK_OTHER" '.check = $c'; commit; pass
run; eq "changed check, hourly run: no merge call" 0 "$(merges)"
run "$NOW_FLAG" "$CR1"; check "changed check, --now: exit" 0 "$rc"; contains "changed check, --now" "$CR1: merged " "$out"; eq "changed check, --now: one merge call" 1 "$(merges)"

# the merge base has no check
mkproj addcheck 'del(.check)'
edit_adapter --arg c "$CHECK_BASE" '.check = $c'; commit "$GREEN"; dry; held "added check" "$KEY_CHECK"

# the merge base has no adapter: adding one counts; adding none does not
mkproj noadapter
git -C "$W" reset -q --hard "$DEV~1"; commit "$GREEN"; dry; would_merge "neither side has an adapter"
base_adapter >"$W/$ADAPTER"; commit "$GREEN"; dry; held "added adapter" "$KEY_CHECK" "$KEY_INPUTS"

# a side that cannot be read
mkproj brokenbase
echo 'not json {' >"$P/$ADAPTER"; git -C "$P" commit -qam "chore: break the adapter"
git -C "$W" reset -q --hard "$DEV"
git -C "$P" checkout -q "$DEV~1" -- "$ADAPTER"; git -C "$P" commit -qm "chore: mend the adapter"; git -C "$P" push -q origin "$DEV"
git -C "$W" checkout -q "$DEV" -- "$ADAPTER"; edit_adapter --argjson p "$PARTS_NEW" '.parts = $p'; commit "$GREEN"; pass
not_found "an unreadable adapter at the merge base"
dry
contains "an unreadable adapter at the merge base" "$PREFIX_WAITS" "$out"; lacks "an unreadable adapter at the merge base" "$WOULD_MERGE" "$out"
mkproj orphan
git -C "$W" checkout -q --orphan other; git -C "$W" branch -qD "$BR"; git -C "$W" branch -qm "$BR"
edit_adapter --argjson p "$PARTS_NEW" '.parts = $p'; commit "$GREEN"; pass
not_found "no merge base"
dry
contains "no merge base" "$PREFIX_WAITS" "$out"; lacks "no merge base" "$WOULD_MERGE" "$out"

# a rule 3 wait counts as stuck and notifies, like the other reasons that need a person
run_at() { AGENT_KIT_AUTO_LAND_NOW=$((NOW_BASE + $1 * SECONDS_PER_MINUTE)) run; }
notices() { if [ -f "$OSA_LOG" ]; then wc -l <"$OSA_LOG" | tr -d ' '; else echo 0; fi; }
stuck() {   # stuck LABEL: three hourly runs on the same head, the third an hour after the first
  rm -f "$OSA_LOG"
  run_at "$STUCK_FIRST"; run_at "$STUCK_SECOND"; eq "$1: no notice yet" 0 "$(notices)"
  run_at "$STUCK_DUE"; eq "$1: one notice" 1 "$(notices)"
  contains "$1: says it notified" "$WORD_NOTIFIED" "$out"
  lacks "$1: not for a missing pass" "$REASON_NO_PASS" "$out"
  eq "$1: no merge call" 0 "$(merges)"
}
mkproj stuckpass; edit_adapter --arg c "$CHECK_OTHER" '.check = $c'; commit "$GREEN"; pass; stuck "changed check"
mkproj stucknopass; edit_adapter --arg c "$CHECK_OTHER" '.check = $c'; commit; stuck "changed check, no pass"

# ====================================================================================================================
# Rule 4: parts, other keys and input contents do not make it wait
# ====================================================================================================================
free() {   # free LABEL: merges in the hourly run, with no host check and with a green one
  commit; pass; dry; would_merge "$1"
  snap "$GREEN"; dry; would_merge "$1, green host check"
}
fresh; edit_adapter --argjson p "$PARTS_NEW" '.parts = $p'; free "only parts"
fresh; edit_adapter 'del(.parts)'; free "parts removed"
fresh; edit_adapter '.coverage = {command: "true"} | .auto_merge.after_minutes = 1'; free "only other keys"
fresh; write "$IN_FILE" two; free "only an input's content"
fresh; jq -cS . "$W/$ADAPTER" >"$tmp/adapter.t"; cp "$tmp/adapter.t" "$W/$ADAPTER"; free "key order and formatting"

# ====================================================================================================================
# Rule 1: the dev branch changed the settings after the request branched off
# ====================================================================================================================
dev_commit() { git -C "$P" add -A; git -C "$P" commit -qm "chore: move on"; git -C "$P" push -q origin "$DEV"; }
dev_adapter() { jq "$@" "$P/$ADAPTER" >"$tmp/adapter.t" && cp "$tmp/adapter.t" "$P/$ADAPTER"; }
dev_write() { echo "$2" >"$P/$1"; }
# The request's own change is an input's content or parts, one that does not conflict with what dev changes.
own_input() { write "$1" two; commit; pass; }
own_parts() { edit_adapter --argjson p "$PARTS_NEW" '.parts = $p'; commit; pass; }
# outdated LABEL: the pass on the old settings counts no more, until the request has taken dev in and passed again.
outdated() {
  dev_commit
  not_found "$1"
  dry; no_pass "$1"
  now_dry; no_pass "$1, --now"
  git -C "$W" merge -q --no-edit "$DEV" >/dev/null 2>&1 || { echo "  $1: the fixture cannot merge $DEV"; fails=$((fails+1)); }
  git -C "$W" push -qf origin "$BR"; HEAD_SHA="$(git -C "$W" rev-parse HEAD)"; snap "$NO_CHECKS"
  dry; no_pass "$1, dev taken in, before a new pass"
  pass
  found "$1, passed again"
  dry; would_merge "$1, passed again"
}
# moved NAME LABEL REQUEST INPUT: a new project whose request has its own pass, found before dev moves.
moved() { mkproj "$1"; "$3" "$4"; found "$2, before dev moved"; dry; would_merge "$2, before dev moved"; }
moved devcheck "dev changed check" own_input "$IN_SPACE"
dev_adapter --arg c "$CHECK_OTHER" '.check = $c'; outdated "dev changed check"
moved devpassed "dev added check_passed" own_input "$IN_SPACE"
dev_adapter --arg c "$PASSED_CMD" '.check_passed = $c'; outdated "dev added check_passed"
moved devlist "dev changed check_inputs" own_input "$IN_SPACE"
dev_adapter '.check_inputs |= reverse'; outdated "dev changed check_inputs"
moved devparts "dev changed parts" own_input "$IN_SPACE"
dev_adapter --argjson p "$PARTS_NEW" '.parts = $p'; outdated "dev changed parts"
moved devfile "dev changed an input file" own_parts ""
dev_write "$IN_FILE" three; outdated "dev changed an input file"
moved devfolder "dev added to an input folder" own_parts ""
dev_write "$IN_DIR_ADDED" three; outdated "dev added to an input folder"
moved devspace "dev changed the spaced input" own_parts ""
dev_write "$IN_SPACE" three; outdated "dev changed the spaced input"

# other keys, other files and formatting on dev do not matter
moved devother "dev changed other things" own_parts ""
dev_adapter -cS '.coverage = {command: "true"} | .auto_merge.after_minutes = 1'; dev_write other.txt three; dev_commit
found "dev changed other things"; dry; would_merge "dev changed other things"

# it is origin's dev branch that counts, also when the main folder has not taken it in
behind() { dev_commit; git -C "$P" reset -q --hard "$DEV~1"; }
moved devorigin "origin moved, the main folder behind" own_input "$IN_SPACE"
dev_adapter --arg c "$CHECK_OTHER" '.check = $c'; behind
not_found "origin moved, the main folder behind"; dry; no_pass "origin moved, the main folder behind"
mkproj devcurrent; commit; pass
dev_adapter --arg c "$CHECK_OTHER" '.check = $c'; behind
found "origin moved, the main folder's identity still counts"; dry; would_merge "origin moved, the main folder's identity still counts"

# what cannot be worked out at origin's dev branch leaves only the main folder's identity
moved noorigin "no origin ref" own_input "$IN_SPACE"
git -C "$P" update-ref -d "refs/remotes/origin/$DEV"; not_found "no origin ref"
moved devbroken "an unreadable adapter on origin" own_input "$IN_SPACE"
echo 'not json {' >"$P/$ADAPTER"; behind; not_found "an unreadable adapter on origin"
moved devnocheck "no check on origin" own_input "$IN_SPACE"
dev_adapter 'del(.check)'; behind; not_found "no check on origin"

# an agent-kit.json that is not checked in: the request's commit lacks it, so only the main folder's identity counts
mkproj untracked
git -C "$P" rm -q --cached "$ADAPTER"; echo "$ADAPTER" >>"$P/.git/info/exclude"
git -C "$P" commit -qm "chore: stop tracking the adapter"; git -C "$P" push -q origin "$DEV"
git -C "$W" reset -q --hard "$DEV"
cp "$P/$ADAPTER" "$W/$ADAPTER"; commit; pass
found "an untracked adapter, the same settings"
jq --argjson p "$PARTS_NEW" '.parts = $p' "$P/$ADAPTER" >"$W/$ADAPTER"; commit; pass
not_found "an untracked adapter, settings the main folder does not have"
eq "auto-land and check_pass_valid leave no temp files" "" "$(ls -A "$tmp/scratch")"

echo "$fails failed"; exit "$fails"
