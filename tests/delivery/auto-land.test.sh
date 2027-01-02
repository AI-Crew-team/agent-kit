#!/usr/bin/env bash
# kit/bin/landing/auto-land: the decision (which requests would merge, which wait and why), the merge, and what follows it. Every
# project is a fixture repository with a bare origin; its code host is a driver script answering from files and logging
# each call. Hosts, links, sessions and times are made up.
source "$(dirname "$0")/../lib/lib.sh"
readonly POLL=0.2
readonly REMOTE_GONE_NOTE="deleted remote branch feat/7-thing (made up)"
readonly READY_SECONDS=60   # for a started process to show up in lsof; reached only when it never will
readonly EXIT_USAGE=2
readonly EXIT_FAILED=1
readonly EXIT_NOT_SET_UP=1
readonly EXIT_NO_PART=3
readonly EXIT_UNKNOWN=4
readonly ITEM=7
readonly BR=feat/7-thing
readonly BR_NOID=feat/thing
readonly DEV=develop
readonly CR1=https://host.test/cr/1
readonly T_CREATED=2026-12-01T09:00:00Z
readonly T_HEAD=2026-12-01T10:00:00Z
readonly T_OPENED=2026-12-01T08:00:00Z
readonly T_ACTIVE=2026-12-01T11:00:00.000Z
readonly T_ACTIVE_COMMENT=2026-12-01T11:00:00Z
readonly T_BOT_COMMENT=2026-12-01T11:20:00Z
readonly SECONDS_PER_MINUTE=60
readonly NOW_AFTER_HEAD_MIN=90
readonly SESSION=sess-one
readonly SHORT=7
readonly PARENTS_ONE=2   # rev-list --parents prints the commit and its one parent
readonly LOCK_WAIT=30
readonly HOLD_SECONDS=60
readonly HOLD_SHORT_SECONDS=4
readonly PASS_MAX_AGE_SECS=604800   # lib.sh LIB_PASS_MAX_AGE
readonly LOCK_POLLS=10
readonly AFTER_MINUTES=60
readonly MINUTES_SHORT=59
readonly AFTER_LONG=120
readonly T_OWNER_EARLY=2026-12-01T08:30:00.000Z
readonly T_OWNER_ANSWER=2026-12-01T08:40:00.000Z
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME"
# This machine lets every scan remove finished worktrees; without the setting they are only listed (docs/new-machine.md).
export AGENT_KIT_SETTINGS="$tmp/settings.json"; echo '{"remove_finished_worktrees": "all"}' >"$AGENT_KIT_SETTINGS"
# What a removal could lose is held (kit/bin/stages/held), in a made-up folder here, never in the owner's.
export AGENT_KIT_HELD="$tmp/held"
source "$src/tests/lib/held-lib.sh"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
unset AGENT_KIT_PROJECT CLAUDE_CODE_SESSION_ID CLAUDE_CONFIG_DIR AGENT_KIT_CHECK_LOCK
AL="$src/kit/bin/landing/auto-land"
CR="$src/kit/bin/host/cr-record"
export AGENT_KIT_AUTO_LAND_PROJECTS="$tmp/projects.txt"
export AGENT_KIT_AUTO_LAND_LOG="$tmp/auto-land.jsonl"
export AGENT_KIT_AUTO_LAND_LOCK_DIR="$tmp/lock"
export AGENT_KIT_OUTCOME_LOG="$tmp/outcomes.jsonl"
export AGENT_KIT_CHECK_LOG="$tmp/state/checks.jsonl"
export AGENT_KIT_CHECK_LOCK_DIR="$tmp/check-lock"
# A fake osascript is first on PATH for the whole file: no test can show a real notification. Each call logs "--call", then its
# arguments one per line, then what stdin held. The mode file says: ok (default), fail, or hang (sleeps OSA_HANG seconds).
readonly OSA_HANG=60
export OSA_LOG="$tmp/osa.log" OSA_MODE="$tmp/osa.mode" OSA_HANG
mkdir -p "$tmp/osabin"
cat >"$tmp/osabin/osascript" <<'OSA_EOF'
#!/usr/bin/env bash
{ echo "--call"; printf '%s\n' "$@"; echo "stdin=[$([ -t 0 ] || cat)]"; } >>"$OSA_LOG"
case "$(cat "$OSA_MODE" 2>/dev/null)" in
  fail) echo "osascript: boom" >&2; exit 1 ;;
  hang) sleep "$OSA_HANG" >/dev/null 2>&1; exit 0 ;;
esac
exit 0
OSA_EOF
chmod +x "$tmp/osabin/osascript"
export PATH="$tmp/osabin:$PATH"
cfg="$tmp/cfg"; mkdir -p "$cfg/projects/p"
epoch() { jq -nr --arg t "$1" '$t | fromdateiso8601'; }
NOW_BASE="$(( $(epoch "$T_HEAD") + NOW_AFTER_HEAD_MIN * SECONDS_PER_MINUTE ))"
export AGENT_KIT_AUTO_LAND_NOW="$NOW_BASE"
eq() { [ "$2" = "$3" ] || { echo "  $1: expected '$2', got '$3'"; fails=$((fails+1)); }; }

# The project's code host: answers from <git dir>/fix, logs each call; `merge` makes one squash commit on the bare origin.
cat >"$tmp/driver.sh" <<'DRIVER_EOF'
#!/usr/bin/env bash
fix="$(git rev-parse --path-format=absolute --git-common-dir)/fix"
{ printf '%s\t' "$@" | tr '\n' '|'; echo; } >>"$fix/calls.log"
{ for v in AGENT_KIT_CHECK_LOCK AGENT_KIT_CHECK_LOCK_DIR AGENT_KIT_CHECK_LOCK_TIMEOUT AGENT_KIT_CHECK_LOCK_POLL; do
    if [ -n "${!v+x}" ]; then echo "$v=<${!v}>"; else echo "$v unset"; fi; done; } >"$fix/env.out"
cmd="$1"; shift
case "$cmd" in
  info) cat "$fix/info.json" ;;
  list) cat "$fix/list" ;;
  snapshot) n="${1##*/}"; [ ! -e "$fix/down" ] || { echo "host: no answer" >&2; exit 1; }; [ ! -e "$fix/warn" ] || { rm -f "$fix/warn"; echo "warning: the host is slow today" >&2; }; cat "$fix/snap-$n.json" || exit 2 ;;
  merge)
    mode="$(cat "$fix/merge-mode" 2>/dev/null || echo merged)"
    case "$mode" in fail) echo "host refused: boom" >&2; exit 1 ;; silent) exit 1 ;; queued-fail) jq '.queued = true' "$fix/snap-${1##*/}.json" >"$fix/t" && mv "$fix/t" "$fix/snap-${1##*/}.json"; echo "host: cannot read the state" >&2; exit 1 ;; queued) echo queued; exit 0 ;; esac
    n="${1##*/}"; shift; msg=""
    while [ $# -gt 0 ]; do case "$1" in --message) msg="$2"; shift 2 ;; *) shift ;; esac; done
    snapf="$fix/snap-$n.json"; head="$(jq -r .head "$snapf")"; title="$(jq -r .title "$snapf")"
    o="$(git remote get-url origin)"
    export GIT_AUTHOR_NAME=h GIT_AUTHOR_EMAIL=h@example.com GIT_COMMITTER_NAME=h GIT_COMMITTER_EMAIL=h@example.com
    new="$(printf '%s\n\n%s\n' "$title" "$msg" | git --git-dir="$o" commit-tree "$(git --git-dir="$o" rev-parse "$head^{tree}")" -p "$(git --git-dir="$o" rev-parse refs/heads/develop)")"
    git --git-dir="$o" update-ref refs/heads/develop "$new"
    jq --arg c "$new" '.state = "merged" | .merge_commit = $c' "$snapf" >"$snapf.t" && mv "$snapf.t" "$snapf"
    [ "$mode" != merged-down ] || { touch "$fix/down"; echo "host: no answer" >&2; exit 1; }
    [ "$mode" != merged-fail ] || { echo "host: cannot read the state" >&2; exit 1; }
    [ ! -e "$fix/merge-note" ] || cat "$fix/merge-note" >&2
    echo "merged $new" ;;
  *) exit 3 ;;
esac
DRIVER_EOF

# mkproj NAME [ADAPTER-FILTER]: a project with origin, a develop branch, a branch feat/7-thing with one commit (pushed,
# its own worktree), a driver, and a green request 1 on it. Sets P (main folder), O (origin), FIX, W (the branch's
# worktree), HEAD_SHA, and points the environment at them. The adapter filter is a jq filter applied to the adapter.
mkproj() {
  P="$tmp/$1"; O="$tmp/$1-origin.git"; FIX="$P/.git/fix"; W="$tmp/$1-wt"; mkdir -p "$FIX"
  git init -q --bare -b main "$O"
  git init -q -b main "$P"
  git -C "$P" config user.email t@example.com; git -C "$P" config user.name t; git -C "$P" config commit.gpgsign false
  git -C "$P" remote add origin "$O"
  git -C "$P" commit -q --allow-empty -m "chore: start"
  git -C "$P" checkout -q -b "$DEV"
  jq -n --argjson after "$AFTER_MINUTES" --arg driver "bash $tmp/driver.sh" --arg log "$tmp/$1-moments.log" '
    {environments: {dev: {branch: "develop"}, prod: {branch: "main"}}, auto_merge: {after_minutes: $after}, check: "true",
     code_host: {driver: $driver}, tracker: {writes: "auto", moments: {"planning-started": null, "spec-approved": null, "build-started": null,
       "build-finished": null, landed: ("echo moment <N> >> " + $log), "release-checked": null, released: null, "sent-back": null}}}' \
    | jq "${2:-.}" >"$P/agent-kit.json"
  git -C "$P" add agent-kit.json; git -C "$P" commit -q -m "chore: adapter"
  git -C "$P" push -q origin main "$DEV"
  git -C "$P" worktree add -q -b "$BR" "$W" "$DEV"
  echo thing >"$W/thing.txt"; git -C "$W" add thing.txt; git -C "$W" commit -q -m "feat: add thing"
  git -C "$W" push -q origin "$BR"
  HEAD_SHA="$(git -C "$W" rev-parse HEAD)"
  echo '{"driver":"fake","change_requests":true,"viewer":"v","default_branch":"develop","merge_methods":["merge","squash"],"closes":null}' >"$FIX/info.json"
  echo "$CR1" >"$FIX/list"
  snap 1
  printf '%s\n' "$P" >"$AGENT_KIT_AUTO_LAND_PROJECTS"
  export AGENT_KIT_AUTO_LAND_NOW="$NOW_BASE"
  rm -f "$AGENT_KIT_AUTO_LAND_LOG" "$AGENT_KIT_OUTCOME_LOG"
  record other   # the machine's own agents opened the request
}
# snap N [FILTER]: the snapshot of request N: green, open, clean, on feat/7-thing; FILTER is a jq filter over it.
snap() {
  jq -n --arg url "https://host.test/cr/$1" --arg head "$HEAD_SHA" --arg br "$BR" --arg hd "$T_HEAD" --arg cr "$T_CREATED" --arg title "feat: add thing (#$ITEM)" '
    {url: $url, state: "open", draft: false, title: $title, body: "## Why\n\nThings were missing.\n\n## What changes\n\nAdds thing.",
     base: "develop", branch: $br, head: $head, head_date: $hd, labels: [], created: $cr, merge: "clean", decision: "none",
     queued: false, merge_commit: null, viewer: "v",
     checks: [{id: "1", name: "ci", required: true, url: "u", started: $cr, bucket: "pass"}],
     talk: [], head_marks: [], unresolved: []}' | jq "${2:-.}" >"$FIX/snap-$1.json"
}
# run ARGS...: auto-land in the project, output and errors together; sets rc.
run() { out="$(cd "$P" && "$AL" "$@" 2>&1)"; rc=$?; }
merge_calls() { /usr/bin/grep -c '^merge[[:space:]]' "$FIX/calls.log" 2>/dev/null; true; }
dry() { run --dry-run; }   # a decision under --dry-run
# decide NAME FILTER EXPECTED: snapshot FILTER, a dry run; the output holds EXPECTED and the exit code is 0.
decide() { snap 1 "$2"; dry; check "$1" 0 "$rc"; contains "$1" "$3" "$out"; }
# record ORIGIN [SESSION]: the record of request 1, as open-request leaves it, with its `opened` far back.
record() {
  local f
  if [ -n "${2:-}" ]; then (cd "$P" && "$CR" add --branch "$BR" --origin "$1" --item "$ITEM" --cr "$CR1" --session "$2" --config-dir "$cfg" >/dev/null)
  else (cd "$P" && "$CR" add --branch "$BR" --origin "$1" --item "$ITEM" --cr "$CR1" --config-dir "$cfg" >/dev/null); fi
  f="$P/.git/agent-kit/requests/$BR.json"
  jq --arg o "$T_OPENED" '.opened = $o' "$f" >"$f.t" && mv "$f.t" "$f"
}
# record_for BRANCH LINK: the same record for another branch: this clone's agents opened that request too.
record_for() {
  local f="$P/.git/agent-kit/requests/$1.json"
  (cd "$P" && "$CR" add --branch "$1" --origin other --cr "$2" --config-dir "$cfg" >/dev/null)
  jq --arg o "$T_OPENED" '.opened = $o' "$f" >"$f.t" && mv "$f.t" "$f"
}
human() { jq -nc --arg t "$1" --arg ts "$2" '{type: "user", timestamp: $ts, entrypoint: "cli", origin: {kind: "human"}, message: {role: "user", content: $t}}'; }
say() { jq -nc --arg t "$1" '{type: "assistant", timestamp: "2026-12-01T09:00:00.000Z", message: {role: "assistant", content: [{type: "text", text: $t}]}}'; }
ask() { jq -nc '{type: "assistant", timestamp: "2026-12-01T09:00:00.000Z", message: {role: "assistant", content: [{type: "tool_use", id: "tu1", name: "AskUserQuestion", input: {}}]}}'; }
session() { printf '%s\n' "$@" >"$cfg/projects/p/$SESSION.jsonl"; }
workflow_folder() {   # workflow_folder [PASS]: the item's handoff folder with a playtest.md that passes (default) or says not ready
  local d="$P/private/features/$ITEM-thing"
  mkdir -p "$d"
  if [ "${1:-pass}" = pass ]; then printf '# Playtest\n\nHead: %s\nVerdict: ready\n' "$HEAD_SHA" >"$d/playtest.md"
  else printf '# Playtest\n\nHead: %s\nVerdict: not ready\n' "$HEAD_SHA" >"$d/playtest.md"; fi
}

