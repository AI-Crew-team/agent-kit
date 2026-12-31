#!/usr/bin/env bash
# kit/bin/gates/next-step STAGE N: exit 0 when `/<stage> <N>` would get past its first check; 1 (one line: why, and what to
# run first) when not; 2 on bad input. Fixture repo, folders and adapter are made up.
source "$(dirname "$0")/../lib/lib.sh"
readonly SLOW_TRACKER_MAX_SECONDS=20
readonly SIZEFILE_ARGS=2
readonly FAKE_TRACKER_SLEEP_SECONDS=30
readonly FAKE_TRACKER_FAIL_EXIT=3
readonly SHA_REPEATS=40
readonly EXIT_USAGE=2
readonly ITEM_NEVER_BUILT=12
readonly ITEM_FEATURE=40
readonly ITEM_NO_HANDOFF=41
readonly ITEM_TWO_FOLDERS=42
readonly ITEM_BUILD_NO_FOLDER=50
readonly ITEM_NO_PLANNING_HANDOFF=51
readonly ITEM_SPEC_APPROVED=52
readonly ITEM_SPEC_DRAFT=53
readonly ITEM_TRACKER_M=60
readonly ITEM_TRACKER_XL=61
readonly ITEM_TRACKER_S=62
readonly ITEM_TRACKER_NO_SIZE=63
readonly ITEM_FILE_M=70
readonly ITEM_FILE_XL=71
readonly ITEM_FILE_L=72
readonly ITEM_FILE_S=73
readonly ITEM_FILE_XS=74
readonly ITEM_FILE_NO_SIZE=75
readonly ITEM_FILE_LATE_SIZE=76
readonly ITEM_FILE_M_APPROVED=77
readonly ITEM_FILE_M_DRAFT=78
readonly ITEM_FILE_M_TRACKER_S=79
readonly ITEM_FILE_S_TRACKER_XL=80
readonly ITEM_FILE_NO_SIZE_TRACKER_M=81
readonly ITEM_FILE_M_AGENT_TRACKER=82
readonly ITEM_ESTIMATE_M=83
readonly ITEM_ESTIMATE_S_TRACKER_M=84
readonly ITEM_ESTIMATE_M_TRACKER_S=85
readonly ITEM_OLD_HANDOFF_ONLY=90
readonly ITEM_NEW_HANDOFF_NAME=91
readonly ITEM_BOTH_NEW_CURRENT=92
readonly ITEM_BOTH_OLD_CURRENT=93
readonly ITEM_OLD_SPEC_ONLY=94
readonly ITEM_BOTH_SPECS_NEW_APPROVED=96
readonly ITEM_BOTH_SPECS_NEW_DRAFT=97
readonly ITEM_LANDED=98
readonly ITEM_PLAYTEST_NO_FOLDER=99
readonly ITEM_CLEANED=43 ITEM_REOPENED=44 ITEM_CLEANED_M=45 SHORT_SHA=12
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
unset AGENT_KIT_PROJECT
ns="$src/kit/bin/gates/next-step"

repo="$tmp/repo"
g() { git -C "$repo" "$@"; }
git init -q -b develop "$repo"
g config user.email t@example.com; g config user.name t; g config commit.gpgsign false
printf '{"environments": {"dev": {"branch": "develop"}}}\n' >"$repo/agent-kit.json"
echo one >"$repo/f"; g add -A; g commit -q -m first
g checkout -q -b feature/40-thing; echo two >"$repo/g"; g add g; g commit -q -m feature
g checkout -q develop
feat="$repo/private/features"; mkdir -p "$feat"

run() { ( cd "${DIR:-$repo}" && "$ns" "$@" 2>&1 ); }
oneline() {   # oneline LABEL OUTPUT: exactly one non-empty line
  [ -n "$2" ] && [ "$(printf '%s\n' "$2" | wc -l | tr -d ' ')" = 1 ] || { echo "  $1: expected one line, got: ${2:-nothing}"; fails=$((fails+1)); }
}
handoff() {   # handoff NAME BRANCH: a playtest-handoff.md whose Head is BRANCH's tip
  mkdir -p "$feat/$1"
  printf 'Integration branch: %s\nManual check: none (docs)\nHead: %s\n' "$2" "$(g rev-parse "$2")" >"$feat/$1/playtest-handoff.md"
}

