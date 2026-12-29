#!/usr/bin/env bash
# Landing is the owner's step. A session that runs under Codex (CODEX_THREAD_ID or CODEX_SANDBOX is non-empty), under Grok
# (GROK_AGENT=1 or GROK_SESSION_ID is non-empty) or inside the
# autoloop (AGENT_KIT_LOOP=1) must not land: kit/bin/landing/catch-up, `kit/bin/landing/auto-land` (--now and the normal pass) and the project's
# land.sh template exit 1 with one line that says `the owner must land`, before they touch a branch, a lock, the host or a
# check. What stays open: catch-up --no-land (merge and check, no landing), auto-land --dry-run and --list, so a Codex session
# can still prepare a change and read the decision. Hosts, branches, items and sessions are made up; the code host is a driver
# script answering from files, and every call it gets is logged, so "refused" means the log is empty.
# (The code-host front door, the host drivers and the code-host templates are in tests/code-host/owner-landing-guard.test.sh.)
source "$(dirname "$0")/../lib/lib.sh"
readonly EXIT_REFUSED=1
readonly EXIT_USAGE=2
readonly EXIT_DONE=0
readonly REFUSAL="owner must land"
readonly ITEM=7
readonly BR=feat/7-thing
readonly DEV=develop
readonly CR1=https://host.test/cr/1
readonly T_CREATED=2026-12-01T09:00:00Z
readonly T_HEAD=2026-12-01T10:00:00Z
readonly T_OPENED=2026-12-01T08:00:00Z
readonly SECONDS_PER_MINUTE=60
readonly NOW_AFTER_HEAD_MIN=90
readonly AFTER_MINUTES=60
# Each environment that makes a session a Codex or a loop session, and each that does not.
GUARDS=("CODEX_THREAD_ID=thread-123" "CODEX_SANDBOX=seatbelt" "AGENT_KIT_LOOP=1" "CODEX_THREAD_ID=thread-123 CODEX_SANDBOX=seatbelt AGENT_KIT_LOOP=1" "GROK_AGENT=1" "GROK_SESSION_ID=session-123")
OPEN=("CODEX_THREAD_ID=" "CODEX_SANDBOX=" "AGENT_KIT_LOOP=0" "AGENT_KIT_LOOP=" "AGENT_KIT_LOOP=true" "GROK_AGENT=" "GROK_AGENT=reviewer" "GROK_SESSION_ID=")
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
unset AGENT_KIT_PROJECT CLAUDE_CODE_SESSION_ID CLAUDE_CONFIG_DIR AGENT_KIT_CHECK_LOCK AGENT_KIT_CATCH_UP
export AGENT_KIT_CHECK_LOG="$tmp/checks.jsonl"
export AGENT_KIT_CHECK_LOCK_DIR="$tmp/check-lock"
eq() { [ "$2" = "$3" ] || { echo "  $1: expected '$2', got '$3'"; fails=$((fails+1)); }; }
bad() { echo "  $*"; fails=$((fails+1)); }
# Under the harness the suite runs clean: tests/lib/lib.sh unset all three before any test (a suite started from a Codex session
# must still land in its fixtures). The guard is set only around one command, below.
for v in CODEX_THREAD_ID CODEX_SANDBOX GROK_AGENT GROK_SESSION_ID AGENT_KIT_LOOP; do
  [ -z "${!v+x}" ] || bad "tests/lib/lib.sh left $v set ('${!v}'): a suite run from Codex or from the loop could not land in its fixtures"
done
# refused LABEL RC OUT: exit 1, the one refusal line, nothing else said about landing
refused() {
  eq "$1: exit" "$EXIT_REFUSED" "$2"
  contains "$1: says the owner must land" "$REFUSAL" "$3"
}
not_refused() { lacks "$1" "$REFUSAL" "$2"; }