# --- a request that is ready and quiet would merge ----------------------------------------------------------------------
mkproj ready
dry
check "ready, quiet: dry run" 0 "$rc"
eq "ready, quiet: the line" "ready $CR1: would merge" "$out"
eq "dry run merges nothing" 0 "$(merge_calls)"
[ ! -e "$P/.git/agent-kit/auto-land-pending.tsv" ] || { echo "  dry run: wrote a pending row"; fails=$((fails+1)); }
eq "dry run: the dev branch of origin did not move" "$(git -C "$P" rev-parse "$DEV")" "$(git --git-dir="$O" rev-parse "$DEV")"
last="$(tail -n 1 "$AGENT_KIT_AUTO_LAND_LOG")"
eq "log: project" ready "$(jq -r .project <<<"$last")"
eq "log: cr" "$CR1" "$(jq -r .cr <<<"$last")"
eq "log: branch" "$BR" "$(jq -r .branch <<<"$last")"
eq "log: item" "$ITEM" "$(jq -r .item <<<"$last")"
eq "log: result" "would merge" "$(jq -r .result <<<"$last")"
for k in ts reason commit; do jq -e "has(\"$k\")" <<<"$last" >/dev/null || { echo "  log: no key $k"; fails=$((fails+1)); }; done
run --dry-run --project "$P"; check "--project" 0 "$rc"; eq "--project: the line" "ready $CR1: would merge" "$out"

# --- each condition alone -----------------------------------------------------------------------------------------------
decide "draft" '.draft = true' "waits: draft"
decide "closed" '.state = "closed"' "waits: not open"
decide "wait-for-owner waits" '.labels = ["wait-for-owner"]' "waits: label wait-for-owner"
decide "other labels do not wait" '.labels = ["bug"]' "would merge"
decide "changes requested" '.decision = "changes_requested"' "waits: changes requested"
decide "conflict" '.merge = "dirty"' "waits: conflict"
for w in behind blocked unknown unstable; do decide "merge $w" ".merge = \"$w\"" "waits: merge state $w"; done
decide "red check never merges" '.checks[0].bucket = "fail"' "waits: red check ci"
decide "pending check waits" '.checks[0].bucket = "pending"' "waits: pending check ci"
decide "one red among green" '.checks += [{name: "lint", bucket: "fail"}]' "waits: red check lint"
decide "queued by the host" '.queued = true' "waits: queued"
# a red check also stops --now
snap 1 '.checks[0].bucket = "fail"'; run --dry-run --now "$CR1"; check "red check with --now" 0 "$rc"; contains "red check with --now" "waits: red check ci" "$out"
# wait-for-owner: waits without --now, merges with it
snap 1 '.labels = ["wait-for-owner"]'
run --dry-run --now "$CR1"; check "wait-for-owner with --now" 0 "$rc"; contains "wait-for-owner with --now" "would merge" "$out"
dry; contains "wait-for-owner without --now" "waits: label wait-for-owner" "$out"

# --- no CI at all: a recorded local pass ----------------------------------------------------------------------------------
snap 1 '.checks = []'
dry; contains "no CI, no pass" "waits:" "$out"; contains "no CI, no pass names the check" "check-commit" "$out"
fixture_check="$(cd "$W" && "$src/kit/bin/checks/check-commit" "$HEAD_SHA" 2>&1)"; fixture_rc=$?
check "fixture check-commit pass" 0 "$fixture_rc"
[ "$fixture_rc" -eq 0 ] || echo "$fixture_check"
dry; contains "no CI, recorded pass" "would merge" "$out"
# Only evidence of a pass of the declared check counts: a bare marker, an expired pass and a pass of another check are no pass.
state_dir="$(git -C "$P" rev-parse --path-format=absolute --git-common-dir)/agent-kit"
marker="$state_dir/checks/$HEAD_SHA"
rm -rf "$tmp/pass.saved"; mkdir -p "$tmp/pass.saved"; cp -R "$state_dir/." "$tmp/pass.saved/"
rm -f "$state_dir/ledger.tsv"; date -u +%Y-%m-%dT%H:%M:%SZ >"$marker"
dry; contains "no CI, a bare marker is no pass" "check-commit" "$out"; lacks "no CI, a bare marker never merges" "would merge" "$out"
rm -f "$marker"; dry; contains "no CI, no marker and no ledger row" "check-commit" "$out"
rm -rf "$state_dir"; mkdir -p "$state_dir"; cp -R "$tmp/pass.saved/." "$state_dir/"
dry; contains "no CI, the recorded pass is back" "would merge" "$out"
AGENT_KIT_LEDGER_NOW=$(( $(date +%s) + PASS_MAX_AGE_SECS + 1 )) dry
contains "no CI, an expired pass waits" "check-commit" "$out"; lacks "no CI, an expired pass never merges" "would merge" "$out"
jq '.check = "true # another check"' "$P/agent-kit.json" >"$P/a.t" && mv "$P/a.t" "$P/agent-kit.json"
dry; contains "no CI, a pass of another check waits" "check-commit" "$out"; lacks "no CI, a pass of another check never merges" "would merge" "$out"
git -C "$P" checkout -q -- agent-kit.json
dry; contains "no CI, the declared check is back" "would merge" "$out"
git -C "$P" worktree list >/dev/null
jq 'del(.check)' "$P/agent-kit.json" >"$P/a.t" && mv "$P/a.t" "$P/agent-kit.json"
dry; contains "no CI, no check key in the adapter" "check-commit" "$out"
git -C "$P" checkout -q -- agent-kit.json

# --- the session ------------------------------------------------------------------------------------------------------------
snap 1; record other "$SESSION"
session "$(human 'go on' $T_OWNER_EARLY)" "$(say 'Shall I merge this now?')"
dry; contains "a question in text holds nothing" "would merge" "$out"
session "$(human 'go on' $T_OWNER_EARLY)" "$(ask)"
dry; contains "open question waits" "waits: the session asks the owner a question" "$out"
session "$(ask)" "$(human 'yes' $T_OWNER_ANSWER)"
dry; contains "answered question does not wait" "would merge" "$out"
session "$(say 'Shall I merge this now?')" "$(human 'yes' "$T_ACTIVE")"
dry; contains "an owner message restarts the hour" "waits: quiet time not over, minutes left: 30" "$out"
snap 1 '.talk = [{kind: "comment", who: "a", bot: false, at: "'"$T_ACTIVE_COMMENT"'", url: "u", body: "hm", thread: null}]'
session "$(say 'Done.')"
dry; contains "a human comment restarts the hour" "waits: quiet time not over, minutes left: 30" "$out"
snap 1 '.talk = [{kind: "comment", who: "bot", bot: true, at: "'"$T_BOT_COMMENT"'", url: "u", body: "report", thread: null}]'
dry; contains "a bot comment does not restart it" "would merge" "$out"
rm -f "$P/.git/agent-kit/requests/$BR.json"; record other

# --- quiet time --------------------------------------------------------------------------------------------------------------
snap 1
export AGENT_KIT_AUTO_LAND_NOW="$(( $(epoch "$T_HEAD") + MINUTES_SHORT * SECONDS_PER_MINUTE ))"
dry; contains "59 minutes after the head" "waits: quiet time not over, minutes left: 1" "$out"
run --dry-run --now "$CR1"; contains "--now skips the quiet time" "would merge" "$out"
export AGENT_KIT_AUTO_LAND_NOW="$(( $(epoch "$T_HEAD") + AFTER_MINUTES * SECONDS_PER_MINUTE ))"
dry; contains "60 minutes after the head" "would merge" "$out"
export AGENT_KIT_AUTO_LAND_NOW="$NOW_BASE"
jq --argjson m "$AFTER_LONG" '.auto_merge.after_minutes = $m' "$P/agent-kit.json" >"$P/a.t" && mv "$P/a.t" "$P/agent-kit.json"
dry; contains "after_minutes 120" "waits: quiet time not over, minutes left: 30" "$out"
git -C "$P" checkout -q -- agent-kit.json

# --- where the request came from -----------------------------------------------------------------------------------------------
record workflow
dry; contains "a workflow request with no handoff folder waits" "waits:" "$out"; contains "no folder: the reason says so" "handoff folder" "$out"
workflow_folder notready
dry; contains "a workflow request whose verdict refuses waits" "waits: playtest verdict" "$out"
workflow_folder
dry; contains "a workflow request with a passing record" "would merge" "$out"
printf '# Playtest\n\n## Only you can check\n\n- Log in with the real account | secret | tried a test account | enter the code from your phone\n\nHead: %s\nVerdict: ready\n' "$HEAD_SHA" >"$P/private/features/$ITEM-thing/playtest.md"
dry; contains "a ready item with an owner check waits" "waits: the owner has a check to do first" "$out"
printf '# Playtest\n\n## Only you can check:\n\n- Log in with the real account | secret | tried a test account | enter the code from your phone\n\nHead: %s\nVerdict: ready\n' "$HEAD_SHA" >"$P/private/features/$ITEM-thing/playtest.md"
dry; contains "an owner check under a heading that nearly matches still holds the request" "waits:" "$out"; lacks "a near heading does not merge" "would merge" "$out"
workflow_folder
rm -f "$P/private/features/$ITEM-thing/playtest.md"
dry; contains "a workflow request with no playtest.md waits" "waits: no playtest.md" "$out"
rm -f "$P/.git/agent-kit/requests/$BR.json"; record other
# the handoff names the branch: also the workflow, with its item from the folder name
workflow_folder
printf 'Integration branch: %s\n' "$BR" >"$P/private/features/$ITEM-thing/playtest-handoff.md"
printf 'Door: two-way (playtest, 2026-12-01)\n' >"$P/private/features/$ITEM-thing/item.md"
dry; contains "a handoff names the branch" "would merge" "$out"
rm -f "$P/private/features/$ITEM-thing/playtest.md"
dry; contains "handoff names the branch, no playtest.md" "waits: no playtest.md" "$out"
rm -r "${P:?}/private"
# another way: the item id comes from the branch name
dry; contains "made another way" "would merge" "$out"
git -C "$W" branch -q -m "$BR" "$BR_NOID"
record_for "$BR_NOID" "$CR1"
snap 1 ".branch = \"$BR_NOID\""
dry; contains "no item id in the branch name" "waits: no item id in the branch name" "$out"
git -C "$W" branch -q -m "$BR_NOID" "$BR"

