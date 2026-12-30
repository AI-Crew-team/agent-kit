#!/usr/bin/env bash
# A request that changes the check's own settings: its pass is found from the project's main folder (kit/bin/lib.sh
# check_pass_valid, kit/bin/landing/auto-land, kit/bin/gates/playtest-verdict) as long as the dev branch has not changed those
# settings since the request branched off, and a change of `check`, `check_passed` or the `check_inputs` list is left for the
# owner's merge. Passes are made by kit/bin/checks/check-commit in the request's linked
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
readonly WORD_NOTIFIED="notified:"
readonly STUCK_FIRST=0
readonly STUCK_SECOND=10
readonly STUCK_DUE=60   # max(after_minutes, 30) minutes since the first of at least three runs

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
NOW_BASE="$(( $(jq -nr --arg t "$T_HEAD" '$t | fromdateiso8601') + NOW_AFTER_HEAD_MIN * SECONDS_PER_MINUTE ))"
export AGENT_KIT_AUTO_LAND_NOW="$NOW_BASE"
# A fake osascript is first on PATH: no case can show a real notification. Each call is one line in OSA_LOG.
export OSA_LOG="$tmp/osa.log"
mkdir -p "$tmp/osabin"
printf '#!/usr/bin/env bash\necho call >>"$OSA_LOG"\n' >"$tmp/osabin/osascript"; chmod +x "$tmp/osabin/osascript"
export PATH="$tmp/osabin:$PATH"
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
    n="${1##*/}"; shift; msg=""
    while [ $# -gt 0 ]; do case "$1" in --message) msg="$2"; shift 2 ;; *) shift ;; esac; done
    snapf="$fix/snap-$n.json"; head="$(jq -r .head "$snapf")"; title="$(jq -r .title "$snapf")"
    o="$(git remote get-url origin)"
    export GIT_AUTHOR_NAME=h GIT_AUTHOR_EMAIL=h@example.com GIT_COMMITTER_NAME=h GIT_COMMITTER_EMAIL=h@example.com
    new="$(git --git-dir="$o" commit-tree "$(git --git-dir="$o" rev-parse "$head^{tree}")" -p "$(git --git-dir="$o" rev-parse refs/heads/develop)" -m "$title" -m "$msg")"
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
pass_as_main() {   # pass_as_main: a real pass of the request's head under the main folder's identity
  AGENT_KIT_PROJECT="$P/$ADAPTER"; export AGENT_KIT_PROJECT; pass; unset AGENT_KIT_PROJECT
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
waits() { contains "$1: waits" "$PREFIX_WAITS" "$out"; lacks "$1: does not merge" "$WOULD_MERGE" "$out"; }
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