# --- playtest ------------------------------------------------------------------------------------------------------------
handoff 40-thing feature/40-thing
out="$(run playtest ${ITEM_FEATURE})"; rc=$?; check "playtest: handoff current, develop is an ancestor" 0 "$rc"
out="$(run /playtest ${ITEM_FEATURE})"; rc=$?; check "playtest: leading slash accepted" 0 "$rc"

mkdir -p "$feat/41-nohandoff"
out="$(run playtest ${ITEM_NO_HANDOFF})"; rc=$?; check "playtest: no playtest-handoff.md" 1 "$rc"; oneline "no handoff" "$out"
contains "no handoff names the file" "playtest-handoff.md" "$out"
contains "no handoff names the stage to run first" "/build ${ITEM_NO_HANDOFF}" "$out"

out="$(run playtest ${ITEM_PLAYTEST_NO_FOLDER})"; rc=$?; check "playtest: no folder at all (an XL child never built)" 1 "$rc"; oneline "no folder" "$out"
contains "no folder names the stage to run first" "/build ${ITEM_PLAYTEST_NO_FOLDER}" "$out"
contains "no folder names the archived case" "archived" "$out"
mkdir -p "$feat/42-a" "$feat/42-b"
out="$(run playtest ${ITEM_TWO_FOLDERS})"; rc=$?; check "playtest: two folders for one item" 1 "$rc"; oneline "two folders" "$out"
contains "two folders named" "42-a" "$out"
out="$(run playtest '#'"$ITEM_FEATURE")"; rc=$?; check "playtest: N given as #40" 0 "$rc"
lacks "messages use short paths" "$repo/" "$(run playtest ${ITEM_NO_HANDOFF})"

# develop moves on: the handoff's Head no longer contains it.
echo three >"$repo/h"; g add h; g commit -q -m "another item landed"
# Develop moving on no longer sends the item back to /build: /playtest merges it in with `catch-up`.
out="$(run playtest ${ITEM_FEATURE})"; rc=$?; check "playtest: develop is not an ancestor of Head, and that is no longer a stop" 0 "$rc"
[ -z "$out" ] || { echo "  develop moved: a passing next-step printed: $out"; fails=$((fails+1)); }

# The branch is Head plus a merge of develop (catch-up merged it, the handoff still names the tip before): still current.
g checkout -q feature/40-thing; g merge -q --no-edit develop; g checkout -q develop
out="$(run playtest ${ITEM_FEATURE})"; rc=$?; check "playtest: the branch is Head plus a merge of local develop" 0 "$rc"
# Own work after Head is not a merge: the handoff is stale, and /build writes a new one.
g checkout -q feature/40-thing; echo own >"$repo/own.txt"; g add own.txt; g commit -q -m "own work after the handoff"; g checkout -q develop
out="$(run playtest ${ITEM_FEATURE})"; rc=$?; check "playtest: own work after the merge from develop" 1 "$rc"; oneline "own work after Head" "$out"
contains "own work after Head names the stage to run first" "/build ${ITEM_FEATURE}" "$out"
g checkout -q feature/40-thing; g reset -q --hard HEAD~1; g checkout -q develop
# A merge of a commit that is not in local develop is not a merge from the base.
g checkout -q -b stray-source feature/40-thing~1; echo stray >"$repo/stray.txt"; g add stray.txt; g commit -q -m "stray"
g checkout -q feature/40-thing; g merge -q --no-edit stray-source; g checkout -q develop
out="$(run playtest ${ITEM_FEATURE})"; rc=$?; check "playtest: a merge of a commit that is not in local develop" 1 "$rc"; oneline "stray merge" "$out"
contains "stray merge names the stage to run first" "/build ${ITEM_FEATURE}" "$out"
g checkout -q feature/40-thing; g reset -q --hard HEAD~1; g checkout -q develop; g branch -q -D stray-source