# --- the message must compose ---------------------------------------------------------------------------------------------------
decide "a title that is no Conventional Commits header" '.title = "Add thing"' "waits: landing message"
decide "a Conventional Commits title without the task id suffix" '.title = "feat: add thing"' "waits: the request's title does not end with the task id"

# --- projects ------------------------------------------------------------------------------------------------------------------
# No auto_merge key: the hourly merge is off, like `false`, and no code host is called. `{}` turns it on, with 60 minutes.
readonly NO_KEY="no auto_merge key: the hourly merge is off"
mkproj nokey 'del(.auto_merge)'
dry; check "no auto_merge key" 0 "$rc"; eq "no auto_merge key: the line" "nokey: skipped: $NO_KEY" "$out"
run; check "no auto_merge key, a real run" 0 "$rc"; eq "no auto_merge key, a real run: the line" "nokey: skipped: $NO_KEY" "$out"
[ ! -e "$FIX/calls.log" ] || { echo "  no auto_merge key: the code host was called"; fails=$((fails+1)); }
run --now "$CR1"; check "--now with no auto_merge key" "$EXIT_USAGE" "$rc"; contains "--now with no auto_merge key says why" "$NO_KEY" "$out"
mkproj nullkey '.auto_merge = null'
dry; eq "auto_merge null: the line" "nullkey: skipped: $NO_KEY" "$out"
mkproj off '.auto_merge = false'
dry; check "auto_merge false" 0 "$rc"; eq "auto_merge false: the line" "off: skipped: auto_merge is false" "$out"
[ ! -e "$FIX/calls.log" ] || { echo "  auto_merge false: the code host was called"; fails=$((fails+1)); }
run --now "$CR1"; check "--now with auto_merge false" "$EXIT_USAGE" "$rc"
mkproj badkey '.auto_merge = {after_minutes: 0}'
dry; contains "after_minutes 0" "skipped:" "$out"
mkproj badkey2 '.auto_merge = "yes"'
dry; contains "auto_merge not an object" "skipped:" "$out"
mkproj defmin '.auto_merge = {}'
dry; contains "auto_merge {}: on" "would merge" "$out"
AGENT_KIT_AUTO_LAND_NOW=$(( $(epoch "$T_HEAD") + MINUTES_SHORT * SECONDS_PER_MINUTE )) dry
contains "after_minutes defaults to 60" "waits: quiet time not over, minutes left: 1" "$out"
run --now "$CR1"; check "--now with auto_merge {}" 0 "$rc"; contains "--now with auto_merge {}" "merged" "$out"
# the owner's typed merge ends the Playtest note of its session for the Lanify connector, also when the tracker's own moment cannot run
mkproj notes '.auto_merge = {} | .tracker.name = "Lanify" | .tracker.project = "DEM" | del(.tracker.moments)'
NOTE_FILE="$HOME/.config/lanify-connect/notes/$SESSION.json"; mkdir -p "${NOTE_FILE%/*}"; echo '{"/a": {"written": "0"}}' >"$HOME/.config/lanify-connect/setup.json"
printf '{"role": "Playtest", "task": "DEM-%s"}\n' "$ITEM" >"$NOTE_FILE"
CLAUDE_CODE_SESSION_ID="$SESSION" dry
eq "a dry run changes no note" '{"role": "Playtest", "task": "DEM-7"}' "$(cat "$NOTE_FILE")"
CLAUDE_CODE_SESSION_ID="$SESSION" run --now "$CR1"; contains "--now merges with no moments" "merged" "$out"
eq "--now ends the Playtest note" '{"role": "Playtest", "task": "DEM-7", "end": "SUCCEEDED"}' "$(cat "$NOTE_FILE")"
mkproj notes2 '.auto_merge = {} | .tracker.name = "Lanify" | .tracker.project = "DEM" | del(.tracker.moments)'
printf '{"role": "Playtest", "task": "DEM-%s"}\n' "$ITEM" >"$NOTE_FILE"
CLAUDE_CODE_SESSION_ID="$SESSION" run; eq "a run of the timer ends no note" '{"role": "Playtest", "task": "DEM-7"}' "$(cat "$NOTE_FILE")"
# an ordinary chat that opened a thread for the item holds only a leave: its typed merge of that item ends nothing
mkproj notes3 '.auto_merge = {} | .tracker.name = "Lanify" | .tracker.project = "DEM" | del(.tracker.moments)'
printf '{"leave": "DEM-%s"}\n' "$ITEM" >"$NOTE_FILE"
CLAUDE_CODE_SESSION_ID="$SESSION" run --now "$CR1"; contains "--now merges beside a leave" "merged" "$out"
eq "--now after a launch for the item writes no end" '{"leave": "DEM-7"}' "$(cat "$NOTE_FILE")"
rm -rf "$HOME/.config/lanify-connect"
mkproj nodev 'del(.environments.dev)'
dry; contains "no dev branch" "skipped:" "$out"
mkproj nocr
echo '{"driver":"git","change_requests":false,"viewer":null,"default_branch":"develop","merge_methods":[],"closes":null}' >"$FIX/info.json"
dry; contains "no change requests" "skipped: the code host has no change requests" "$out"
echo '{"driver":"fake","change_requests":true,"viewer":"v","default_branch":"develop","merge_methods":["merge"],"closes":null}' >"$FIX/info.json"
dry; contains "no squash" "skipped:" "$out"; contains "no squash: says squash" "squash" "$out"

# --- --applies: whether the hourly merge really happens (a fake launchctl stands for the timer) ------------------------------------
fakebin="$tmp/fakebin"; mkdir -p "$fakebin"
printf '#!/usr/bin/env bash\n[ -e "%s/loaded" ]\n' "$fakebin" >"$fakebin/launchctl"; chmod +x "$fakebin/launchctl"
printf '#!/usr/bin/env bash\necho "%s/program"\n' "$fakebin" >"$fakebin/plutil"; chmod +x "$fakebin/plutil"
: >"$fakebin/program"
export AGENT_KIT_LAUNCH_AGENTS_DIR="$tmp/agents"; mkdir -p "$AGENT_KIT_LAUNCH_AGENTS_DIR"
applies() { out="$(cd "$P" && PATH="$fakebin:$PATH" "$AL" --applies 2>&1)"; rc=$?; }
mkproj app '.auto_merge = {}'
rm -f "$AGENT_KIT_AUTO_LAND_PROJECTS"   # mkproj lists the project
applies; check "--applies, nothing set up: exit" "$EXIT_NOT_SET_UP" "$rc"
eq "--applies, nothing set up" "not set up: the project is not on the auto-land list; the timer is not running (into $DEV after $AFTER_MINUTES quiet minutes)" "$out"
printf '%s\n' "$P" >"$AGENT_KIT_AUTO_LAND_PROJECTS"
applies; contains "--applies, listed, no timer" "not set up: the timer is not running" "$out"
: >"$AGENT_KIT_LAUNCH_AGENTS_DIR/local.agent-kit.auto-land.plist"; : >"$fakebin/loaded"
applies; check "--applies: exit" 0 "$rc"; eq "--applies" "applies: into $DEV after $AFTER_MINUTES quiet minutes" "$out"
out="$("$AL" --applies --project "$W" 2>&1)"; contains "--applies from a linked worktree, --project" "into $DEV" "$out"
mkproj appoff '.auto_merge = false'; applies; check "--applies turned off: exit" "$EXIT_NO_PART" "$rc"; eq "--applies turned off" "does not apply: auto_merge is false" "$out"
mkproj appnokey 'del(.auto_merge)'; applies; check "--applies no key: exit" "$EXIT_NO_PART" "$rc"; eq "--applies no key" "does not apply: $NO_KEY" "$out"
mkproj appnodev 'del(.environments.dev)'; applies; check "--applies no dev branch: exit" "$EXIT_NO_PART" "$rc"; contains "--applies no dev branch" "does not apply: no environments.dev.branch" "$out"
mkproj appprod '.environments.prod.branch = .environments.dev.branch'; applies; contains "--applies dev is production" "is the production branch" "$out"
mkproj appnocr
echo '{"driver":"git","change_requests":false,"viewer":null,"default_branch":"develop","merge_methods":[],"closes":null}' >"$FIX/info.json"
applies; check "--applies no change requests: exit" "$EXIT_NO_PART" "$rc"; contains "--applies no change requests" "does not apply: the code host has no change requests" "$out"
rm "$FIX/info.json"; applies; check "--applies, the host does not answer: exit" "$EXIT_UNKNOWN" "$rc"; contains "--applies, the host does not answer" "unknown: the code host" "$out"
# A driver that refuses the command (usage, or no such thing) takes no part: no retry would change it. A failure that may pass
# (network, sign-in: `failed`) stays unknown.
mkproj apprefuses '.code_host.driver = "bash refuse.sh"'
readonly DRIVER_USAGE=2
readonly DRIVER_NONE=3
for code in "$DRIVER_USAGE" "$DRIVER_NONE"; do
  printf 'echo "code-host: refused" >&2\nexit %s\n' "$code" >"$P/refuse.sh"
  applies; check "--applies, the driver exits $code on info: exit" "$EXIT_NO_PART" "$rc"
  contains "--applies, the driver exits $code on info" "does not apply: the code host refuses info: code-host: refused" "$out"
  dry; contains "the run skips a driver that exits $code on info" "skipped: the code host refuses info" "$out"
done
printf 'echo "gh failed: dial tcp" >&2\nexit 1\n' >"$P/refuse.sh"
applies; check "--applies, the driver fails on info: exit" "$EXIT_UNKNOWN" "$rc"; contains "--applies, the driver fails on info" "unknown: the code host does not answer info" "$out"
rm -f "$AGENT_KIT_AUTO_LAND_PROJECTS"

# --- the list file --------------------------------------------------------------------------------------------------------------
list="$AGENT_KIT_AUTO_LAND_PROJECTS"
rm -f "$list"
out="$("$AL" --list 2>&1)"; rc=$?; check "--list with no file" 0 "$rc"; eq "--list with no file prints nothing" "" "$out"
mkproj one; P1="$P"
mkproj two; P2="$P"; rm -f "$list"
out="$("$AL" --add "$P1" 2>&1)"; rc=$?; check "--add" 0 "$rc"
out="$("$AL" --add "$P2" 2>&1)"; rc=$?; check "--add a second" 0 "$rc"
out="$("$AL" --add "$P1" 2>&1)"; rc=$?; check "--add twice" 0 "$rc"
eq "--list" "$P1
$P2" "$("$AL" --list)"
printf '# a comment\n\n' >>"$list"
eq "--list ignores comments and blank lines" "$P1
$P2" "$("$AL" --list)"
out="$("$AL" --add "$P1/.." 2>&1)"; rc=$?; check "--add a folder that is no main worktree" "$EXIT_USAGE" "$rc"
out="$("$AL" --add "$W" 2>&1)"; rc=$?; check "--add a linked worktree" "$EXIT_USAGE" "$rc"
mkdir "$tmp/plain"; out="$("$AL" --add "$tmp/plain" 2>&1)"; rc=$?; check "--add a plain folder" "$EXIT_USAGE" "$rc"
mkproj warn '.auto_merge = false'; printf '%s\n%s\n# a comment\n' "$P1" "$P2" >"$list"; out="$("$AL" --add "$P" 2>&1)"; rc=$?; check "--add a project turned off" 0 "$rc"; contains "--add warns that it is skipped" "auto_merge is false" "$out"
out="$("$AL" --remove "$P" 2>&1)"; rc=$?; check "--remove" 0 "$rc"
mkproj warnnokey 'del(.auto_merge)'; printf '%s\n%s\n# a comment\n' "$P1" "$P2" >"$list"; out="$("$AL" --add "$P" 2>&1)"; rc=$?; check "--add a project with no key" 0 "$rc"
contains "--add warns that it has no key" "warning: $P is skipped: $NO_KEY" "$out"
"$AL" --remove "$P" >/dev/null 2>&1
eq "--list after --remove" "$P1
$P2" "$("$AL" --list)"
/usr/bin/grep -q '^# a comment' "$list" || { echo "  --remove dropped a comment"; fails=$((fails+1)); }
out="$("$AL" --remove "$tmp/nowhere" 2>&1)"; rc=$?; check "--remove an unlisted folder" 0 "$rc"
out="$("$AL" --bogus 2>&1)"; rc=$?; check "unknown option" "$EXIT_USAGE" "$rc"
out="$("$AL" --add 2>&1)"; rc=$?; check "--add with no folder" "$EXIT_USAGE" "$rc"
# the whole list: both projects are read, each its own line
out="$("$AL" --dry-run 2>&1)"; rc=$?; check "two projects" 0 "$rc"
contains "two projects: the first" "one $CR1: would merge" "$out"
nb="$tmp/nojq"; nojq_bin "$nb"
out="$(PATH="$nb" /bin/bash "$AL" --list 2>&1)"; rc=$?; check "no jq" "$EXIT_USAGE" "$rc"