# =====================================================================================================================
# catch-up
# =====================================================================================================================
T0=$SECONDS; stamp() { [ -z "${TESTS_TIMING:-}" ] || echo "  [timing] $1: $((SECONDS - T0))s"; }
cuc="$src/kit/bin/landing/catch-up"
repo=""; w=""
g() { git -C "$repo" "$@"; }
# mkrepo NAME: develop is the target, one branch feat/7-x with a worktree and a commit of its own; sets repo, w, DEV_TIP, BR_TIP.
mkrepo() {
  repo="$tmp/$1"; git init -q -b "$DEV" "$repo"
  g config user.email t@example.com; g config user.name t; g config commit.gpgsign false
  echo a >"$repo/a.txt"; g add -A; g commit -q -m "chore: start"
  w="$tmp/$1-wt"; g branch feat/7-x "$DEV"; g worktree add -q "$w" feat/7-x
  echo work >"$w/work.txt"; git -C "$w" add -A; git -C "$w" commit -q -m "feat: work"
  DEV_TIP="$(g rev-parse "$DEV")"; BR_TIP="$(git -C "$w" rev-parse HEAD)"
  rm -f "$tmp/land-ran" "$tmp/check-ran"
}
cu_run() { local g="$1"; shift; out="$(cd "$w" && env $g "$cuc" "$@" 2>&1)"; rc=$?; }   # cu_run "ENV=1 ENV2=2" ARGS...
untouched() {   # untouched LABEL: the target, the branch and the folders are as the fixture made them; no lock, no cleanup
  eq "$1: develop did not move" "$DEV_TIP" "$(g rev-parse "$DEV")"
  eq "$1: the branch did not move" "$BR_TIP" "$(git -C "$w" rev-parse HEAD)"
  [ -d "$w" ] || bad "$1: the work worktree was removed"
  [ ! -e "$repo/.git/agent-kit/land.lock" ] || bad "$1: the land lock was taken"
  [ ! -e "$tmp/land-ran" ] || bad "$1: the project's land command ran"
  [ ! -e "$tmp/check-ran" ] || bad "$1: a check ran"
  eq "$1: the main folder is clean" "" "$(g status --porcelain)"
}
mkrepo cu1
for guard in "${GUARDS[@]}"; do
  for mode in "--land ff --no-check" "--land squash --item $ITEM --message-file $tmp/msg --no-check" "--no-check"; do
    # shellcheck disable=SC2086
    cu_run "$guard" "$DEV" $mode
    refused "catch-up [$guard] $mode" "$rc" "$out"
    untouched "catch-up [$guard] $mode"
  done
  cu_run "$guard" "$DEV" --land ff --check "touch $tmp/check-ran"; refused "catch-up [$guard] --check CMD" "$rc" "$out"; untouched "catch-up [$guard] --check CMD"
done
# the project's own land command: never run, in the checked and the unchecked form
mkrepo cu2
printf '{"land": "touch %s", "check": "touch %s"}\n' "$tmp/land-ran" "$tmp/check-ran" >"$tmp/adapter.json"; export AGENT_KIT_PROJECT="$tmp/adapter.json"
for guard in "${GUARDS[@]}"; do
  cu_run "$guard" "$DEV" --land project; refused "catch-up [$guard] --land project" "$rc" "$out"; untouched "catch-up [$guard] --land project"
  cu_run "$guard" "$DEV"; refused "catch-up [$guard] (the adapter's land is the default)" "$rc" "$out"; untouched "catch-up [$guard] default"
done
# a session that says the work is ready (a passing playtest.md and a handoff) is no owner: the guard does not read them
mkdir -p "$repo/private/features/$ITEM-thing"
printf '# Playtest\n\nHead: %s\nVerdict: ready\n' "$BR_TIP" >"$repo/private/features/$ITEM-thing/playtest.md"
printf 'Integration branch: feat/7-x\nHead: %s\n' "$BR_TIP" >"$repo/private/features/$ITEM-thing/playtest-handoff.md"
git -C "$repo" add -A; git -C "$repo" commit -q -m "docs: ready record"; DEV_TIP="$(g rev-parse "$DEV")"; git -C "$w" merge -q --no-edit "$DEV"; BR_TIP="$(git -C "$w" rev-parse HEAD)"
for guard in "${GUARDS[@]}"; do
  cu_run "$guard" "$DEV" --item "$ITEM" --land project; refused "catch-up [$guard] ready, no owner approval" "$rc" "$out"; untouched "catch-up [$guard] ready, no owner approval"