# Re-sync: merge develop into the feature branch and rewrite the handoff; then origin/develop moves alone.
handoff 40-thing feature/40-thing
out="$(run playtest ${ITEM_FEATURE})"; rc=$?; check "playtest: after the re-sync" 0 "$rc"
g update-ref refs/remotes/origin/develop develop
out="$(run playtest ${ITEM_FEATURE})"; rc=$?; check "playtest: origin/develop equal to develop" 0 "$rc"
g checkout -q -b tmp-remote; echo four >"$repo/i"; g add i; g commit -q -m "landed on the remote"
g update-ref refs/remotes/origin/develop tmp-remote; g checkout -q develop
out="$(run playtest ${ITEM_FEATURE})"; rc=$?; check "playtest: origin/develop moved alone: /playtest lands into local develop, so it is no stop" 0 "$rc"

# The handoff's branch moved after it was written: playtest-handoff's own line comes through.
g update-ref refs/remotes/origin/develop develop
g checkout -q feature/40-thing; echo five >"$repo/j"; g add j; g commit -q -m late; g checkout -q develop
out="$(run playtest ${ITEM_FEATURE})"; rc=$?; check "playtest: branch moved after the handoff" 1 "$rc"; oneline "branch moved" "$out"
contains "branch moved says so" "moved" "$out"

# No adapter key: the dev branch is main, which this repo lacks.
printf '{}\n' >"$tmp/empty.json"
handoff 40-thing feature/40-thing
out="$(cd "$repo" && AGENT_KIT_PROJECT="$tmp/empty.json" "$ns" playtest ${ITEM_FEATURE} 2>&1)"; rc=$?
check "playtest: default dev branch main is missing" 1 "$rc"; contains "missing dev branch named" "'main'" "$out"
contains "missing dev branch says what to fix" "environments.dev.branch" "$out"
g commit -q --allow-empty -m $'Item '"$ITEM_LANDED"$' squashed\n\nRefs: '"#$ITEM_LANDED"
out="$(run playtest ${ITEM_LANDED})"; rc=$?; check "playtest: no folder, already landed" 1 "$rc"; oneline "landed" "$out"
contains "landed says so" "already landed" "$out"; lacks "landed does not send to build" "/build" "$out"

# --- playtest: a folder that was cleaned when its item landed --------------------------------------------------------
cleaned_folder() {   # cleaned_folder NAME STATE: what task-files leaves behind, with STATE as the first line of cleanup.md
  mkdir -p "$feat/$1"
  printf 'Title: %s\n' "$1" >"$feat/$1/item.md"; printf 'Verdict: ready\n' >"$feat/$1/playtest.md"; printf '%s\n' "$2" >"$feat/$1/cleanup.md"
}
g checkout -q develop
g commit -q --allow-empty -m "feat: cleaned item" -m "Refs: #$ITEM_CLEANED"
cleaned_folder "$ITEM_CLEANED-cleaned" "State: landed $(g rev-parse HEAD | cut -c1-"$SHORT_SHA") $(date +%s)"
out="$(run playtest ${ITEM_CLEANED})"; rc=$?; check "playtest: a cleaned folder" 1 "$rc"; oneline "cleaned" "$out"
contains "a cleaned folder: says the item landed" "landed" "$out"; lacks "a cleaned folder does not send to build" "/build" "$out"
cleaned_folder "$ITEM_REOPENED-reopened" "State: reopened $(date +%s)"
out="$(run playtest ${ITEM_REOPENED})"; rc=$?; check "playtest: a reopened folder with no handoff" 1 "$rc"
contains "a reopened folder still sends to build" "/build ${ITEM_REOPENED}" "$out"

# --- build: a cleaned folder of an M item passes, /build restores it before its gates ------------------------------
cleaned_folder "$ITEM_CLEANED_M-cleanedm" "State: landed 0123456789ab $(date +%s)"
printf 'Title: cleaned medium item\nSize: M\n' >"$feat/$ITEM_CLEANED_M-cleanedm/item.md"
out="$(run build ${ITEM_CLEANED_M})"; rc=$?; check "build: a cleaned folder of an M item" 0 "$rc"

