#!/usr/bin/env bash
# What keeps a ship request from merging: the wait-for-owner label /approve-ship puts on it, `may-merge`, a changed head and a queued
# merge. The code host is a fixture driver answering from files and logging each call, reached through code-host and auto-land.
# Hosts, links and times are made up.
source "$(dirname "$0")/../lib/lib.sh"
readonly EXIT_REFUSED=1
readonly ITEM=7
readonly OTHER=99
readonly BR=feat/7-thing
readonly CR1=https://host.test/cr/1
readonly T_HEAD=2026-12-01T10:00:00Z
readonly T_CREATED=2026-12-01T09:00:00Z
readonly T_OPENED=2026-12-01T08:00:00Z
readonly AFTER_MINUTES=60
readonly QUIET_SECONDS=5400
readonly OLD_HEAD=1111111111111111111111111111111111111111
tmp="$(cd "$(mktemp -d)" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
export AGENT_KIT_SETTINGS="$tmp/settings.json" AGENT_KIT_HELD="$tmp/held" AGENT_KIT_AUTO_LAND_PROJECTS="$tmp/projects.txt" \
  AGENT_KIT_AUTO_LAND_LOG="$tmp/auto-land.jsonl" AGENT_KIT_AUTO_LAND_LOCK_DIR="$tmp/lock" AGENT_KIT_OUTCOME_LOG="$tmp/outcomes.jsonl" \
  AGENT_KIT_CHECK_LOG="$tmp/checks.jsonl" AGENT_KIT_CHECK_LOCK_DIR="$tmp/check-lock"
echo '{}' >"$AGENT_KIT_SETTINGS"
unset AGENT_KIT_PROJECT CLAUDE_CONFIG_DIR AGENT_KIT_CHECK_LOCK
AL="$src/kit/bin/landing/auto-land"; CH="$src/kit/bin/host/code-host"; CR="$src/kit/bin/host/cr-record"
export AGENT_KIT_AUTO_LAND_NOW="$(( $(jq -nr --arg t "$T_HEAD" '$t | fromdateiso8601') + QUIET_SECONDS ))"
eq() { [ "$2" = "$3" ] || { echo "  $1: expected '$2', got '$3'"; fails=$((fails+1)); }; }
mkdir -p "$tmp/osabin"; printf '#!/bin/sh\nexit 0\n' >"$tmp/osabin/osascript"; chmod +x "$tmp/osabin/osascript"; export PATH="$tmp/osabin:$PATH"

cat >"$tmp/driver.sh" <<'DRIVER_EOF'
#!/usr/bin/env bash
fix="$(git rev-parse --path-format=absolute --git-common-dir)/fix"
{ printf '%s\t' "$@" | tr '\n' '|'; echo; } >>"$fix/calls.log"
cmd="$1"; shift
case "$cmd" in
  info) cat "$fix/info.json" ;;
  list) cat "$fix/list" ;;
  find) : ;;
  snapshot) cat "$fix/snap-${1##*/}.json" || exit 2 ;;
  hold) echo "nothing to hold" ;;
  label)
    n="${1##*/}"; f="$fix/snap-$n.json"
    if [ "$2" = add ]; then jq --arg l "$3" '.labels += [$l]' "$f" >"$f.t"; else jq --arg l "$3" '.labels -= [$l]' "$f" >"$f.t"; fi
    mv "$f.t" "$f"; echo "labelled $3" ;;
  merge)
    if [ "$(cat "$fix/merge-mode" 2>/dev/null)" = queued ]; then echo queued; exit 0; fi
    echo "merged 0000000000000000000000000000000000000000" ;;
  *) exit 3 ;;
esac
DRIVER_EOF