# ====================================================================================================================
# The merge and what follows it
# ====================================================================================================================
readonly LM="$src/kit/bin/landing/landing-message"
readonly LR="$src/kit/bin/landing/landed-refs"
readonly SLICE_A=8
readonly SLICE_B=9
dev_tip() { git --git-dir="$O" rev-parse "refs/heads/$DEV"; }
# merged_ok: the checks every landing has in common, after a run that merged request 1; sets NEW to the landing's sha.
merged_ok() {
  local label="$1" parents
  eq "$label: the line" "$(basename "$P") $CR1: merged ${NEW:0:SHORT} (item $ITEM)" "$(/usr/bin/grep -m1 ': merged' <<<"$out")"
  eq "$label: one new commit on the dev branch of origin" 1 "$(git --git-dir="$O" rev-list --count "$BEFORE..$DEV")"
  parents="$(git --git-dir="$O" rev-list --parents -n 1 "$NEW" | wc -w | tr -d ' ')"
  eq "$label: the landing has one parent" "$PARENTS_ONE" "$parents"
  ( cd "$P" && "$LM" --check "$NEW" --item "$ITEM" ) >/dev/null 2>&1; check "$label: landing-message --check" 0 $?
  eq "$label: one merge call" 1 "$(merge_calls)"
  /usr/bin/grep -q "^merge	$CR1	--method	squash	--message	" "$FIX/calls.log" || { echo "  $label: the merge call lacks --method squash --message"; fails=$((fails+1)); }
}

# --- a request made another way merges and the steps after it run ---------------------------------------------------------------
mkproj land
# No cleanup has run here and the driver knows no `branch`: this run's merge is the only proof that lets the branch go.
echo "$REMOTE_GONE_NOTE" >"$FIX/merge-note"
BEFORE="$(dev_tip)"
run; check "merge: exit" 0 "$rc"
NEW="$(dev_tip)"
merged_ok "merge"
eq "merge: the log line" merged "$(tail -n 1 "$AGENT_KIT_AUTO_LAND_LOG" | jq -r .result)"
eq "merge: the log has the commit" "$NEW" "$(tail -n 1 "$AGENT_KIT_AUTO_LAND_LOG" | jq -r .commit)"
eq "after: the outcome via" auto-land "$(jq -r 'select(.event == "landed" and .item == "'"$ITEM"'") | .via' "$AGENT_KIT_OUTCOME_LOG")"
eq "after: the outcome commit" "$NEW" "$(jq -r 'select(.event == "landed") | .commit' "$AGENT_KIT_OUTCOME_LOG")"
( cd "$P" && "$LR" "$ITEM" "origin/$DEV" ) >/dev/null 2>&1; check "after: landed-refs finds it" 0 $?
eq "after: the tracker's landed command ran" "moment $ITEM" "$(cat "$tmp/land-moments.log")"
[ ! -e "$W" ] || { echo "  after: the branch's worktree is still there"; fails=$((fails+1)); }
! git -C "$P" show-ref --verify --quiet "refs/heads/$BR" || { echo "  after: the landed branch is still there"; fails=$((fails+1)); }
contains "after: says the deleted branch and the command" "deleted branch $BR ($HEAD_SHA); to bring it back: git branch $BR $HEAD_SHA" "$out"
contains "after: says what the driver's merge deleted" "$REMOTE_GONE_NOTE" "$out"
eq "after: the local dev branch equals the remote" "$NEW" "$(git -C "$P" rev-parse "$DEV")"
contains "cleaned: the line names the removed worktree" "land $CR1: cleaned: $W" "$out"
eq "cleaned: the log has the list" "$W" "$(tail -n 1 "$AGENT_KIT_AUTO_LAND_LOG" | jq -r '.cleaned | join(",")')"
[ ! -s "$P/.git/agent-kit/auto-land-pending.tsv" ] || { echo "  after: a pending row is left"; fails=$((fails+1)); }
# a second run finds nothing to do
run; check "second run: exit" 0 "$rc"; contains "second run: nothing more to merge" "not open" "$out"
eq "second run: still one outcome" 1 "$(wc -l <"$AGENT_KIT_OUTCOME_LOG" | tr -d ' ')"

