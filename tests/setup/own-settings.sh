# Shared set-up of the own-settings suites: the constants, the made-up code host and the project helpers. Sourced, not run.
# shellcheck shell=bash
# shellcheck disable=SC2034 # the suites read these
source "$(dirname "${BASH_SOURCE[0]}")/../lib/lib.sh"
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