mkproj() {
  P="$tmp/$1"; O="$tmp/$1-origin.git"; FIX="$P/.git/fix"; W="$tmp/$1-wt"; mkdir -p "$FIX"
  git init -q --bare -b main "$O"; git init -q -b main "$P"
  git -C "$P" config user.email t@example.com; git -C "$P" config user.name t
  git -C "$P" remote add origin "$O"
  git -C "$P" commit -q --allow-empty -m "chore: start"
  git -C "$P" checkout -q -b develop
  jq -n --argjson after "$AFTER_MINUTES" --arg driver "bash $tmp/driver.sh" '
    {environments: {dev: {branch: "develop"}, prod: {branch: "main"}}, auto_merge: {after_minutes: $after}, check: "true",
     code_host: {driver: $driver}}' >"$P/agent-kit.json"
  git -C "$P" add agent-kit.json; git -C "$P" commit -q -m "chore: adapter"
  git -C "$P" push -q origin main develop
  git -C "$P" worktree add -q -b "$BR" "$W" develop
  echo thing >"$W/thing.txt"; git -C "$W" add thing.txt; git -C "$W" commit -q -m "feat: add thing"
  git -C "$W" push -q origin "$BR"
  HEAD_SHA="$(git -C "$W" rev-parse HEAD)"
  echo '{"driver":"fake","change_requests":true,"viewer":"v","default_branch":"develop","merge_methods":["merge","squash"],"closes":null}' >"$FIX/info.json"
  echo "$CR1" >"$FIX/list"
  jq -n --arg url "$CR1" --arg head "$HEAD_SHA" --arg br "$BR" --arg hd "$T_HEAD" --arg cr "$T_CREATED" --arg title "feat: add thing (#$ITEM)" '
    {url: $url, state: "open", draft: false, title: $title, body: "## Why\n\nThings were missing.\n\n## What changes\n\nAdds thing.",
     base: "develop", branch: $br, head: $head, head_date: $hd, labels: [], created: $cr, merge: "clean", decision: "none",
     queued: false, merge_commit: null, viewer: "v",
     checks: [{id: "1", name: "ci", required: true, url: "u", started: $cr, bucket: "pass"}],
     talk: [], head_marks: [], unresolved: []}' >"$FIX/snap-1.json"
  printf '%s\n' "$P" >"$AGENT_KIT_AUTO_LAND_PROJECTS"
  (cd "$P" && "$CR" add --branch "$BR" --origin other --item "$ITEM" --cr "$CR1" >/dev/null)
  local f="$P/.git/agent-kit/requests/$BR.json"
  jq --arg o "$T_OPENED" '.opened = $o' "$f" >"$f.t" && mv "$f.t" "$f"
}
merge_calls() { /usr/bin/grep -c '^merge' "$FIX/calls.log" 2>/dev/null; true; }
al() { out="$(cd "$P" && "$AL" "$@" 2>&1)"; rc=$?; }
host() { out="$(cd "$P" && "$CH" "$@" 2>&1)"; rc=$?; }

# The request is ready and quiet, so auto-land would merge it: the fixture is able to tell.
mkproj control
al --dry-run; contains "control: auto-land would merge" "would merge" "$out"

# /approve-ship labels the request: auto-land leaves it.
mkproj held
host hold "$CR1"; check "hold through the front door" 0 "$rc"
host label "$CR1" add wait-for-owner; check "label through the front door" 0 "$rc"
al; check "held: auto-land runs" 0 "$rc"; contains "held: waits for the owner" "label wait-for-owner" "$out"
eq "held: no merge call" 0 "$(merge_calls)"

# A failing may-merge blocks the merge, by the front door and by auto-land.
mkproj after
mkdir -p "$P/private/features/$ITEM-thing"
printf 'After: %s (shares the table)\n' "$OTHER" >"$P/private/features/$ITEM-thing/item.md"
host merge "$CR1" --method squash --outside-workflow --expected-head "$HEAD_SHA"
check "may-merge fails: the merge is refused" "$EXIT_REFUSED" "$rc"
contains "may-merge fails: says what it waits for" "after $OTHER" "$out"
eq "may-merge fails: no merge call" 0 "$(merge_calls)"
al; contains "may-merge fails: auto-land waits too" "after $OTHER" "$out"; eq "may-merge fails: still no merge call" 0 "$(merge_calls)"

# A head that moved since the review blocks the merge.
mkproj moved
host merge "$CR1" --method squash --outside-workflow --expected-head "$OLD_HEAD"
check "changed head: refused" "$EXIT_REFUSED" "$rc"; contains "changed head: says so" "reviewed head changed" "$out"
eq "changed head: no merge call" 0 "$(merge_calls)"

# A queued merge is not reported as merged.
mkproj queued
echo queued >"$FIX/merge-mode"
host merge "$CR1" --method squash --outside-workflow --expected-head "$HEAD_SHA"
check "queued: the front door passes it on" 0 "$rc"; contains "queued: says queued" queued "$out"; lacks "queued: not merged" merged "$out"
mkproj queued2
echo queued >"$FIX/merge-mode"
al; contains "queued: auto-land says queued" "queued" "$out"; lacks "queued: auto-land does not say merged" "merged " "$out"

exit "$fails"