# --- a request the project's land command already landed stays open: the timer lands, records and announces nothing ----------------
# land_by_hand REPO-REF: one squash commit of the request's head on the local dev branch, as a land command makes.
land_by_hand() {
  new="$(git -C "$P" commit-tree "$HEAD_SHA^{tree}" -p "$(git -C "$P" rev-parse "$DEV")" -m "feat: add thing (#$ITEM)" -m "Refs: #$ITEM")"
  git -C "$P" update-ref "refs/heads/$DEV" "$new"
}
# not_twice LABEL: a normal run and --now leave the request alone.
not_twice() {
  : >"$FIX/calls.log"
  run; check "$1: exit" 0 "$rc"; contains "$1: waits" "waits: already in $DEV (landed another way)" "$out"
  run --now "$CR1"; contains "$1: --now waits too" "already in $DEV" "$out"
  eq "$1: no merge call" 0 "$(merge_calls)"
  eq "$1: no outcome" "" "$(cat "$AGENT_KIT_OUTCOME_LOG" 2>/dev/null)"
  [ ! -e "$tmp/$2-moments.log" ] || { echo "  $1: the landed moment ran"; fails=$((fails+1)); }
  [ ! -s "$P/.git/agent-kit/auto-land-pending.tsv" ] || { echo "  $1: a pending row is left"; fails=$((fails+1)); }
}
mkproj handland; land_by_hand
not_twice "landed here, not pushed" handland
git -C "$P" push -q origin "$DEV"
not_twice "landed and pushed" handland
# a pending row from an earlier run, the request still open and not queued
mkdir -p "$P/.git/agent-kit"
printf '%s\t%s\t%s\t%s\n' "$CR1" "$BR" "$ITEM" 0 >"$P/.git/agent-kit/auto-land-pending.tsv"
not_twice "landed, with a pending row" handland
# the landing was reverted since: the request does not bring it back
new="$(git -C "$P" commit-tree "$DEV~1^{tree}" -p "$(git -C "$P" rev-parse "$DEV")" -m "revert: add thing")"
git -C "$P" update-ref "refs/heads/$DEV" "$new"; git -C "$P" push -q origin "$DEV"
not_twice "landed, then reverted" handland
# the dev branch moved after the landing: merging the head still changes nothing
mkproj movedland; land_by_hand
git -C "$P" checkout -q "$DEV" && git -C "$P" reset -q --hard && echo more >"$P/more.txt" && git -C "$P" add more.txt \
  && git -C "$P" commit -q -m "feat: more" && git -C "$P" push -q origin "$DEV"
not_twice "landed, dev moved on" movedland
# landed by a merge commit: the head is in the dev branch
mkproj ffland; git -C "$P" push -q origin "$HEAD_SHA:refs/heads/$DEV"; not_twice "landed by a fast forward" ffland

# --- the cleanup's other two lists: a recorded process is stopped, a released worktree is removed ---------------------------------------
readonly STARTED="$src/kit/bin/stages/started"
readonly OTHER_ITEM=8
readonly OTHER_BR=feat/8-other
readonly PROC_LABEL=dev-server
readonly SLEEP_SECONDS=300
readonly LATER_DATE="2030-01-01T00:00:00Z"
mkproj procs
sleep "$SLEEP_SECONDS" & sleeper=$!
( cd "$P" && "$STARTED" add --item "$ITEM" --label "$PROC_LABEL" "$sleeper" ) >/dev/null 2>&1; check "stopped: the process is recorded" 0 $?
BEFORE="$(dev_tip)"
run; check "stopped: exit" 0 "$rc"
NEW="$(dev_tip)"
merged_ok "stopped"
contains "stopped: the line lists the process" "procs $CR1: cleaned: $W, stopped $sleeper $PROC_LABEL" "$out"
eq "stopped: the log has the list" "$W,stopped $sleeper $PROC_LABEL" "$(tail -n 1 "$AGENT_KIT_AUTO_LAND_LOG" | jq -r '.cleaned | join(",")')"
kill "$sleeper" 2>/dev/null; wait "$sleeper" 2>/dev/null

# sweep removes a released worktree of another item: its branch landed on main as one squash commit with the item's Refs trailer.
mkproj swept
git -C "$P" worktree add -q -b "$OTHER_BR" "$P.worktrees/swept-other" "$DEV"
echo other >"$P.worktrees/swept-other/other.txt"; git -C "$P.worktrees/swept-other" add other.txt; git -C "$P.worktrees/swept-other" commit -q -m "feat: other"
OTHER_LANDING="$(printf 'feat: other\n\nRefs: %s\n' "$OTHER_ITEM" | GIT_COMMITTER_DATE="$LATER_DATE" GIT_AUTHOR_DATE="$LATER_DATE" \
  git -C "$P" commit-tree "$(git -C "$P.worktrees/swept-other" rev-parse 'HEAD^{tree}')" -p main)"
git -C "$P" update-ref refs/heads/main "$OTHER_LANDING"
# ignored files that exist only in the released worktree do not keep it: they are held, and nothing is said
echo ".env" >>"$P/.git/info/exclude"; echo other-secret >"$P.worktrees/swept-other/.env"
BEFORE="$(dev_tip)"
run; check "swept: exit" 0 "$rc"
NEW="$(dev_tip)"
merged_ok "swept"
contains "swept: the line lists the removed worktree" "swept $CR1: cleaned: $W, removed worktree $P.worktrees/swept-other ($OTHER_BR)" "$out"
eq "swept: the log has the list" "$W,removed worktree $P.worktrees/swept-other ($OTHER_BR)" "$(tail -n 1 "$AGENT_KIT_AUTO_LAND_LOG" | jq -r '.cleaned | join(",")')"
[ ! -e "$P.worktrees/swept-other" ] || { echo "  swept: the other worktree is still there"; fails=$((fails+1)); }
held_has "swept: the released worktree's ignored file is held" "$P.worktrees/swept-other/.env" other-secret
lacks "swept: nothing is said about held files" ".env" "$out"

# --- a workflow request with a passing record merges with --record, its slices get the moment ----------------------------------------
mkproj flow
record workflow; workflow_folder
printf 'Integration branch: %s\nSlices: #%s, %s\n' "$BR" "$SLICE_A" "$SLICE_B" >"$P/private/features/$ITEM-thing/playtest-handoff.md"
printf 'Door: two-way (playtest, 2026-12-01)\n' >"$P/private/features/$ITEM-thing/item.md"
BEFORE="$(dev_tip)"
run; check "workflow merge: exit" 0 "$rc"
NEW="$(dev_tip)"
merged_ok "workflow merge"
eq "workflow merge: moments for the item and its slices" "moment $ITEM
moment $SLICE_A
moment $SLICE_B" "$(cat "$tmp/flow-moments.log")"
[ -d "$P/private/features/$ITEM-thing" ] || { echo "  workflow merge: the handoff folder went"; fails=$((fails+1)); }
[ ! -e "$P/.git/agent-kit/requests/$BR.json" ] || { echo "  workflow merge: the request record stays"; fails=$((fails+1)); }

# --- a workflow request with no playtest.md is never merged ---------------------------------------------------------------------
mkproj noproof
record workflow
run; check "workflow, no proof: exit" 0 "$rc"; contains "workflow, no proof" "waits:" "$out"
eq "workflow, no proof: no merge call" 0 "$(merge_calls)"
workflow_folder notready; run; contains "workflow, not ready" "waits: playtest verdict" "$out"
eq "workflow, not ready: no merge call" 0 "$(merge_calls)"

# --- red check and open question never merge, with --now too -----------------------------------------------------------------------
mkproj red
snap 1 '.checks[0].bucket = "fail"'
run --now "$CR1"; check "red check, --now" 0 "$rc"; contains "red check, --now" "waits: red check" "$out"
run; contains "red check" "waits: red check" "$out"
eq "red check: no merge call" 0 "$(merge_calls)"

# --- wait-for-owner waits, and --now merges it --------------------------------------------------------------------------------------
mkproj owner
snap 1 '.labels = ["wait-for-owner"]'
BEFORE="$(dev_tip)"
run; contains "wait-for-owner" "waits: label wait-for-owner" "$out"; eq "wait-for-owner: no merge call" 0 "$(merge_calls)"
run --now "$CR1"; check "wait-for-owner with --now: exit" 0 "$rc"
NEW="$(dev_tip)"
merged_ok "wait-for-owner with --now"

# --- the host refuses: the row goes, exit 1, the next project is still handled -----------------------------------------------------------
mkproj bad
echo fail >"$FIX/merge-mode"; P_BAD="$P"
mkproj good; P_GOOD="$P"; BEFORE="$(dev_tip)"
printf '%s\n%s\n' "$P_BAD" "$P_GOOD" >"$AGENT_KIT_AUTO_LAND_PROJECTS"
out="$("$AL" 2>&1)"; rc=$?; check "one project fails" "$EXIT_FAILED" "$rc"
contains "the failing project" "bad $CR1: failed: host refused: boom" "$out"
contains "the other project is handled" "good $CR1: merged" "$out"
[ ! -s "$P_BAD/.git/agent-kit/auto-land-pending.tsv" ] || { echo "  failed merge: a pending row is left"; fails=$((fails+1)); }
eq "failed merge: the other project merged" 1 "$(git --git-dir="$O" rev-list --count "$BEFORE..$DEV")"

# --- the host merged or queued the request, and the command failed after that: the host's word counts ------------------------------------
mkproj latefail
echo merged-fail >"$FIX/merge-mode"; BEFORE="$(dev_tip)"
run; check "merged, then failed: exit" 0 "$rc"; NEW="$(dev_tip)"
merged_ok "merged, then failed"
[ ! -s "$P/.git/agent-kit/auto-land-pending.tsv" ] || { echo "  merged, then failed: a pending row is left"; fails=$((fails+1)); }
# Nor can the host be asked again: the run reports it, and the next one finishes the request.
mkproj latedown
echo merged-down >"$FIX/merge-mode"; BEFORE="$(dev_tip)"
run; check "merged, host down: exit" "$EXIT_FAILED" "$rc"
eq "merged, host down: the row stays" 1 "$(wc -l <"$P/.git/agent-kit/auto-land-pending.tsv" | tr -d ' ')"
rm "$FIX/down"; NEW="$(dev_tip)"
run; check "merged, host back: exit" 0 "$rc"; merged_ok "merged, host back"
mkproj latequeue
echo queued-fail >"$FIX/merge-mode"
run; check "queued, then failed: exit" 0 "$rc"; eq "queued, then failed: the line" "latequeue $CR1: queued" "$out"
eq "queued, then failed: the row stays" 1 "$(wc -l <"$P/.git/agent-kit/auto-land-pending.tsv" | tr -d ' ')"

# --- queued, then merged by the host: the steps after a merge run once --------------------------------------------------------------------
mkproj queue
echo queued >"$FIX/merge-mode"
run; check "queued: exit" 0 "$rc"; eq "queued: the line" "queue $CR1: queued" "$out"
eq "queued: the row stays" 1 "$(wc -l <"$P/.git/agent-kit/auto-land-pending.tsv" | tr -d ' ')"
eq "queued: one merge call" 1 "$(merge_calls)"
snap 1 '.queued = true'
run; contains "queued: the next run keeps the row" "queue $CR1: queued" "$out"
eq "queued: still one merge call" 1 "$(merge_calls)"
eq "queued: the row stays again" 1 "$(wc -l <"$P/.git/agent-kit/auto-land-pending.tsv" | tr -d ' ')"
msg="$(cd "$P" && "$LM" "$CR1" --item "$ITEM" --body-only)"
echo merged >"$FIX/merge-mode"
( cd "$P" && bash "$tmp/driver.sh" merge "$CR1" --message "$msg" ) >/dev/null   # the host merges it
NEW="$(dev_tip)"
run; check "host merged: exit" 0 "$rc"; contains "host merged: the line" "queue $CR1: merged ${NEW:0:SHORT} (item $ITEM)" "$out"
eq "host merged: the outcome, once" 1 "$(wc -l <"$AGENT_KIT_OUTCOME_LOG" | tr -d ' ')"
eq "host merged: the moment, once" 1 "$(wc -l <"$tmp/queue-moments.log" | tr -d ' ')"
[ ! -s "$P/.git/agent-kit/auto-land-pending.tsv" ] || { echo "  host merged: a pending row is left"; fails=$((fails+1)); }
[ ! -e "$W" ] || { echo "  host merged: the worktree is still there"; fails=$((fails+1)); }
run; eq "host merged: the outcome stays once" 1 "$(wc -l <"$AGENT_KIT_OUTCOME_LOG" | tr -d ' ')"
# a pending request that was closed drops its row
mkproj closed
echo queued >"$FIX/merge-mode"; run >/dev/null
snap 1 '.state = "closed"'
run; contains "pending, closed" "closed" "$out"
[ ! -s "$P/.git/agent-kit/auto-land-pending.tsv" ] || { echo "  closed: a pending row is left"; fails=$((fails+1)); }
# a pending request that is open and not queued is decided again
mkproj reopen
echo queued >"$FIX/merge-mode"; run >/dev/null
echo merged >"$FIX/merge-mode"; snap 1
BEFORE="$(dev_tip)"; run; NEW="$(dev_tip)"
eq "pending, open, not queued: decided again and merged" 1 "$(git --git-dir="$O" rev-list --count "$BEFORE..$DEV")"

# The branch's own worktree holds an ignored file that exists only there: it is held, the worktree goes, and no line asks for anything.
mkproj heldenv
echo ".env" >>"$P/.git/info/exclude"; echo branch-secret >"$W/.env"
BEFORE="$(dev_tip)"
run; check "held: exit" 0 "$rc"; NEW="$(dev_tip)"
merged_ok "held"
contains "held: the line lists the removed worktree" "heldenv $CR1: cleaned: $W" "$out"
[ ! -e "$W" ] || { echo "  held: the branch's worktree is still there"; fails=$((fails+1)); }
held_has "held: the ignored file is held, with its path" "$W/.env" branch-secret
eq "held: nothing is left over" 0 "$(tail -n 1 "$AGENT_KIT_AUTO_LAND_LOG" | jq '.left | length')"
lacks "held: nothing is said about held files" ".env" "$out"

# --- a session waits in the branch's worktree: it stays, without a word ----------------------------------------------------------------
mkproj waiting
( cd "$W" && exec sleep "$SLEEP_SECONDS" ) & sleeper=$!
deadline=$((SECONDS + READY_SECONDS))
until lsof -a -p "$sleeper" -d cwd -Fn 2>/dev/null | grep -qF "$W"; do
  [ "$SECONDS" -lt "$deadline" ] || { echo "  waiting: lsof showed no process in $W within ${READY_SECONDS}s; is lsof installed?"; fails=$((fails+1)); break; }
  sleep "$POLL"
done
BEFORE="$(dev_tip)"
run; check "waiting: exit" 0 "$rc"; NEW="$(dev_tip)"
merged_ok "waiting"; [ -d "$W" ] || { echo "  waiting: the worktree a process uses was removed"; fails=$((fails+1)); }
eq "waiting: nothing is said about it" 0 "$(tail -n 1 "$AGENT_KIT_AUTO_LAND_LOG" | jq '.left | length')"
kill "$sleeper" 2>/dev/null; wait "$sleeper" 2>/dev/null

# --- a worktree with uncommitted files stays; a local dev branch that diverged stays ------------------------------------------------------
mkproj keep
echo wip >"$W/wip.txt"
git -C "$P" commit -q --allow-empty -m "chore: local only"; LOCAL="$(git -C "$P" rev-parse "$DEV")"
BEFORE="$(dev_tip)"
run; check "kept: exit" 0 "$rc"; NEW="$(dev_tip)"
contains "kept: merged" "merged ${NEW:0:SHORT}" "$out"
[ -d "$W" ] || { echo "  kept: the worktree with uncommitted files was removed"; fails=$((fails+1)); }
contains "kept: says why" "uncommitted" "$out"
contains "kept: cleaned says nothing" "keep $CR1: cleaned: nothing" "$out"
eq "kept: the log's cleaned list is empty" 0 "$(tail -n 1 "$AGENT_KIT_AUTO_LAND_LOG" | jq '.cleaned | length')"
eq "kept: the local dev branch stays as it is" "$LOCAL" "$(git -C "$P" rev-parse "$DEV")"
contains "kept: says the dev branch stays" "stays as it is" "$out"
eq "kept: the outcome is written all the same" 1 "$(wc -l <"$AGENT_KIT_OUTCOME_LOG" | tr -d ' ')"
jq -e '.left | length > 0' <(tail -n 1 "$AGENT_KIT_AUTO_LAND_LOG") >/dev/null || { echo "  kept: the log entry has no left"; fails=$((fails+1)); }

# --- a tracker line that needs a person goes to left --------------------------------------------------------------------------------------
mkproj ask '.tracker.moments.landed = "owner: move the card"'
run; check "owner line: exit" 0 "$rc"
contains "owner line: printed" "owner: move the card" "$out"
contains "owner line: in the log" "owner: move the card" "$(tail -n 1 "$AGENT_KIT_AUTO_LAND_LOG")"

# --- a tracker command that fails: every line of its message is kept, since one names the file a failed write is saved in ----------------------
mkproj trackerfail '.tracker.moments.landed = "echo first line >&2; echo saved in /x/failed/1 >&2; exit 1"'
run
contains "tracker failure: printed" "saved in /x/failed/1" "$out"
contains "tracker failure: in the log" "saved in /x/failed/1" "$(tail -n 1 "$AGENT_KIT_AUTO_LAND_LOG")"

# --- only the dev branch: a request into another base never merges, on every path ---------------------------------------------------------------
readonly BASE_PROD=main
mkproj base
snap 1 ".base = \"$BASE_PROD\""
run --now "$CR1"; check "--now into another base: exit" 0 "$rc"
contains "--now into another base" "waits: the request goes into $BASE_PROD, not the dev branch $DEV" "$out"
eq "--now into another base: no merge call" 0 "$(merge_calls)"
/usr/bin/grep -q '^merge' "$FIX/calls.log" && { echo "  --now into another base: the driver's log has a merge"; fails=$((fails+1)); }
run; contains "a listed request into another base" "waits: the request goes into $BASE_PROD, not the dev branch $DEV" "$out"
eq "a listed request into another base: no merge call" 0 "$(merge_calls)"
snap 1 'del(.base)'
run --now "$CR1"; contains "no base waits" "waits: the request goes into" "$out"; eq "no base: no merge call" 0 "$(merge_calls)"
snap 1 '.base = ""'
run; contains "an empty base waits" "waits: the request goes into" "$out"; eq "an empty base: no merge call" 0 "$(merge_calls)"
# a pending row whose snapshot has another base runs no step after a merge
mkproj basepend
echo queued >"$FIX/merge-mode"; run >/dev/null
snap 1 ".state = \"merged\" | .base = \"$BASE_PROD\""
run; check "pending row, another base: exit" 0 "$rc"
contains "pending row, another base" "the request goes into $BASE_PROD" "$out"
[ ! -s "$AGENT_KIT_OUTCOME_LOG" ] || { echo "  pending row, another base: an outcome was written"; fails=$((fails+1)); }
[ ! -e "$tmp/basepend-moments.log" ] || { echo "  pending row, another base: the tracker ran"; fails=$((fails+1)); }
[ -d "$W" ] || { echo "  pending row, another base: the worktree went"; fails=$((fails+1)); }

# --- a warning on stderr of a driver call that works changes nothing -------------------------------------------------------------------------------
mkproj noise
touch "$FIX/warn"; BEFORE="$(dev_tip)"
run; check "stderr noise: exit" 0 "$rc"; NEW="$(dev_tip)"
merged_ok "stderr noise"
mkproj noisequeue
echo queued >"$FIX/merge-mode"; run >/dev/null
msg="$(cd "$P" && "$LM" "$CR1" --item "$ITEM" --body-only)"
echo merged >"$FIX/merge-mode"; touch "$FIX/warn"
( cd "$P" && bash "$tmp/driver.sh" merge "$CR1" --message "$msg" ) >/dev/null 2>&1   # the host merges it
NEW="$(dev_tip)"
run; check "stderr noise, host merged: exit" 0 "$rc"; contains "stderr noise, host merged: the line" "noisequeue $CR1: merged ${NEW:0:SHORT} (item $ITEM)" "$out"
eq "stderr noise, host merged: the outcome" 1 "$(wc -l <"$AGENT_KIT_OUTCOME_LOG" | tr -d ' ')"
[ ! -s "$P/.git/agent-kit/auto-land-pending.tsv" ] || { echo "  stderr noise, host merged: a pending row is left"; fails=$((fails+1)); }
# a snapshot that fails, or says nothing known, keeps the pending row
mkproj unread
echo queued >"$FIX/merge-mode"; run >/dev/null
mv "$FIX/snap-1.json" "$FIX/snap-1.keep"
run; check "unreadable pending request: exit" 0 "$rc"; contains "unreadable pending request" "cannot read the pending request $CR1" "$out"
eq "unreadable pending request: the row stays" 1 "$(wc -l <"$P/.git/agent-kit/auto-land-pending.tsv" | tr -d ' ')"
echo 'not json' >"$FIX/snap-1.json"
run; check "garbled pending request: exit" 0 "$rc"
eq "garbled pending request: the row stays" 1 "$(wc -l <"$P/.git/agent-kit/auto-land-pending.tsv" | tr -d ' ')"
mv "$FIX/snap-1.keep" "$FIX/snap-1.json"

# --- one run at a time -----------------------------------------------------------------------------------------------------------------------
mkproj lock
lockf="$AGENT_KIT_AUTO_LAND_LOCK_DIR/lock"
/usr/bin/perl "$src/kit/bin/checks/check-lock.pl" "$lockf" "$LOCK_WAIT" 1 "$tmp/lock-status" -- sleep "$HOLD_SECONDS" &
holder=$!
for ((i = 0; i < LOCK_POLLS; i++)); do [ -s "$lockf" ] && break; sleep 1; done
export AGENT_KIT_AUTO_LAND_LOCK_WAIT=0
dry; check "lock held, dry run: exit" 0 "$rc"; eq "lock held, dry run: the line" "auto-land: another run holds the lock" "$out"
run; check "lock held: exit" 0 "$rc"; eq "lock held: the line" "auto-land: another run holds the lock" "$out"
[ ! -e "$FIX/calls.log" ] || { echo "  lock held: a driver was called"; fails=$((fails+1)); }
out="$(cd "$P" && AGENT_KIT_CHECK_LOCK=off "$AL" 2>&1)"; rc=$?
check "lock held, caller's lock switch off: exit" 0 "$rc"; eq "lock held, caller's lock switch off: the line" "auto-land: another run holds the lock" "$out"
[ ! -e "$FIX/calls.log" ] || { echo "  lock held, caller's lock switch off: a driver was called"; fails=$((fails+1)); }
unset AGENT_KIT_AUTO_LAND_LOCK_WAIT
# a dry run gives up at once, also with the default wait; a run that merges waits for a lock that is let go soon
SECONDS=0; dry; eq "lock held, dry run by default: the line" "auto-land: another run holds the lock" "$out"
[ "$SECONDS" -lt "$LOCK_POLLS" ] || { echo "  lock held: a dry run waited ${SECONDS}s"; fails=$((fails+1)); }
kill "$holder"; wait "$holder" 2>/dev/null
dry; contains "lock free again" "would merge" "$out"
rm -f "$lockf"
/usr/bin/perl "$src/kit/bin/checks/check-lock.pl" "$lockf" "$LOCK_WAIT" 1 "$tmp/lock-status" -- sleep "$HOLD_SHORT_SECONDS" &
holder=$!
for ((i = 0; i < LOCK_POLLS; i++)); do [ -s "$lockf" ] && break; sleep 1; done
run; check "lock let go soon: exit" 0 "$rc"; contains "lock let go soon: the run went on" ": merged " "$out"
wait "$holder" 2>/dev/null
out="$(cd "$P" && AGENT_KIT_AUTO_LAND_LOCK_WAIT=soon "$AL" 2>&1)"; rc=$?
check "a lock wait that is no number: exit" "$EXIT_USAGE" "$rc"; contains "a lock wait that is no number: the line" "AGENT_KIT_AUTO_LAND_LOCK_WAIT" "$out"


# --- the run inside the lock gets the caller's check-lock settings back -----------------------------------------------------------------
readonly V_POLL=2 V_POLL_B=3 V_POLL_C=4 V_TIMEOUT=45 V_TIMEOUT_B=9
LOCK_VARS=(AGENT_KIT_CHECK_LOCK AGENT_KIT_CHECK_LOCK_DIR AGENT_KIT_CHECK_LOCK_TIMEOUT AGENT_KIT_CHECK_LOCK_POLL)
SPACED="a b 'c\"d"
# envcase NAME VAR=VAL... : a dry run with exactly those of the four variables set; the driver saw the same four, set or unset.
envcase() {
  local name="$1" expected="" v w val found; shift
  local unsets=(); for v in "${LOCK_VARS[@]}"; do unsets+=(-u "$v"); done
  for v in "${LOCK_VARS[@]}"; do
    found=0
    for w in "$@"; do [ "${w%%=*}" = "$v" ] && { found=1; val="${w#*=}"; }; done
    if [ "$found" = 1 ]; then expected="$expected$v=<$val>"$'\n'; else expected="$expected$v unset"$'\n'; fi
  done
  rm -f "$FIX/calls.log" "$FIX/env.out"
  out="$(cd "$P" && env "${unsets[@]}" "$@" "$AL" --dry-run 2>&1)"; rc=$?
  check "$name: exit" 0 "$rc"; contains "$name: the project was read" "would merge" "$out"
  /usr/bin/grep -q '^info' "$FIX/calls.log" 2>/dev/null || { echo "  $name: the driver was not asked for info"; fails=$((fails+1)); }
  eq "$name: the inner run's values" "${expected%$'\n'}" "$(cat "$FIX/env.out" 2>/dev/null)"
}
mkproj envs
envcase "caller: none set"
envcase "caller: poll set" AGENT_KIT_CHECK_LOCK_POLL=$V_POLL
envcase "caller: lock off" AGENT_KIT_CHECK_LOCK=off
envcase "caller: dir set" "AGENT_KIT_CHECK_LOCK_DIR=$tmp/some dir"
envcase "caller: timeout set" AGENT_KIT_CHECK_LOCK_TIMEOUT=$V_TIMEOUT
envcase "caller: empty value set" AGENT_KIT_CHECK_LOCK_POLL=
envcase "caller: set then unset mix" AGENT_KIT_CHECK_LOCK=off AGENT_KIT_CHECK_LOCK_TIMEOUT=$V_TIMEOUT
envcase "caller: unset between set" AGENT_KIT_CHECK_LOCK_DIR="$tmp/d" AGENT_KIT_CHECK_LOCK_POLL=$V_POLL_B
envcase "caller: space and quotes" "AGENT_KIT_CHECK_LOCK_DIR=$SPACED" "AGENT_KIT_CHECK_LOCK_POLL=$SPACED"
envcase "caller: all four" AGENT_KIT_CHECK_LOCK=off AGENT_KIT_CHECK_LOCK_DIR="$tmp/d" AGENT_KIT_CHECK_LOCK_TIMEOUT=$V_TIMEOUT_B AGENT_KIT_CHECK_LOCK_POLL=$V_POLL_C

# --- production is never touched: a dev branch that is the production branch skips the project ----------------------------------------
readonly PROD_MAIN=main
readonly SKIP_SAME="skipped: the dev branch $PROD_MAIN is the production branch"
# same_branch NAME FILTER: an adapter whose dev branch is main (FILTER sets prod to main or drops it), a ready request into main.
same_branch() {
  mkproj "$1" "$2"; snap 1 ".base = \"$PROD_MAIN\""
  local a
  for a in "" "--dry-run" "--now $CR1" "--dry-run --now $CR1" "--project $P"; do
    rm -f "$FIX/calls.log"
    # shellcheck disable=SC2086
    run $a
    check "$1 [$a]: exit" 0 "$rc"
    contains "$1 [$a]: skipped" "$SKIP_SAME" "$out"
    case "$out" in *"would merge"* | *"merged "*) echo "  $1 [$a]: the output says merge: $out"; fails=$((fails+1)) ;; esac
    eq "$1 [$a]: the driver's log is empty" "" "$(cat "$FIX/calls.log" 2>/dev/null)"
  done
}
same_branch same-prod '.environments.dev.branch = "main" | .environments.prod.branch = "main"'
same_branch same-default '.environments.dev.branch = "main" | del(.environments.prod)'
# a pending row of such a project stays
mkproj same-pending '.environments.dev.branch = "main" | del(.environments.prod)'; snap 1 '.base = "main"'
mkdir -p "$P/.git/agent-kit"
printf '%s\t%s\t%s\t%s\n' "$CR1" "$BR" "$ITEM" workflow >"$P/.git/agent-kit/auto-land-pending.tsv"
run; contains "same branch: pending project skipped" "$SKIP_SAME" "$out"
eq "same branch: the pending row stays" 1 "$(wc -l <"$P/.git/agent-kit/auto-land-pending.tsv" | tr -d ' ')"
eq "same branch: the driver's log is empty (pending)" "" "$(cat "$FIX/calls.log" 2>/dev/null)"
# dev develop and no environments.prod: merges as before
mkproj dev-default 'del(.environments.prod)'; run --dry-run
check "dev develop, default prod: exit" 0 "$rc"; contains "dev develop, default prod: would merge" "would merge" "$out"