# --- build -----------------------------------------------------------------------------------------------------------
out="$(run build ${ITEM_BUILD_NO_FOLDER})"; rc=$?; check "build: no folder (an XS or S)" 0 "$rc"
mkdir -p "$feat/51-small"
out="$(run build ${ITEM_NO_PLANNING_HANDOFF})"; rc=$?; check "build: folder without planning-handoff.md" 0 "$rc"
mkdir -p "$feat/52-big"; printf 'Spec: approved\n' >"$feat/52-big/planning-handoff.md"
out="$(run build ${ITEM_SPEC_APPROVED})"; rc=$?; check "build: spec approved" 0 "$rc"
mkdir -p "$feat/53-draft"; printf 'Spec: in progress\n' >"$feat/53-draft/planning-handoff.md"
out="$(run build ${ITEM_SPEC_DRAFT})"; rc=$?; check "build: spec in progress" 1 "$rc"; oneline "spec in progress" "$out"
contains "spec in progress names the stage to run first" "/planning ${ITEM_SPEC_DRAFT}" "$out"

# build without a planning handoff: tracker.size decides. A fake tracker prints the size from a file.
printf '#!/bin/sh\ncase "$1" in slow) sleep %s ;; fail) exit %s ;; esac\nf="%s/sizes/$1"; [ -f "$f" ] || exit 1; cat "$f"\n' "$FAKE_TRACKER_SLEEP_SECONDS" "$FAKE_TRACKER_FAIL_EXIT" "$tmp" >"$tmp/size.sh"
mkdir -p "$tmp/sizes"; printf 'M\n' >"$tmp/sizes/60"; printf 'XL\n' >"$tmp/sizes/61"; printf 'S\n' >"$tmp/sizes/62"
jq -n --arg c "sh $tmp/size.sh <N>" '{environments: {dev: {branch: "develop"}}, tracker: {size: $c}}' >"$tmp/sized.json"
sized() { ( cd "$repo" && AGENT_KIT_PROJECT="$tmp/sized.json" "$ns" "$@" 2>&1 ); }
out="$(sized build ${ITEM_TRACKER_M})"; rc=$?; check "build: M without a spec" 1 "$rc"; oneline "M without spec" "$out"
contains "M without spec names the size" "is M" "$out"; contains "M without spec names planning" "/planning ${ITEM_TRACKER_M}" "$out"
out="$(sized build ${ITEM_TRACKER_XL})"; rc=$?; check "build: XL without a spec" 1 "$rc"
out="$(sized build ${ITEM_TRACKER_S})"; rc=$?; check "build: S goes straight to build" 0 "$rc"
out="$(sized build ${ITEM_TRACKER_NO_SIZE})"; rc=$?; check "build: no size (tracker exit 1)" 0 "$rc"
out="$(sized build fail)"; rc=$?; check "build: tracker fails, cannot tell" 0 "$rc"
start=$(date +%s); out="$(sized build slow)"; rc=$?; took=$(( $(date +%s) - start ))
check "build: slow tracker passes" 0 "$rc"; [ "$took" -lt "$SLOW_TRACKER_MAX_SECONDS" ] || { echo "  slow tracker: took ${took}s"; fails=$((fails+1)); }
out="$(sized build ${ITEM_SPEC_APPROVED})"; rc=$?; check "build: an approved spec wins over the size" 0 "$rc"
jq -n '{tracker: {size: "agent: ask the tracker MCP for the size of <N>"}}' >"$tmp/agent.json"
out="$(cd "$repo" && AGENT_KIT_PROJECT="$tmp/agent.json" "$ns" build ${ITEM_TRACKER_M} 2>&1)"; rc=$?; check "build: agent: size is skipped" 0 "$rc"

