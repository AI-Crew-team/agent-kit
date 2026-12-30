#!/usr/bin/env bash
# A request that changes the check's own settings: its pass is found from the project's main folder (kit/bin/lib.sh
# check_pass_valid, kit/bin/landing/auto-land, kit/bin/gates/playtest-verdict), and a change of `check`, `check_passed` or the
# `check_inputs` list is left for the owner's merge. Passes are made by kit/bin/checks/check-commit in the request's linked
# worktree; auto-land runs in the main folder against a made-up code host.
source "$(dirname "$0")/../lib/lib.sh"
readonly ITEM=7
readonly BR=feat/7-thing
readonly DEV=develop
readonly CR1=https://host.test/cr/1
readonly TITLE="feat: add thing (#$ITEM)"
readonly T_CREATED=2026-12-01T09:00:00Z
readonly T_HEAD=2026-12-01T10:00:00Z
readonly T_OPENED=2026-12-01T08:00:00Z
readonly SECONDS_PER_MINUTE=60
readonly NOW_AFTER_HEAD_MIN=90
readonly AFTER_MINUTES=60
readonly PASS_MAX_AGE_SECS=604800   # lib.sh LIB_PASS_MAX_AGE
readonly CHECK_BASE=true
readonly CHECK_OTHER="true && true"
readonly PASSED_CMD=false
readonly PARTS_BASE='{"unit": "true"}'
readonly PARTS_NEW='{"unit": "true", "more": "true"}'
readonly IN_FILE=inputs/tool.txt
readonly IN_DIR=inputs/schema
readonly IN_DIR_FILE=inputs/schema/a.sql
readonly IN_DIR_ADDED=inputs/schema/b.sql
readonly IN_SPACE="tool versions.txt"
readonly IN_IGNORED=local.pin
readonly PIN_HOME=home.pin
readonly PIN_ABS=abs.pin
readonly ADAPTER=agent-kit.json
readonly NO_CHECKS='.checks = []'
readonly GREEN='.'
readonly REASON_NO_PASS="has no recorded local pass"
readonly NO_PASS_VERDICT="no recorded pass"
readonly KEY_CHECK=check
readonly KEY_PASSED=check_passed
readonly KEY_INPUTS=check_inputs
readonly PREFIX_WAITS=": waits: "
readonly WORD_OWNER=owner
readonly WORD_MERGE=merge
readonly WOULD_MERGE="would merge"
readonly DRY=--dry-run
readonly NOW_FLAG=--now

tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME" "$tmp/scratch"
export AGENT_KIT_SETTINGS="$tmp/settings.json"; echo '{}' >"$AGENT_KIT_SETTINGS"
export AGENT_KIT_HELD="$tmp/held"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
unset AGENT_KIT_PROJECT CLAUDE_CODE_SESSION_ID CLAUDE_CONFIG_DIR AGENT_KIT_CHECK_LOCK AGENT_KIT_LEDGER_NOW
AL="$src/kit/bin/landing/auto-land"
CR="$src/kit/bin/host/cr-record"
CC="$src/kit/bin/checks/check-commit"
LIB="$src/kit/bin/lib.sh"
export AGENT_KIT_AUTO_LAND_PROJECTS="$tmp/projects.txt"
export AGENT_KIT_AUTO_LAND_LOG="$tmp/auto-land.jsonl"
export AGENT_KIT_AUTO_LAND_LOCK_DIR="$tmp/lock"
export AGENT_KIT_OUTCOME_LOG="$tmp/outcomes.jsonl"
export AGENT_KIT_CHECK_LOG="$tmp/checks.jsonl"
export AGENT_KIT_CHECK_LOCK_DIR="$tmp/check-lock"
AGENT_KIT_AUTO_LAND_NOW="$(( $(jq -nr --arg t "$T_HEAD" '$t | fromdateiso8601') + NOW_AFTER_HEAD_MIN * SECONDS_PER_MINUTE ))"
export AGENT_KIT_AUTO_LAND_NOW
eq() { [ "$2" = "$3" ] || { echo "  $1: expected '$2', got '$3'"; fails=$((fails+1)); }; }