# --- --help prints the header comment and nothing else ----------------------------------------------------------------------------
help_out="$("$AL" --help 2>&1)"; check "--help: exit" 0 $?
/usr/bin/grep -Eq '^(set |here=|source |readonly )' <<<"$help_out" && { echo "  --help prints code"; fails=$((fails+1)); }
eq "--help: the last line is the header's last line" "$(sed -n '/^set -uo pipefail/{x;p;q;};h' "$AL" | sed 's/^# \{0,1\}//')" "$(tail -n 1 <<<"$help_out")"


# ====================================================================================================================
# A request that is stuck notifies once
# ====================================================================================================================
# A request that needs someone to act and stays so on one head, in 3 runs in a row and for max(after_minutes, 30) minutes since
# the first, shows one notification (the fake osascript on PATH logs it). The runs move the clock with AGENT_KIT_AUTO_LAND_NOW.
readonly CR2=https://host.test/cr/2
readonly SEEDED_ARGS=2
readonly RUNS_TWO=2 NOTICES_TWO=2 NOTICES_THREE=3 REQUEST_SECOND=2
readonly OTHER_ITEM_BR=feat/8-other
readonly OTHER_TITLE="feat: add thing (#8)"
readonly M0=0
readonly M1=1
readonly M2=2
readonly M10=10
readonly M20=20
readonly M25=25
readonly M29=29
readonly M30=30
readonly M60=60
readonly M100=100
readonly M110=110
readonly M120=120
readonly M150=150
readonly M160=160
readonly M200=200
readonly M201=201
readonly M260=260
readonly M300=300
readonly M310=310
readonly M360=360
readonly AFTER_FLOOR_LOW=10
readonly OTHER_HEAD=0123456789abcdef0123456789abcdef01234567
readonly LONG_NAME_LEN=300
readonly CUT_TEXT=200
readonly NOTIFY_LIMIT=1
readonly ISO_FORMAT_SECONDS=60
readonly STUCK_FIELD_LINK=1
readonly STUCK_FIELD_HEAD=2
readonly STUCK_FIELD_FIRST=3
readonly STUCK_FIELD_RUNS=4
export AGENT_KIT_NOTIFY_SECONDS="$NOTIFY_LIMIT"