# --- build: the size comes from item.md first --------------------------------------------------------
# `Size:` in the item's item.md is read before tracker.size. No tracker.size key is needed: the default repo config has none.
sizefile() {   # sizefile ID SLUG LINE...: a folder <ID>-<SLUG> whose item.md holds the lines
  local id="$1" slug="$2"; shift "$SIZEFILE_ARGS"
  mkdir -p "$feat/$id-$slug"; printf '%s\n' "$@" >"$feat/$id-$slug/item.md"
}
sizefile "$ITEM_FILE_M" sized-m 'Title: A medium item' 'Size: M (owner, 2026-12-11)'
out="$(run build ${ITEM_FILE_M})"; rc=$?; check "build: Size M in item.md, no tracker.size, no spec" 1 "$rc"; oneline "item.md M without spec" "$out"
contains "item.md M names the size" "is M" "$out"; contains "item.md M names planning" "/planning ${ITEM_FILE_M}" "$out"
sizefile "$ITEM_FILE_XL" sized-xl 'Size: XL'
out="$(run build ${ITEM_FILE_XL})"; rc=$?; check "build: Size XL in item.md, no spec" 1 "$rc"; contains "item.md XL names planning" "/planning ${ITEM_FILE_XL}" "$out"
sizefile "$ITEM_FILE_L" sized-l 'Size: L (owner, 2026-12-11)'
out="$(run build ${ITEM_FILE_L})"; rc=$?; check "build: Size L in item.md, no spec" 1 "$rc"
sizefile "$ITEM_FILE_S" sized-s 'Size: S (owner, 2026-12-11)'
out="$(run build ${ITEM_FILE_S})"; rc=$?; check "build: Size S in item.md goes straight to build" 0 "$rc"
sizefile "$ITEM_FILE_XS" sized-xs 'Size: XS'
out="$(run build ${ITEM_FILE_XS})"; rc=$?; check "build: Size XS in item.md goes straight to build" 0 "$rc"
sizefile "$ITEM_FILE_NO_SIZE" sized-none 'Title: No size line here' 'Mutation: off (owner, /build, 2026-12-11)'
out="$(run build ${ITEM_FILE_NO_SIZE})"; rc=$?; check "build: item.md without a Size line, no tracker.size" 0 "$rc"
# the Size line can sit below other lines
sizefile "$ITEM_FILE_LATE_SIZE" sized-late 'Title: Size below the title' 'Mutation: on (owner, /build, 2026-12-11)' 'Size: M (owner, 2026-12-11)'
out="$(run build ${ITEM_FILE_LATE_SIZE})"; rc=$?; check "build: Size M below other item.md lines" 1 "$rc"; contains "late M names planning" "/planning ${ITEM_FILE_LATE_SIZE}" "$out"
# M with an approved spec passes; with the spec still in progress it is refused, whatever item.md says
sizefile "$ITEM_FILE_M_APPROVED" sized-approved 'Size: M (owner, 2026-12-11)'; printf 'Spec: approved\n' >"$feat/77-sized-approved/planning-handoff.md"
out="$(run build ${ITEM_FILE_M_APPROVED})"; rc=$?; check "build: Size M in item.md with Spec: approved" 0 "$rc"
sizefile "$ITEM_FILE_M_DRAFT" sized-draft 'Size: M (owner, 2026-12-11)'; printf 'Spec: in progress\n' >"$feat/78-sized-draft/planning-handoff.md"
out="$(run build ${ITEM_FILE_M_DRAFT})"; rc=$?; check "build: Size M in item.md with the spec in progress" 1 "$rc"; contains "draft names planning" "/planning ${ITEM_FILE_M_DRAFT}" "$out"
# item.md wins over tracker.size, both ways (the fake tracker says 60 is M, 62 is S)
sizefile "$ITEM_TRACKER_S" over-s 'Size: L (owner, 2026-12-11)'
out="$(sized build ${ITEM_TRACKER_S})"; rc=$?; check "build: item.md says L, tracker says S: item.md wins" 1 "$rc"; contains "item.md wins: names the item.md size" "is L" "$out"
printf 'S\n' >"$tmp/sizes/79"; sizefile "$ITEM_FILE_M_TRACKER_S" under-m 'Size: M (owner, 2026-12-11)'
out="$(sized build ${ITEM_FILE_M_TRACKER_S})"; rc=$?; check "build: item.md says M, tracker says S: item.md wins" 1 "$rc"
printf 'XL\n' >"$tmp/sizes/80"; sizefile "$ITEM_FILE_S_TRACKER_XL" over-xl 'Size: S (owner, 2026-12-11)'
out="$(sized build ${ITEM_FILE_S_TRACKER_XL})"; rc=$?; check "build: item.md says S, tracker says XL: item.md wins" 0 "$rc"
# a folder with item.md and no Size line falls back to tracker.size
printf 'M\n' >"$tmp/sizes/81"; sizefile "$ITEM_FILE_NO_SIZE_TRACKER_M" fallback 'Title: no size here'
out="$(sized build ${ITEM_FILE_NO_SIZE_TRACKER_M})"; rc=$?; check "build: no Size line in item.md falls back to tracker.size" 1 "$rc"; contains "fallback names planning" "/planning ${ITEM_FILE_NO_SIZE_TRACKER_M}" "$out"
# an agent: size in tracker.size is still skipped, but item.md is read
sizefile "$ITEM_FILE_M_AGENT_TRACKER" agent-skip 'Size: M (owner, 2026-12-11)'
out="$(cd "$repo" && AGENT_KIT_PROJECT="$tmp/agent.json" "$ns" build ${ITEM_FILE_M_AGENT_TRACKER} 2>&1)"; rc=$?; check "build: agent: tracker.size, item.md says M" 1 "$rc"
# an estimate is not a confirmed size: `Size estimate:` is never read here
sizefile "$ITEM_ESTIMATE_M" estimated 'Title: an estimate only' 'Size estimate: M (several slices, 2026-01-02)'
out="$(run build ${ITEM_ESTIMATE_M})"; rc=$?; check "build: an estimated M is not a confirmed M" 0 "$rc"
printf 'M\n' >"$tmp/sizes/$ITEM_ESTIMATE_S_TRACKER_M"; sizefile "$ITEM_ESTIMATE_S_TRACKER_M" est-s 'Size estimate: S (one change, 2026-01-02)'
out="$(sized build ${ITEM_ESTIMATE_S_TRACKER_M})"; rc=$?; check "build: estimate S, tracker M: the tracker decides" 1 "$rc"; contains "estimate S, tracker M names the size" "is M" "$out"
printf 'S\n' >"$tmp/sizes/$ITEM_ESTIMATE_M_TRACKER_S"; sizefile "$ITEM_ESTIMATE_M_TRACKER_S" est-m 'Size estimate: M (several slices, 2026-01-02)'
out="$(sized build ${ITEM_ESTIMATE_M_TRACKER_S})"; rc=$?; check "build: estimate M, tracker S: the tracker decides" 0 "$rc"
# the same folders through the leading slash and #N forms
out="$(run /build '#'"$ITEM_FILE_M")"; rc=$?; check "build: /build #70 reads item.md too" 1 "$rc"