# The project's code host: answers from <git dir>/fix; `merge` makes one squash commit on the bare origin.
cat >"$tmp/driver.sh" <<'DRIVER_EOF'
#!/usr/bin/env bash
fix="$(git rev-parse --path-format=absolute --git-common-dir)/fix"
cmd="$1"; shift
case "$cmd" in
  info) cat "$fix/info.json" ;;
  list) cat "$fix/list" ;;
  snapshot) cat "$fix/snap-${1##*/}.json" || exit 2 ;;
  merge)
    echo merge >>"$fix/merges"
    snapf="$fix/snap-${1##*/}.json"; head="$(jq -r .head "$snapf")"; title="$(jq -r .title "$snapf")"
    o="$(git remote get-url origin)"
    export GIT_AUTHOR_NAME=h GIT_AUTHOR_EMAIL=h@example.com GIT_COMMITTER_NAME=h GIT_COMMITTER_EMAIL=h@example.com
    new="$(git --git-dir="$o" commit-tree "$(git --git-dir="$o" rev-parse "$head^{tree}")" -p "$(git --git-dir="$o" rev-parse refs/heads/develop)" -m "$title" -m "Refs: #7")"
    git --git-dir="$o" update-ref refs/heads/develop "$new"
    jq --arg c "$new" '.state = "merged" | .merge_commit = $c' "$snapf" >"$snapf.t" && mv "$snapf.t" "$snapf"
    echo "merged $new" ;;
  *) exit 3 ;;
esac
DRIVER_EOF

