# Shared set-up of the auto-land suites: the made-up code host, the fake notifier and the project helpers. Sourced, not run.
# shellcheck shell=bash
# shellcheck disable=SC2034 # the suites read these
source "$(dirname "${BASH_SOURCE[0]}")/../lib/lib.sh"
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
{ for v in AGENT_KIT_CHECK_LOCK AGENT_KIT_CHECK_LOCK_DIR AGENT_KIT_CHECK_LOCK_TIMEOUT AGENT_KIT_CHECK_LOCK_POLL AGENT_KIT_CHECK_LOCK_RUN_LIMIT; do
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

# --- the merge: what more than one suite uses ---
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
# land_by_hand REPO-REF: one squash commit of the request's head on the local dev branch, as a land command makes.
land_by_hand() {
  new="$(git -C "$P" commit-tree "$HEAD_SHA^{tree}" -p "$(git -C "$P" rev-parse "$DEV")" -m "feat: add thing (#$ITEM)" -m "Refs: #$ITEM")"
  git -C "$P" update-ref "refs/heads/$DEV" "$new"
}
readonly STARTED="$src/kit/bin/stages/started"
readonly OTHER_ITEM=8
readonly OTHER_BR=feat/8-other
readonly PROC_LABEL=dev-server
readonly SLEEP_SECONDS=300
readonly LATER_DATE="2030-01-01T00:00:00Z"

# --- the stuck notice ---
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