# --- the old names are gone: an old stage name is an unknown stage -------------------------------------------------------------
for pair in final-cut:"$ITEM_NEVER_BUILT" /final-cut:"$ITEM_NEVER_BUILT" storyboard:"$ITEM_NO_HANDOFF" implement:"$ITEM_SPEC_DRAFT" /implement:"$ITEM_SPEC_DRAFT" /storyboard:"$ITEM_NO_HANDOFF"; do
  st="${pair%%:*}"; id="${pair#*:}"
  out="$(run "$st" "$id")"; rc=$?; check "$st $id: unknown stage" "$EXIT_USAGE" "$rc"
  contains "$st: the message says unknown stage" "unknown stage" "$out"
  contains "$st: the message lists the stages" "playtest, build, planning, release" "$out"
done
out="$(run playtest ${ITEM_NEVER_BUILT})"; rc=$?; check "playtest 12: an item never built is refused" 1 "$rc"; contains "playtest ${ITEM_NEVER_BUILT} names /build ${ITEM_NEVER_BUILT}" "/build ${ITEM_NEVER_BUILT}" "$out"
lacks "playtest 12 does not send to /implement" "/implement" "$out"
out="$(run implement ${ITEM_SPEC_DRAFT})"; lacks "an unknown old stage never sends to /storyboard" "/storyboard" "$out"