# base_adapter: the adapter every project starts with.
base_adapter() {
  jq -n --argjson after "$AFTER_MINUTES" --arg driver "bash $tmp/driver.sh" --arg check "$CHECK_BASE" --argjson parts "$PARTS_BASE" \
    --arg f "$IN_FILE" --arg d "$IN_DIR" --arg s "$IN_SPACE" --arg i "$IN_IGNORED" --arg h "$PIN_HOME" --arg a "$tmp/$PIN_ABS" '
    {environments: {dev: {branch: "develop"}, prod: {branch: "main"}}, auto_merge: {after_minutes: $after}, check: $check,
     parts: $parts, check_inputs: [$f, $d, $s, $i, "~/" + $h, $a],
     code_host: {driver: $driver}, tracker: {writes: "auto", moments: {"planning-started": null, "spec-approved": null, "build-started": null,
       "build-finished": null, landed: null, "release-checked": null, released: null, "sent-back": null}}}'
}
# mkproj NAME [DEV-FILTER]: origin, main with one commit, develop with the adapter and the inputs, and an empty branch of the
# request in a linked worktree. Sets P, O, FIX, W.
mkproj() {
  P="$tmp/$1"; O="$tmp/$1-origin.git"; FIX="$P/.git/fix"; W="$tmp/$1-wt"; mkdir -p "$FIX"
  git init -q --bare -b main "$O"
  git init -q -b main "$P"
  git -C "$P" config user.email t@example.com; git -C "$P" config user.name t; git -C "$P" config commit.gpgsign false
  git -C "$P" remote add origin "$O"
  echo "$IN_IGNORED" >"$P/.gitignore"; git -C "$P" add .gitignore; git -C "$P" commit -q -m "chore: start"
  git -C "$P" checkout -q -b "$DEV"
  base_adapter | jq "${2:-.}" >"$P/$ADAPTER"
  mkdir -p "$P/$IN_DIR"
  echo one >"$P/$IN_FILE"; echo one >"$P/$IN_DIR_FILE"; echo one >"$P/$IN_SPACE"
  echo one >"$HOME/$PIN_HOME"; echo one >"$tmp/$PIN_ABS"
  git -C "$P" add -A; git -C "$P" commit -q -m "chore: adapter"
  git -C "$P" push -q origin main "$DEV"
  git -C "$P" worktree add -q -b "$BR" "$W" "$DEV"
  echo '{"driver":"fake","change_requests":true,"viewer":"v","default_branch":"develop","merge_methods":["squash"],"closes":null}' >"$FIX/info.json"
  echo "$CR1" >"$FIX/list"
  printf '%s\n' "$P" >"$AGENT_KIT_AUTO_LAND_PROJECTS"
  rm -f "$AGENT_KIT_AUTO_LAND_LOG" "$AGENT_KIT_OUTCOME_LOG"
}
record() {   # record ORIGIN: the record of request 1, as open-request leaves it, with its `opened` far back
  local f="$P/.git/agent-kit/requests/$BR.json"
  (cd "$P" && "$CR" add --branch "$BR" --origin "$1" --item "$ITEM" --cr "$CR1" >/dev/null)
  jq --arg o "$T_OPENED" '.opened = $o' "$f" >"$f.t" && mv "$f.t" "$f"
}
snap() {   # snap FILTER: the snapshot of request 1 for HEAD_SHA: open and clean, one green check; FILTER changes it
  jq -n --arg url "$CR1" --arg head "$HEAD_SHA" --arg br "$BR" --arg hd "$T_HEAD" --arg cr "$T_CREATED" --arg title "$TITLE" '
    {url: $url, state: "open", draft: false, title: $title, body: "## Why\n\nThings were missing.\n\n## What changes\n\nAdds thing.",
     base: "develop", branch: $br, head: $head, head_date: $hd, labels: [], created: $cr, merge: "clean", decision: "none",
     queued: false, merge_commit: null, viewer: "v",
     checks: [{id: "1", name: "ci", required: true, url: "u", started: $cr, bucket: "pass"}],
     talk: [], head_marks: [], unresolved: []}' | jq "$1" >"$FIX/snap-1.json"
}
# fresh: the project `shared` back to an empty request with no pass, record or handoff folder.
fresh() {
  P="$tmp/shared"; O="$tmp/shared-origin.git"; FIX="$P/.git/fix"; W="$tmp/shared-wt"
  git -C "$W" reset -q --hard "$DEV"; git -C "$W" clean -qfdx
  rm -rf "$P/.git/agent-kit" "$P/private" "${P:?}/$IN_IGNORED" "$FIX/merges"
  echo one >"$HOME/$PIN_HOME"; echo one >"$tmp/$PIN_ABS"
  printf '%s\n' "$P" >"$AGENT_KIT_AUTO_LAND_PROJECTS"
}
edit_adapter() { jq "$@" "$W/$ADAPTER" >"$tmp/adapter.t" && cp "$tmp/adapter.t" "$W/$ADAPTER"; }
write() { mkdir -p "$(dirname "$W/$1")"; echo "$2" >"$W/$1"; }
# commit [FILTER]: the request's next commit, pushed, with its snapshot and record.
commit() {
  echo more >>"$W/thing.txt"
  git -C "$W" add -A; git -C "$W" commit -q -m "feat: add thing"
  git -C "$W" push -qf origin "$BR"
  HEAD_SHA="$(git -C "$W" rev-parse HEAD)"
  snap "${1:-$NO_CHECKS}"
  record other
}
pass() {   # pass: a real pass of the request's head, made in its worktree
  local out rc
  out="$(cd "$W" && "$CC" "$HEAD_SHA" 2>&1)"; rc=$?
  [ "$rc" -eq 0 ] || { echo "  check-commit in the fixture: $out"; fails=$((fails+1)); }
}
run() { out="$(cd "$P" && TMPDIR="$tmp/scratch" "$AL" "$@" 2>&1)"; rc=$?; }
dry() { run "$DRY"; }
now_dry() { run "$DRY" "$NOW_FLAG" "$CR1"; }
merges() { if [ -f "$FIX/merges" ]; then wc -l <"$FIX/merges" | tr -d ' '; else echo 0; fi; }
# in_lib DIR SCRIPT: SCRIPT with lib.sh sourced, in DIR; $1 in it is HEAD_SHA.
in_lib() { (cd "$1" && TMPDIR="$tmp/scratch" bash -c 'set -uo pipefail; source "$0"; '"$2" "$LIB" "$HEAD_SHA" </dev/null 2>&1); }
# found LABEL / not_found LABEL: check_pass_valid for the request's head, asked in the main folder.
found() { in_lib "$P" 'check_pass_valid "$1"' >/dev/null; check "$1: the pass is found" 0 $?; }
not_found() { if in_lib "$P" 'check_pass_valid "$1"' >/dev/null; then echo "  $1: a pass counts that must not"; fails=$((fails+1)); fi; }
would_merge() {   # would_merge LABEL: the request merges, as the last run said
  check "$1: exit" 0 "$rc"
  eq "$1" "$(basename "$P") $CR1: $WOULD_MERGE" "$out"
}
no_pass() { contains "$1" "$REASON_NO_PASS" "$out"; lacks "$1" "$WOULD_MERGE" "$out"; }
names() { grep -qE -- "(^|[^A-Za-z_-])$1([^A-Za-z_-]|\$)" <<<"${2#*"$PREFIX_WAITS"}"; }
# held LABEL KEY...: the last run left the request for the owner, naming each changed KEY.
held() {
  local label="$1" key; shift
  check "$label: exit" 0 "$rc"
  contains "$label: waits" "$PREFIX_WAITS" "$out"
  lacks "$label: not for a missing pass" "$REASON_NO_PASS" "$out"
  contains "$label: the owner" "$WORD_OWNER" "$out"
  contains "$label: the owner's merge" "$WORD_MERGE" "${out#*"$PREFIX_WAITS"}"
  for key in "$@"; do
    names "$key" "$out" || { echo "  $label: the reason does not name '$key': $out"; fails=$((fails+1)); }
  done
}
# held_then_now LABEL KEY...: the timer leaves it, --now would merge it.
held_then_now() { local label="$1"; dry; held "$@"; now_dry; would_merge "$label: --now"; }