done
unset AGENT_KIT_PROJECT
# --no-land stays: the merge and the check run, nothing lands, and the worktree stays
mkrepo cu3
for guard in "${GUARDS[@]}"; do
  cu_run "$guard" "$DEV" --no-land --check "touch $tmp/check-ran"
  eq "catch-up [$guard] --no-land: exit" "$EXIT_DONE" "$rc"
  contains "catch-up [$guard] --no-land: says it did not land" "not landed" "$out"; not_refused "catch-up [$guard] --no-land: no refusal" "$out"
  [ -e "$tmp/check-ran" ] || bad "catch-up [$guard] --no-land: the check did not run"; rm -f "$tmp/check-ran"
  eq "catch-up [$guard] --no-land: develop did not move" "$DEV_TIP" "$(g rev-parse "$DEV")"
  [ -d "$w" ] || bad "catch-up [$guard] --no-land: the worktree is gone"
done
# a usage error is a usage error under the guard too (the refusal does not hide it, and a bad call never lands)
cu_run "CODEX_THREAD_ID=thread-123" --land ff; eq "catch-up [guard] no target: exit" "$EXIT_USAGE" "$rc"
cu_run "CODEX_THREAD_ID=thread-123" "$DEV" --land noff; eq "catch-up [guard] --land noff: exit" "$EXIT_USAGE" "$rc"
untouched "catch-up [guard] usage errors"
# not a guard: an empty value, 0 and a word other than 1 land (each in its own fixture)
n=0
for open in "${OPEN[@]}"; do
  n=$((n + 1)); mkrepo "cu-open$n"
  cu_run "$open" "$DEV" --land ff --no-check
  eq "catch-up [$open]: exit" "$EXIT_DONE" "$rc"; not_refused "catch-up [$open]: no refusal" "$out"
  eq "catch-up [$open]: develop is the branch head" "$BR_TIP" "$(g rev-parse "$DEV")"
done
mkrepo cu-clean; cu_run "PATH=$PATH" "$DEV" --land ff --no-check
eq "catch-up with no guard variable: exit" "$EXIT_DONE" "$rc"; eq "catch-up with no guard variable: develop is the branch head" "$BR_TIP" "$(g rev-parse "$DEV")"

# =====================================================================================================================
# auto-land
# =====================================================================================================================
stamp "catch-up"
AL="$src/kit/bin/landing/auto-land"
export AGENT_KIT_AUTO_LAND_PROJECTS="$tmp/projects.txt"
export AGENT_KIT_AUTO_LAND_LOG="$tmp/auto-land.jsonl"
export AGENT_KIT_AUTO_LAND_LOCK_DIR="$tmp/lock"
export AGENT_KIT_OUTCOME_LOG="$tmp/outcomes.jsonl"
export AGENT_KIT_CHECK_LOG="$tmp/state/checks.jsonl"
epoch() { jq -nr --arg t "$1" '$t | fromdateiso8601'; }
NOW_BASE="$(( $(epoch "$T_HEAD") + NOW_AFTER_HEAD_MIN * SECONDS_PER_MINUTE ))"
export AGENT_KIT_AUTO_LAND_NOW="$NOW_BASE"
cfg="$tmp/cfg"; mkdir -p "$cfg"
# The project's code host: answers from <git dir>/fix, logs each call; `merge` makes one squash commit on the bare origin.
cat >"$tmp/driver.sh" <<'DRIVER_EOF'
#!/usr/bin/env bash
fix="$(git rev-parse --path-format=absolute --git-common-dir)/fix"
{ printf '%s\t' "$@" | tr '\n' '|'; echo; } >>"$fix/calls.log"
cmd="$1"; shift
case "$cmd" in
  info) cat "$fix/info.json" ;;
  list) cat "$fix/list" ;;
  snapshot) n="${1##*/}"; cat "$fix/snap-$n.json" || exit 2 ;;
  merge)
    n="${1##*/}"; shift; msg=""
    while [ $# -gt 0 ]; do case "$1" in --message) msg="$2"; shift 2 ;; *) shift ;; esac; done
    snapf="$fix/snap-$n.json"; head="$(jq -r .head "$snapf")"; title="$(jq -r .title "$snapf")"
    o="$(git remote get-url origin)"
    export GIT_AUTHOR_NAME=h GIT_AUTHOR_EMAIL=h@example.com GIT_COMMITTER_NAME=h GIT_COMMITTER_EMAIL=h@example.com
    new="$(printf '%s\n\n%s\n' "$title" "$msg" | git --git-dir="$o" commit-tree "$(git --git-dir="$o" rev-parse "$head^{tree}")" -p "$(git --git-dir="$o" rev-parse refs/heads/develop)")"
    git --git-dir="$o" update-ref refs/heads/develop "$new"
    jq --arg c "$new" '.state = "merged" | .merge_commit = $c' "$snapf" >"$snapf.t" && mv "$snapf.t" "$snapf"
    echo "merged $new" ;;
  *) exit 3 ;;