# A handoff folder with only old file names is not read; the new names decide.
g branch feature/90-old develop
handoff_as() {   # handoff_as FOLDER BRANCH FILE: a handoff file named FILE whose Head is BRANCH's tip
  mkdir -p "$feat/$1"
  printf 'Integration branch: %s\nManual check: none (docs)\nHead: %s\n' "$2" "$(g rev-parse "$2")" >"$feat/$1/$3"
}
handoff_as 90-old feature/90-old final-cut-handoff.md
out="$(run playtest ${ITEM_OLD_HANDOFF_ONLY})"; rc=$?; check "playtest: a folder with only final-cut-handoff.md is not a handoff" 1 "$rc"; oneline "old handoff only" "$out"
contains "playtest: old handoff only names the new file" "playtest-handoff.md" "$out"; contains "playtest: old handoff only sends to /build 90" "/build ${ITEM_OLD_HANDOFF_ONLY}" "$out"
handoff_as 91-new feature/90-old playtest-handoff.md
out="$(run playtest ${ITEM_NEW_HANDOFF_NAME})"; rc=$?; check "playtest: the same folder with the new file name" 0 "$rc"
handoff_as 92-both feature/90-old playtest-handoff.md
printf 'Integration branch: feature/90-old\nManual check: none (docs)\nHead: %s\n' "$(printf 'f%.0s' $(seq "$SHA_REPEATS"))" >"$feat/92-both/final-cut-handoff.md"
out="$(run playtest ${ITEM_BOTH_NEW_CURRENT})"; rc=$?; check "playtest: both file names, the new one is current, the old one is stale" 0 "$rc"
handoff_as 93-both feature/90-old final-cut-handoff.md
printf 'Integration branch: feature/90-old\nManual check: none (docs)\nHead: %s\n' "$(printf 'f%.0s' $(seq "$SHA_REPEATS"))" >"$feat/93-both/playtest-handoff.md"
out="$(run playtest ${ITEM_BOTH_OLD_CURRENT})"; rc=$?; check "playtest: both file names, the new one is stale, the old one is current: the new one decides" 1 "$rc"
# an approved spec in storyboard-handoff.md does not count: an M item with only that file still needs /planning
sizefile "$ITEM_OLD_SPEC_ONLY" old-spec 'Size: M (owner, 2026-12-11)'; printf 'Spec: approved\n' >"$feat/94-old-spec/storyboard-handoff.md"
out="$(run build ${ITEM_OLD_SPEC_ONLY})"; rc=$?; check "build: M item with only an approved storyboard-handoff.md" 1 "$rc"; contains "old approved spec names /planning 94" "/planning ${ITEM_OLD_SPEC_ONLY}" "$out"
mkdir -p "$feat/96-both" "$feat/97-both"
printf 'Spec: approved\n' >"$feat/96-both/planning-handoff.md"; printf 'Spec: in progress\n' >"$feat/96-both/storyboard-handoff.md"
out="$(run build ${ITEM_BOTH_SPECS_NEW_APPROVED})"; rc=$?; check "build: both spec files, the new one is approved" 0 "$rc"
printf 'Spec: in progress\n' >"$feat/97-both/planning-handoff.md"; printf 'Spec: approved\n' >"$feat/97-both/storyboard-handoff.md"
out="$(run build ${ITEM_BOTH_SPECS_NEW_DRAFT})"; rc=$?; check "build: both spec files, the new one is in progress: the new one decides" 1 "$rc"

# --- stages with nothing to check, and bad input ------------------------------------------------------------------------
for s in planning release; do
  out="$(run "$s" ${ITEM_NO_HANDOFF})"; rc=$?; check "$s: nothing to check" 0 "$rc"
done
out="$(run deploy ${ITEM_FEATURE})"; rc=$?; check "unknown stage" "$EXIT_USAGE" "$rc"
contains "unknown stage lists the new commands" "playtest" "$out"; contains "unknown stage lists build" "build" "$out"; contains "unknown stage lists planning" "planning" "$out"; lacks "unknown stage lists no old command" "final-cut" "$out"
out="$(run playtest)"; rc=$?; check "missing N" "$EXIT_USAGE" "$rc"
out="$(run)"; rc=$?; check "no arguments" "$EXIT_USAGE" "$rc"
out="$(DIR="$tmp" run playtest "$ITEM_FEATURE")"; rc=$?; check "outside a git worktree" "$EXIT_USAGE" "$rc"
out="$(run --help)"; rc=$?; check "--help" 0 "$rc"; contains "--help shows usage" "Usage: kit/bin/gates/next-step STAGE N" "$out"

[ "$fails" = 0 ] && echo "next-step: all tests pass"
exit "$fails"