# run_at MINUTES [ARGS...]: auto-land with the clock MINUTES after the base time; stdin carries a marker the notice must not see.
run_at() { local m="$1"; shift; AGENT_KIT_AUTO_LAND_NOW=$((NOW_BASE + m * SECONDS_PER_MINUTE)) run "$@" <<<"stdin-marker"; }
# runs_at MINUTES...: one normal run at each.
runs_at() { local m; for m in "$@"; do run_at "$m"; done; }
osa_reset() { rm -f "$OSA_LOG"; echo ok >"$OSA_MODE"; }
osa_count() { if [ -e "$OSA_LOG" ]; then /usr/bin/grep -c '^--call$' "$OSA_LOG"; else echo 0; fi; true; }
stuck_file() { echo "$P/.git/agent-kit/auto-land-stuck.tsv"; }
# stuck_field N: that field of the row of request 1 in the state file (empty when there is none).
stuck_field() { awk -F'\t' -v l="$CR1" -v n="$1" '$1 == l { print $n; exit }' "$(stuck_file)" 2>/dev/null; true; }
project_name() { basename "$P"; }
# notice_title: the title the notice for request 1 must have: it names the last part of the link.
notice_title() { echo "$(project_name): request ${CR1##*/} does not merge"; }
# in_log LINE: the logged notice has exactly this argument line.
in_log() { /usr/bin/grep -qxF -- "$1" "$OSA_LOG" 2>/dev/null; }
# stuck_case NAME [ADAPTER-FILTER] [SNAP-FILTER]: a fresh project with a clean log; the snapshot filter applies to request 1.
stuck_case() { mkproj "$1" "${2:-.}"; snap 1 "${3:-.}"; osa_reset; }
# seed_stuck [LINK]: the state file as two runs left it, the first one an hour ago: link, head, first epoch, runs, not notified.
# One run at M60 after it is the third run past the minutes. Cases that test the counting do real runs instead.
seed_stuck() {
  mkdir -p "$P/.git/agent-kit"
  printf '%s\t%s\t%s\t%s\t%s\n' "${1:-$CR1}" "$HEAD_SHA" "$NOW_BASE" "$RUNS_TWO" 0 >"$(stuck_file)"
}
# seeded_run LABEL EXPECTED [ARGS...]: seed, one run at M60, EXPECTED (1 or 0) notices; a silent case prints no notice line either.
seeded_run() {
  local label="$1" want="$2"; shift "$SEEDED_ARGS"
  osa_reset; seed_stuck; run_at "$M60" "$@"
  eq "$label: notices after the seeded run" "$want" "$(osa_count)"
  if [ "$want" = 0 ]; then lacks "$label: no notice line" "notified:" "$out"; fi
}
# series LABEL EXPECTED SNAP-FILTER [ADAPTER-FILTER]: a project shared by the cases of one adapter filter; the state file is seeded
# with two runs, then one run decides.
SERIES_KEY=""; SERIES_P=""; SERIES_O=""; SERIES_FIX=""; SERIES_W=""; SERIES_HEAD=""
series() {
  local key="${4:-.}"
  if [ "$SERIES_KEY" = "$key" ]; then
    P="$SERIES_P"; O="$SERIES_O"; FIX="$SERIES_FIX"; W="$SERIES_W"; HEAD_SHA="$SERIES_HEAD"
    printf '%s\n' "$P" >"$AGENT_KIT_AUTO_LAND_PROJECTS"
  else
    mkproj "series-shared-${#SERIES_KEY}-$$" "$key"
    SERIES_KEY="$key"; SERIES_P="$P"; SERIES_O="$O"; SERIES_FIX="$FIX"; SERIES_W="$W"; SERIES_HEAD="$HEAD_SHA"
  fi
  snap 1 "$3"
  seeded_run "$1" "$2"; check "$1: exit" 0 "$rc"
}

# --- once, after 3 runs and the minutes; not again -----------------------------------------------------------------------------------
stuck_case once '.' '.checks[0].bucket = "fail"'
run_at "$M0"; contains "once: the first run says waits" "$(project_name) $CR1: waits: red check ci" "$out"
eq "once: the state row after one run, link" "$CR1" "$(stuck_field "$STUCK_FIELD_LINK")"
eq "once: the state row, head" "$HEAD_SHA" "$(stuck_field "$STUCK_FIELD_HEAD")"
eq "once: the state row, first epoch" "$NOW_BASE" "$(stuck_field "$STUCK_FIELD_FIRST")"
eq "once: the state row, runs" 1 "$(stuck_field "$STUCK_FIELD_RUNS")"
run_at "$M10"; eq "once: the state row after two runs" $RUNS_TWO "$(stuck_field "$STUCK_FIELD_RUNS")"
eq "once: nothing after two runs" 0 "$(osa_count)"
run_at "$M60"; check "once: third run, exit" 0 "$rc"
eq "once: one notice after three runs and the minutes" 1 "$(osa_count)"
contains "once: the third run says waits" "$(project_name) $CR1: waits: red check ci" "$out"
contains "once: the third run says it notified" "$(project_name) $CR1: notified: red check ci" "$out"
in_log "$(notice_title)" || { echo "  once: the notice lacks the title '$(notice_title)'"; fails=$((fails+1)); }
in_log "red check ci" || { echo "  once: the notice lacks the reason as its own argument"; fails=$((fails+1)); }
/usr/bin/grep -q '^on run argv' "$OSA_LOG" 2>/dev/null || { echo "  once: the script has no 'on run argv'"; fails=$((fails+1)); }
/usr/bin/grep -q 'display notification' "$OSA_LOG" 2>/dev/null || { echo "  once: the script has no 'display notification'"; fails=$((fails+1)); }
/usr/bin/grep -qxF -- 'stdin=[]' "$OSA_LOG" 2>/dev/null || { echo "  once: osascript saw something on stdin"; fails=$((fails+1)); }
/usr/bin/grep -q 'stdin-marker' "$OSA_LOG" 2>/dev/null && { echo "  once: osascript got the caller's stdin"; fails=$((fails+1)); }
run_at "$M120"; eq "once: not again on the next run" 1 "$(osa_count)"
lacks "once: the next run does not say it notified" "notified:" "$out"
runs_at "$M160" "$M200"; eq "once: not again later" 1 "$(osa_count)"
# a later reason does not notify again for the same head
snap 1 '.merge = "dirty"'; runs_at "$M200" "$M201" "$M260"
eq "once: another reason on the same head: still one notice" 1 "$(osa_count)"
# a silent run in between and three more stuck runs: still one notice for that head
snap 1 '.checks[0].bucket = "pending"'; run_at "$M300"
snap 1 '.checks[0].bucket = "fail"'; runs_at "$M310" "$M360" "$((M360 + M60))"
eq "once: a silent run in between never allows a second notice for that head" 1 "$(osa_count)"

# --- 3 runs but too early; a long gap but only 2 runs ---------------------------------------------------------------------------------
stuck_case early '.' '.checks[0].bucket = "fail"'
runs_at "$M0" "$M1" "$M2"; eq "three runs, too early: no notice" 0 "$(osa_count)"
runs_at "$M29"; eq "just under the hour: no notice" 0 "$(osa_count)"
stuck_case twoonly '.' '.checks[0].bucket = "fail"'
runs_at "$M0" "$M120"; eq "a long gap but two runs: no notice" 0 "$(osa_count)"
run_at "$M201"; eq "the third run after the gap: one notice" 1 "$(osa_count)"

# --- after_minutes longer than 30 counts; shorter than 30 is lifted to 30 ---------------------------------------------------------------
stuck_case longafter ".auto_merge.after_minutes = $AFTER_LONG" '.checks[0].bucket = "fail"'
runs_at "$M0" "$M10" "$M100"; eq "after_minutes 120: 100 minutes is too early" 0 "$(osa_count)"
run_at "$M120"; eq "after_minutes 120: 120 minutes notifies" 1 "$(osa_count)"
stuck_case shortafter ".auto_merge.after_minutes = $AFTER_FLOOR_LOW" '.checks[0].bucket = "fail"'
runs_at "$M0" "$M10" "$M29"; eq "after_minutes 10: 29 minutes is too early" 0 "$(osa_count)"
run_at "$M30"; eq "after_minutes 10: 30 minutes notifies" 1 "$(osa_count)"

# --- a new head starts again ------------------------------------------------------------------------------------------------------------
stuck_case newhead '.' '.checks[0].bucket = "fail"'
runs_at "$M0" "$M10" "$M60"; eq "new head: the first head notified" 1 "$(osa_count)"
snap 1 ".checks[0].bucket = \"fail\" | .head = \"$OTHER_HEAD\""
runs_at "$M100" "$M110"; eq "new head: two runs on the new head: nothing new" 1 "$(osa_count)"
eq "new head: the row counts from the new head" "$OTHER_HEAD" "$(stuck_field "$STUCK_FIELD_HEAD")"
runs_at "$M150"; eq "new head: the hour from its first run is not over" 1 "$(osa_count)"
runs_at "$M200"; eq "new head: notifies again after 3 runs and the minutes" $NOTICES_TWO "$(osa_count)"

# --- a silent decision in between starts the count again -------------------------------------------------------------------------------
stuck_case restart '.' '.checks[0].bucket = "fail"'
runs_at "$M0" "$M10"
snap 1 '.checks[0].bucket = "pending"'; run_at "$M20"
snap 1 '.checks[0].bucket = "fail"'; runs_at "$M100" "$M110" "$M120"
eq "restart: three runs since the silent one, too early" 0 "$(osa_count)"
run_at "$M160"; eq "restart: the minutes count from the first run after it" 1 "$(osa_count)"

# --- silent reasons: never stuck, however long ---------------------------------------------------------------------------------------------
series "draft" 0 '.draft = true'
series "label wait-for-owner" 0 '.labels = ["wait-for-owner"]'
series "pending check" 0 '.checks[0].bucket = "pending"'
series "the host's queue" 0 '.queued = true'
series "not open" 0 '.state = "closed"'
series "another base" 0 '.base = "main"'
series "merge state draft" 0 '.merge = "draft"'
series "unknown with a pending check" 0 '.merge = "unknown" | .checks[0].bucket = "pending"'
series "blocked with a pending check" 0 '.merge = "blocked" | .checks[0].bucket = "pending"'
series "behind with a pending check" 0 '.merge = "behind" | .checks[0].bucket = "pending"'
series "unstable with a pending check" 0 '.merge = "unstable" | .checks[0].bucket = "pending"'
# a conflict is stuck even with a pending check
series "conflict with a pending check" 1 '.merge = "dirty" | .checks[0].bucket = "pending"'
# already in the dev branch
stuck_case landedhere
land_by_hand
runs_at "$M0" "$M10" "$M60" "$M120"; eq "already in the dev branch: no notice" 0 "$(osa_count)"
# quiet time: a person keeps commenting, so each run finds the quiet time not over
stuck_case quiet
for m in "$M0" "$M10" "$M60" "$M120"; do
  at="$(jq -nr --argjson e "$((NOW_BASE + m * SECONDS_PER_MINUTE - ISO_FORMAT_SECONDS))" '$e | todate')"
  snap 1 ".talk = [{kind: \"comment\", who: \"a\", bot: false, at: \"$at\", url: \"u\", body: \"hm\", thread: null}]"
  run_at "$m"; contains "quiet time: run at $m" "waits: quiet time not over" "$out"
done
eq "quiet time: no notice" 0 "$(osa_count)"