mkproj shared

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
# REV's adapter gives no identity
fresh; commit; pass; echo 'not json {' >"$W/$ADAPTER"; stale "a head with an adapter that is no JSON"
fresh; commit; pass; echo '[1]' >"$W/$ADAPTER"; stale "a head with an adapter that is no object"
fresh; commit; pass; cat "$W/$ADAPTER" "$W/$ADAPTER" >"$tmp/two.json"; cp "$tmp/two.json" "$W/$ADAPTER"; stale "a head with two objects in its adapter"
fresh; commit; pass; edit_adapter 'del(.check)'; stale "a head with no check"
fresh; commit; pass; git -C "$W" rm -q "$ADAPTER"; stale "a head with no adapter"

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
fresh; echo 'not json {' >"$W/$ADAPTER"; commit "$GREEN"; dry
contains "a head whose adapter cannot be read" "$PREFIX_WAITS" "$out"; lacks "a head whose adapter cannot be read" "$WOULD_MERGE" "$out"
fresh; echo '[1]' >"$W/$ADAPTER"; commit "$GREEN"; dry
contains "a head whose adapter is no object" "$PREFIX_WAITS" "$out"; lacks "a head whose adapter is no object" "$WOULD_MERGE" "$out"

# --now still asks for the pass
fresh; edit_adapter --arg c "$CHECK_OTHER" '.check = $c'; commit; now_dry; no_pass "changed check, no pass, --now"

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
git -C "$W" checkout -q "$DEV" -- "$ADAPTER"; commit "$GREEN"; dry
contains "an unreadable adapter at the merge base" "$PREFIX_WAITS" "$out"; lacks "an unreadable adapter at the merge base" "$WOULD_MERGE" "$out"
mkproj orphan
git -C "$W" checkout -q --orphan other; git -C "$W" branch -qD "$BR"; git -C "$W" branch -qm "$BR"
commit "$GREEN"; dry
contains "no merge base" "$PREFIX_WAITS" "$out"; lacks "no merge base" "$WOULD_MERGE" "$out"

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

# the dev branch changed `check` after the request branched off: the request did not change it
mkproj devmoved
commit; pass
jq --arg c "$CHECK_OTHER" '.check = $c' "$P/$ADAPTER" >"$tmp/adapter.t"; cp "$tmp/adapter.t" "$P/$ADAPTER"
git -C "$P" commit -qam "chore: another check"; git -C "$P" push -q origin "$DEV"
found "dev changed check since"
dry; would_merge "dev changed check since"
snap "$GREEN"; dry; would_merge "dev changed check since, green host check"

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
before="$(state)"
found "uncommitted settings in the main folder"
eq "check_pass_valid leaves the project as it was" "$before" "$(state)"
eq "check_pass_valid leaves no temp files" "" "$(ls -A "$tmp/scratch")"
dry; would_merge "uncommitted settings in the main folder"
eq "auto-land leaves the project as it was" "$before" "$(state)"
eq "auto-land leaves no temp files" "" "$(ls -A "$tmp/scratch")"

echo "$fails failed"; exit "$fails"