esac
DRIVER_EOF
# mkproj NAME [workflow]: a project with a bare origin, a develop branch, feat/7-thing with one commit (pushed, in its own
# worktree) and a green request 1 on it. With `workflow`: a request record of the delivery flow and a passing playtest.md,
# i.e. a request that is ready, with no word from the owner. Both kinds hold the record that this clone's agents opened
# request 1, without which the normal pass leaves it alone. Sets P, O, FIX, W, HEAD_SHA.
mkproj() {
  P="$tmp/$1"; O="$tmp/$1-origin.git"; FIX="$P/.git/fix"; W="$tmp/$1-wt"; mkdir -p "$FIX"
  git init -q --bare -b main "$O"; git init -q -b main "$P"
  git -C "$P" config user.email t@example.com; git -C "$P" config user.name t; git -C "$P" config commit.gpgsign false
  git -C "$P" remote add origin "$O"; git -C "$P" commit -q --allow-empty -m "chore: start"
  git -C "$P" checkout -q -b "$DEV"
  jq -n --argjson after "$AFTER_MINUTES" --arg driver "bash $tmp/driver.sh" --arg log "$tmp/$1-moments.log" '
    {environments: {dev: {branch: "develop"}, prod: {branch: "main"}}, auto_merge: {after_minutes: $after}, check: "true",
     code_host: {driver: $driver}, tracker: {writes: "auto", moments: {"planning-started": null, "spec-approved": null, "build-started": null,
       "build-finished": null, landed: ("echo moment <N> >> " + $log), "release-checked": null, released: null, "sent-back": null}}}' >"$P/agent-kit.json"
  git -C "$P" add agent-kit.json; git -C "$P" commit -q -m "chore: adapter"
  git -C "$P" push -q origin main "$DEV"
  git -C "$P" worktree add -q -b "$BR" "$W" "$DEV"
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
  local origin=other; [ "${2:-}" != workflow ] || origin=workflow
  (cd "$P" && "$src/kit/bin/host/cr-record" add --branch "$BR" --origin "$origin" --item "$ITEM" --cr "$CR1" --config-dir "$cfg" >/dev/null)
  local f="$P/.git/agent-kit/requests/$BR.json"; jq --arg o "$T_OPENED" '.opened = $o' "$f" >"$f.t" && mv "$f.t" "$f"
  if [ "${2:-}" = workflow ]; then
    mkdir -p "$P/private/features/$ITEM-thing"
    printf '# Playtest\n\nHead: %s\nVerdict: ready\n' "$HEAD_SHA" >"$P/private/features/$ITEM-thing/playtest.md"
  fi
  printf '%s\n' "$P" >"$AGENT_KIT_AUTO_LAND_PROJECTS"
  rm -f "$AGENT_KIT_AUTO_LAND_LOG" "$AGENT_KIT_OUTCOME_LOG"
}
al() { local g="$1"; shift; out="$(cd "$P" && env $g "$AL" "$@" 2>&1)"; rc=$?; }   # al "ENV=1" ARGS...
merge_calls() { [ -f "$FIX/calls.log" ] || { echo 0; return 0; }; /usr/bin/grep -c '^merge' "$FIX/calls.log"; true; }
dev_tip() { git --git-dir="$O" rev-parse "refs/heads/$DEV"; }
al_untouched() {   # al_untouched LABEL BEFORE
  eq "$1: the host got no merge call" 0 "$(merge_calls)"
  eq "$1: the dev branch of origin did not move" "$2" "$(dev_tip)"
  [ ! -s "$P/.git/agent-kit/auto-land-pending.tsv" ] || bad "$1: a pending row was written"
  [ ! -e "$AGENT_KIT_OUTCOME_LOG" ] || bad "$1: a landing was recorded"
  [ -d "$W" ] || bad "$1: the work worktree was removed"
  [ ! -e "$tmp/${P##*/}-moments.log" ] || bad "$1: the tracker's landed moment ran"
}
# One variable at a time: the combined case (the one with a space) is catch-up's and land.sh's.
AL_GUARDS=(); for g in "${GUARDS[@]}"; do case "$g" in *" "*) ;; *) AL_GUARDS+=("$g") ;; esac; done
AL_OPEN=("CODEX_THREAD_ID=" "AGENT_KIT_LOOP=0")
for kind in plain workflow; do
  if [ "$kind" = workflow ]; then mkproj "al-$kind" workflow; else mkproj "al-$kind"; fi
  BEFORE="$(dev_tip)"
  # the decision is the same without the guard: the request would merge
  al "PATH=$PATH" --dry-run --now "$CR1"; contains "auto-land $kind: control, the request is ready" "would merge" "$out"
  al "PATH=$PATH" --dry-run; contains "auto-land $kind: control, the normal pass would merge it too" "would merge" "$out"
  rm -f "$FIX/calls.log"
  for guard in "${AL_GUARDS[@]}"; do
    al "$guard" --now "$CR1"; refused "auto-land [$guard] --now ($kind)" "$rc" "$out"; al_untouched "auto-land [$guard] --now ($kind)" "$BEFORE"
    al "$guard"; refused "auto-land [$guard] the normal pass ($kind)" "$rc" "$out"; al_untouched "auto-land [$guard] normal pass ($kind)" "$BEFORE"
    [ "$kind" = plain ] || continue
    al "$guard" --project "$P"; refused "auto-land [$guard] --project ($kind)" "$rc" "$out"; al_untouched "auto-land [$guard] --project ($kind)" "$BEFORE"
    # what stays open: the decision and the list
    al "$guard" --dry-run --now "$CR1"; eq "auto-land [$guard] --dry-run --now ($kind): exit" "$EXIT_DONE" "$rc"
    contains "auto-land [$guard] --dry-run --now ($kind): the decision" "would merge" "$out"; not_refused "auto-land [$guard] --dry-run --now ($kind)" "$out"
    al "$guard" --dry-run; eq "auto-land [$guard] --dry-run ($kind): exit" "$EXIT_DONE" "$rc"
    contains "auto-land [$guard] --dry-run ($kind): the decision" "would merge" "$out"
    al "$guard" --list; eq "auto-land [$guard] --list ($kind): exit" "$EXIT_DONE" "$rc"; contains "auto-land [$guard] --list ($kind): the list" "$P" "$out"
    al_untouched "auto-land [$guard] dry run and list ($kind)" "$BEFORE"
  done