# --- every other reason counts ---------------------------------------------------------------------------------------------------------------
series "conflict" 1 '.merge = "dirty"'
series "red check" 1 '.checks[0].bucket = "fail"'
series "changes requested" 1 '.decision = "changes_requested"'
series "merge state blocked" 1 '.merge = "blocked"'
series "merge state behind" 1 '.merge = "behind"'
series "merge state unstable" 1 '.merge = "unstable"'
series "merge state unknown" 1 '.merge = "unknown"'
series "no recorded pass" 1 '.checks = []'
record_for "$BR_NOID" "$CR1"
series "no item id" 1 ".branch = \"$BR_NOID\""
series "a title that is no Conventional Commits header" 1 '.title = "Add thing"'
series "a title without the task id" 1 '.title = "feat: add thing"'
# a playtest verdict that refuses
stuck_case verdict
record workflow; workflow_folder notready
seeded_run "playtest verdict" 1; contains "playtest verdict: the reason" "waits: playtest verdict" "$out"
eq "playtest verdict: one notice" 1 "$(osa_count)"
# an owner check to do first
stuck_case ownercheck
record workflow; workflow_folder
printf '# Playtest\n\n## Only you can check\n\n- Log in with the real account | secret | tried a test account | enter the code from your phone\n\nHead: %s\nVerdict: ready\n' "$HEAD_SHA" >"$P/private/features/$ITEM-thing/playtest.md"
seeded_run "owner check" 1; contains "owner check: the reason" "waits: the owner has a check to do first" "$out"
eq "owner check: one notice" 1 "$(osa_count)"
# an open question of the session
stuck_case question
record other "$SESSION"
session "$(human 'go on' $T_OWNER_EARLY)" "$(ask)"
seeded_run "open question" 1; contains "open question: the reason" "waits: the session asks the owner a question" "$out"
eq "open question: one notice" 1 "$(osa_count)"
# a merge the host refused counts, whatever the reason text
stuck_case refused
echo fail >"$FIX/merge-mode"
seeded_run "refused merge" 1; check "refused merge: exit" "$EXIT_FAILED" "$rc"
contains "refused merge: the line" "$(project_name) $CR1: failed: host refused: boom" "$out"
eq "refused merge: one notice" 1 "$(osa_count)"
in_log "host refused: boom" || { echo "  refused merge: the notice lacks the reason"; fails=$((fails+1)); }

# --- a merge state that clears by itself is not reported; the merged request leaves the state file ----------------------------------------
stuck_case clears '.' '.merge = "unknown"'
runs_at "$M0" "$M10"
eq "clears: the request is counted" $RUNS_TWO "$(stuck_field "$STUCK_FIELD_RUNS")"
snap 1; BEFORE="$(dev_tip)"; run_at "$M100"; NEW="$(dev_tip)"
contains "clears: it merges" "$(project_name) $CR1: merged ${NEW:0:SHORT} (item $ITEM)" "$out"
eq "clears: no notice" 0 "$(osa_count)"
eq "clears: the merged request has no row" "" "$(stuck_field "$STUCK_FIELD_RUNS")"

# --- rows of requests that are no longer listed are dropped ------------------------------------------------------------------------------
stuck_case unlisted '.' '.checks[0].bucket = "fail"'
runs_at "$M0" "$M10"
eq "unlisted: the row is there" $RUNS_TWO "$(stuck_field "$STUCK_FIELD_RUNS")"
: >"$FIX/list"; run_at "$M20"; check "unlisted: exit" 0 "$rc"
eq "unlisted: the row is dropped" "" "$(stuck_field "$STUCK_FIELD_RUNS")"
echo "$CR1" >"$FIX/list"; run_at "$M25"
eq "unlisted: listed again, the count starts again" 1 "$(stuck_field "$STUCK_FIELD_RUNS")"
# a failed list keeps the rows
mv "$FIX/list" "$FIX/list.keep"
run_at "$M30"; contains "unlisted: the list fails" "cannot list the requests" "$out"
eq "unlisted: a failed list keeps the row" 1 "$(stuck_field "$STUCK_FIELD_RUNS")"
mv "$FIX/list.keep" "$FIX/list"

# --- --dry-run and --now notify nothing and write no state ----------------------------------------------------------------------------------
stuck_case dryrun '.' '.checks[0].bucket = "fail"'
run_at "$M0" --dry-run; run_at "$M10" --dry-run; run_at "$M60" --dry-run; run_at "$M120" --dry-run
eq "--dry-run: no notice" 0 "$(osa_count)"
[ ! -e "$(stuck_file)" ] || { echo "  --dry-run: a state file was written"; fails=$((fails+1)); }
run_at "$M0" --now "$CR1"; run_at "$M10" --now "$CR1"; run_at "$M60" --now "$CR1"; run_at "$M120" --now "$CR1"
eq "--now: no notice" 0 "$(osa_count)"
[ ! -e "$(stuck_file)" ] || { echo "  --now: a state file was written"; fails=$((fails+1)); }
run_at "$M0" --dry-run --now "$CR1"; run_at "$M120" --dry-run --now "$CR1"
[ ! -e "$(stuck_file)" ] || { echo "  --dry-run --now: a state file was written"; fails=$((fails+1)); }

# --- a project that takes no part never gets here -------------------------------------------------------------------------------------------
stuck_case nopart '.auto_merge = false' '.checks[0].bucket = "fail"'
runs_at "$M0" "$M10" "$M60"
eq "no part: no notice" 0 "$(osa_count)"
[ ! -e "$(stuck_file)" ] || { echo "  no part: a state file was written"; fails=$((fails+1)); }

# --- neither osascript nor notify-send on PATH: no notice, and the log says why ------------------------------------------------------------
# A folder with a link to every command of the PATH but those two (the real osascript is in /usr/bin on a Mac).
nosa="$tmp/nosa"; mkdir -p "$nosa"
IFS=: read -r -a path_dirs <<<"$PATH"
for d in "${path_dirs[@]}"; do
  [ -d "$d" ] && [ "$d" != "$tmp/osabin" ] || continue
  for f in "$d"/*; do
    b="${f##*/}"; [ -x "$f" ] && [ ! -d "$f" ] && [ "$b" != osascript ] && [ "$b" != notify-send ] && [ ! -e "$nosa/$b" ] && ln -s "$f" "$nosa/$b"
  done
done
[ -z "$(PATH="$nosa" command -v osascript)" ] || { echo "  no osascript: the test PATH still has one"; fails=$((fails+1)); }
stuck_case noosa '.' '.checks[0].bucket = "fail"'
PATH="$nosa" runs_at "$M0" "$M10" "$M60" "$M120"
check "no osascript: exit" 0 "$rc"
contains "no osascript: the request is still decided" "$(project_name) $CR1: waits: red check ci" "$out"
lacks "no osascript: no notice line" "notified:" "$out"
eq "no osascript: the fake was not called" 0 "$(osa_count)"
contains "no notification tool: the run says so, with the package" "$(project_name) $CR1: no notification: notify-send is not installed (package libnotify-bin on Debian, libnotify on Fedora)" "$out"
eq "no notification tool: one line for one run" 1 "$(/usr/bin/grep -c ': no notification: ' <<<"$out")"
[ "$(/usr/bin/grep -c '"result":"no notification"' "$AGENT_KIT_AUTO_LAND_LOG")" -gt 0 ] || { echo "  no notification tool: the log has no line"; fails=$((fails+1)); }

# --- an unreadable or unwritable state file changes nothing else ---------------------------------------------------------------------------
stuck_case badstate '.' '.checks[0].bucket = "fail"'
mkdir -p "$(stuck_file)"
runs_at "$M0" "$M10" "$M60"
check "unwritable state: exit" 0 "$rc"
contains "unwritable state: the request is still decided" "$(project_name) $CR1: waits: red check ci" "$out"
eq "unwritable state: no notice" 0 "$(osa_count)"
rmdir "$(stuck_file)"
printf 'garbage without tabs\n\000\n' >"$(stuck_file)"
runs_at "$M0"; check "garbled state: exit" 0 "$rc"
contains "garbled state: the request is still decided" "$(project_name) $CR1: waits: red check ci" "$out"

# --- a failing osascript: the row stays not notified, the next run tries again, the run goes on ------------------------------------------------
# Request 2 appears in the list at the third run and merges: the notice for request 1 must not stop it. Its snapshot is its own branch.
fail_series() {   # fail_series NAME MODE: request 1 stuck at 0 and 10, the notice fails or hangs at 60 while request 2 merges
  local began other
  stuck_case "$1" '.' '.checks[0].bucket = "fail"'
  # its own commit: with the head of request 1, the merge of request 2 would land request 1 too
  other="$(git -C "$P" commit-tree "$(git -C "$P" rev-parse "$DEV^{tree}")" -p "$DEV" -m "feat: another thing")"
  git -C "$P" push -q origin "$other:refs/heads/$OTHER_ITEM_BR"
  record_for "$OTHER_ITEM_BR" "$CR2"
  snap "$REQUEST_SECOND" ".branch = \"$OTHER_ITEM_BR\" | .title = \"$OTHER_TITLE\" | .head = \"$other\""
  runs_at "$M0" "$M10"
  echo "$2" >"$OSA_MODE"; printf '%s\n%s\n' "$CR1" "$CR2" >"$FIX/list"
  BEFORE="$(dev_tip)"; began="$(date +%s)"
  run_at "$M60"; ELAPSED=$(( $(date +%s) - began ))
  NEW="$(dev_tip)"
}
fail_series osafail fail
check "failing osascript: exit" 0 "$rc"
contains "failing osascript: request 2 still merges" "$(project_name) $CR2: merged ${NEW:0:SHORT} (item $OTHER_ITEM)" "$out"
eq "failing osascript: one new commit on the dev branch" 1 "$(git --git-dir="$O" rev-list --count "$BEFORE..$DEV")"
contains "failing osascript: the stuck request is still reported" "$(project_name) $CR1: waits: red check ci" "$out"
lacks "failing osascript: no notified line" "notified:" "$out"
lacks "failing osascript: a tool that is there is not called missing" "no notification:" "$out"
eq "failing osascript: tried once" 1 "$(osa_count)"
run_at "$((M60 + M1))"
eq "failing osascript: the next run tries again" $NOTICES_TWO "$(osa_count)"
echo ok >"$OSA_MODE"; run_at "$((M60 + M2))"
eq "failing osascript: tried again and sent" $NOTICES_THREE "$(osa_count)"
contains "failing osascript: the line when sent" "$(project_name) $CR1: notified: red check ci" "$out"
run_at "$((M60 + M10))"; eq "failing osascript: sent once, not again" $NOTICES_THREE "$(osa_count)"
fail_series osahang hang
check "hanging osascript: exit" 0 "$rc"
contains "hanging osascript: request 2 still merges" "$(project_name) $CR2: merged ${NEW:0:SHORT} (item $OTHER_ITEM)" "$out"
[ "$ELAPSED" -lt "$OSA_HANG" ] || { echo "  hanging osascript: the run took $ELAPSED seconds, the limit is $NOTIFY_LIMIT"; fails=$((fails+1)); }
lacks "hanging osascript: no notified line" "notified:" "$out"
echo ok >"$OSA_MODE"; run_at "$((M60 + M1))"
contains "hanging osascript: the next run sends it" "$(project_name) $CR1: notified: red check ci" "$out"

# --- the notice's words come from the host and arrive as they are ---------------------------------------------------------------------------
readonly EVIL_NAME='ci "q" $(touch pwned) `x` \back'
stuck_case evil
jq --arg n "$EVIL_NAME" '.checks[0].bucket = "fail" | .checks[0].name = $n' "$FIX/snap-1.json" >"$FIX/snap-1.t" && mv "$FIX/snap-1.t" "$FIX/snap-1.json"
seeded_run "evil text" 1
in_log "red check $EVIL_NAME" || { echo "  evil text: the notice's text is not the reason as it is"; fails=$((fails+1)); }
eq "evil text: the reason is one whole argument line" 1 "$(/usr/bin/grep -cF -- "$EVIL_NAME" "$OSA_LOG" 2>/dev/null)"
# a long reason is cut to 200 characters
LONG_NAME="$(printf 'x%.0s' $(seq "$LONG_NAME_LEN"))"
stuck_case longreason
jq --arg n "$LONG_NAME" '.checks[0].bucket = "fail" | .checks[0].name = $n' "$FIX/snap-1.json" >"$FIX/snap-1.t" && mv "$FIX/snap-1.t" "$FIX/snap-1.json"
seeded_run "long reason" 1
want="red check $LONG_NAME"
in_log "${want:0:CUT_TEXT}" || { echo "  long reason: the notice's text is not the reason cut to $CUT_TEXT characters"; fails=$((fails+1)); }
in_log "$want" && { echo "  long reason: the text was not cut"; fails=$((fails+1)); }
# the title names the last part of the link
readonly LINK_LAST=41
stuck_case titlelink '.' '.checks[0].bucket = "fail"'
record_for "$BR" "https://host.test/cr/$LINK_LAST"
snap "$LINK_LAST" '.checks[0].bucket = "fail"'; echo "https://host.test/cr/$LINK_LAST" >"$FIX/list"
osa_reset; seed_stuck "https://host.test/cr/$LINK_LAST"; run_at "$M60"
in_log "$(project_name): request $LINK_LAST does not merge" || { echo "  title: not '<project>: request <last part of the link> does not merge'"; fails=$((fails+1)); }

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