done
# not a guard variable: the request merges (one project per value)
n=0
for open in "${AL_OPEN[@]}"; do
  n=$((n + 1)); mkproj "al-open$n"; BEFORE="$(dev_tip)"
  al "$open" --now "$CR1"
  eq "auto-land [$open] --now: exit" "$EXIT_DONE" "$rc"; not_refused "auto-land [$open] --now: no refusal" "$out"
  eq "auto-land [$open] --now: one merge call" 1 "$(merge_calls)"
  [ "$(dev_tip)" != "$BEFORE" ] || bad "auto-land [$open] --now: the dev branch of origin did not move"
done
mkproj al-clean; BEFORE="$(dev_tip)"; al "PATH=$PATH"
eq "auto-land with no guard variable: exit" "$EXIT_DONE" "$rc"; eq "auto-land with no guard variable: one merge call" 1 "$(merge_calls)"
[ "$(dev_tip)" != "$BEFORE" ] || bad "auto-land with no guard variable: the dev branch of origin did not move"

# =====================================================================================================================
# land.sh, the project's land command (the shipped template), alone and as catch-up's `land`
# =====================================================================================================================
stamp "auto-land"
LAND="$src/kit/templates/project/land.sh"
kb="$tmp/cfgdir/kit-bin"; mkdir -p "$kb"
for t in gates/playtest-verdict landing/catch-up host/code-host landing/landing-message; do
  mkdir -p "$kb/${t%/*}"; printf '#!/bin/sh\necho "%s $*" >>"%s/tool-calls"\nexit 1\n' "${t##*/}" "$tmp" >"$kb/$t"; chmod +x "$kb/$t"
done
lp="$tmp/land-project"; git init -q -b main "$lp"
git -C "$lp" config user.email t@example.com; git -C "$lp" config user.name t; git -C "$lp" config commit.gpgsign false
echo a >"$lp/a.txt"; git -C "$lp" add -A; git -C "$lp" commit -q -m "chore: start"
lw="$tmp/land-project-wt"; git -C "$lp" worktree add -q -b "$BR" "$lw"
echo work >"$lw/work.txt"; git -C "$lw" add -A; git -C "$lw" commit -q -m "feat: work"
printf 'private/\n' >>"$lp/.git/info/exclude"   # the handoff folder is the project's private folder, not part of the checkout
mkdir -p "$lp/private/features/$ITEM-thing"; printf '# Playtest\n\nVerdict: ready\n' >"$lp/private/features/$ITEM-thing/playtest.md"
LAND_MAIN="$(git -C "$lp" rev-parse main)"; LAND_BR="$(git -C "$lw" rev-parse HEAD)"
land() { local g="$1"; shift; rm -f "$tmp/tool-calls"; out="$(cd "$lw" && env CLAUDE_CONFIG_DIR="$tmp/cfgdir" $g bash "$LAND" "$@" 2>&1)"; rc=$?; }   # land "ENV=1" ARGS...
land_untouched() {
  eq "$1: main did not move" "$LAND_MAIN" "$(git -C "$lp" rev-parse main)"
  eq "$1: the branch did not move" "$LAND_BR" "$(git -C "$lw" rev-parse HEAD)"
  [ ! -e "$tmp/tool-calls" ] || bad "$1: a kit tool was called: $(tr '\n' '|' <"$tmp/tool-calls")"
  eq "$1: the main folder is clean" "" "$(git -C "$lp" status --porcelain)"
}
for guard in "${GUARDS[@]}"; do
  land "$guard" --item "$ITEM"; refused "land.sh [$guard]" "$rc" "$out"; land_untouched "land.sh [$guard]"
  land "$guard" --item "$ITEM" --push; refused "land.sh [$guard] --push" "$rc" "$out"; land_untouched "land.sh [$guard] --push"
  land "$guard AGENT_KIT_CATCH_UP=1" --item "$ITEM"; refused "land.sh [$guard] as catch-up's land command" "$rc" "$out"; land_untouched "land.sh [$guard] as catch-up's land command"
done
# with no guard variable land.sh goes on to the verdict (the stub says no): the guard blocks only the guarded sessions
for open in "${OPEN[@]}"; do
  land "$open" --item "$ITEM"; not_refused "land.sh [$open]: no refusal" "$out"
  contains "land.sh [$open]: playtest-verdict was asked" "playtest-verdict" "$(cat "$tmp/tool-calls" 2>/dev/null)"
  eq "land.sh [$open]: exit (the verdict said no)" "$EXIT_REFUSED" "$rc"
  eq "land.sh [$open]: main did not move" "$LAND_MAIN" "$(git -C "$lp" rev-parse main)"
done

stamp "land.sh"
[ "$fails" = 0 ] && echo "owner-landing-guard (delivery): all tests pass"
exit "$fails"
