#!/usr/bin/env bash
# kit/bin/gates/playtest-handoff N: exit 0 when <private_dir>/features/N-*/playtest-handoff.md (main worktree) names an
# integration branch that exists, a Head equal to its tip, a Manual check line, and only .md paths that exist.
# Exit 1 names the first failure; exit 2 is a usage error or a missing folder. Fixture repo and files are made up.
source "$(dirname "$0")/../lib/lib.sh"
readonly EXIT_USAGE=2
readonly SHA_ABBREV=7
readonly ITEM_GATE=12
readonly ITEM_EXTRA_ARG=13
readonly ITEM_TWO_FOLDERS=33
readonly SHA_ONE_SHORT=39
readonly ITEM_ADAPTER_PRIVATE=60
readonly ITEM_NO_FOLDER=99
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
unset AGENT_KIT_PROJECT
fh="$src/kit/bin/gates/playtest-handoff"

repo="$tmp/repo"
git init -q -b main "$repo"
git -C "$repo" config user.email t@example.com; git -C "$repo" config user.name t; git -C "$repo" config commit.gpgsign false
echo one >"$repo/f"; git -C "$repo" add f; git -C "$repo" commit -q -m first
git -C "$repo" checkout -q -b feat/gate; echo two >>"$repo/f"; git -C "$repo" commit -q -am second
tip="$(git -C "$repo" rev-parse feat/gate)"
git -C "$repo" checkout -q main               # HEAD is main: the check must read the named branch, not HEAD
old="$(git -C "$repo" rev-parse main)"
feat="$repo/private/features"; mkdir -p "$feat/12-gate" "$repo/docs"
echo notes >"$repo/docs/note.md"; echo brief >"$feat/12-gate/brief.md"

run() { ( cd "${DIR:-$repo}" && "$fh" "$@" 2>&1 ); }
write() { printf '%s' "$1" >"$feat/12-gate/playtest-handoff.md"; }   # write CONTENT (as is)
good() {   # good [extra line]: a valid handoff, plus an optional extra line
  printf 'Integration branch: feat/gate\nHead: %s\nManual check: open the preview and add a note\n%s\n' "$tip" "${1:-}"
}

# --- exit 0 -------------------------------------------------------------------------------------------------------------------------
write "$(good)"
out="$(run ${ITEM_GATE})"; rc=$?; check "valid handoff" 0 "$rc"
write "$(printf 'Intro\n\nIntegration branch: feat/gate\nHead: %s\nManual check: none\n- Done when 1 in `private/features/12-gate/brief.md`\n' "$tip")"
out="$(run ${ITEM_GATE})"; rc=$?; check "valid handoff, lines in any place, relative .md path that exists" 0 "$rc"
write "$(good 'See `docs/note.md` and `private/features/12-gate/brief.md` and `/nowhere/else.txt` and `pnpm check` and `src/missing.ts`.')"
out="$(run ${ITEM_GATE})"; rc=$?; check "existing .md paths pass; backticked non-.md things are ignored" 0 "$rc"
write "$(good "Absolute: \`$repo/docs/note.md\`")"
out="$(run ${ITEM_GATE})"; rc=$?; check "absolute .md path that exists" 0 "$rc"
write "$(good 'Not backticked: docs/not-there.md')"
out="$(run ${ITEM_GATE})"; rc=$?; check "an unbackticked .md path is not checked" 0 "$rc"

# --- the old file name is gone: final-cut-handoff.md is no longer read -----------------------------------------------------------
oldfile="$feat/12-gate/final-cut-handoff.md"
rm -f "$feat/12-gate/playtest-handoff.md"
good >"$oldfile"
out="$(run ${ITEM_GATE})"; rc=$?; check "only final-cut-handoff.md, valid: not found" 1 "$rc"
contains "old file only: names the new file" "playtest-handoff.md" "$out"; lacks "old file only: does not name the old file" "final-cut-handoff" "$out"
write "$(good)"; printf 'Integration branch: feat/gate\nHead: %s\nManual check: x\n' "$old" >"$oldfile"
out="$(run ${ITEM_GATE})"; rc=$?; check "both file names, the new one is valid: the new one decides" 0 "$rc"
write $'Integration branch: feat/gate\nHead: '"$old"$'\nManual check: x\n'; good >"$oldfile"
out="$(run ${ITEM_GATE})"; rc=$?; check "both file names, the new one is stale: the new one decides" 1 "$rc"
rm -f "$oldfile"

# --- exit 1: first failure named -----------------------------------------------------------------------------------------------------
rm "$feat/12-gate/playtest-handoff.md"
out="$(run ${ITEM_GATE})"; rc=$?; check "no playtest-handoff.md" 1 "$rc"
contains "missing file named" "playtest-handoff.md" "$out"

write $'Head: '"$tip"$'\nManual check: x\n'
out="$(run ${ITEM_GATE})"; rc=$?; check "no Integration branch line" 1 "$rc"
contains "names Integration branch" "Integration branch" "$out"

write $'Integration branch: feat/nowhere\nHead: '"$tip"$'\nManual check: x\n'
out="$(run ${ITEM_GATE})"; rc=$?; check "branch does not exist" 1 "$rc"
contains "names the branch" "feat/nowhere" "$out"
git -C "$repo" update-ref refs/remotes/origin/feat/remote-only "$tip"
write $'Integration branch: feat/remote-only\nHead: '"$tip"$'\nManual check: x\n'
out="$(run ${ITEM_GATE})"; rc=$?; check "a remote-only branch is not a local branch" 1 "$rc"
contains "names the remote-only branch" "feat/remote-only" "$out"

# a revision expression is not a branch name, even when it resolves to the commit that Head names
git -C "$repo" branch moved "$old"; git -C "$repo" update-ref refs/heads/moved "$tip"   # reflog: moved@{1} is $old
[ "$(git -C "$repo" rev-parse 'moved@{1}')" = "$old" ] || { echo "  fixture: moved@{1} is not the old commit"; fails=$((fails+1)); }
for expr in 'feat/gate~1' 'feat/gate^' 'moved@{1}'; do
  write $'Integration branch: '"$expr"$'\nHead: '"$old"$'\nManual check: x\n'
  out="$(run ${ITEM_GATE})"; rc=$?; check "Integration branch is a revision expression: '$expr'" 1 "$rc"
  contains "names '$expr'" "$expr" "$out"
done
write $'Integration branch: moved\nHead: '"$tip"$'\nManual check: x\n'
out="$(run ${ITEM_GATE})"; rc=$?; check "control: the branch itself passes (moved, at its tip)" 0 "$rc"

write $'Integration branch: feat/gate\nManual check: x\n'
out="$(run ${ITEM_GATE})"; rc=$?; check "no Head line" 1 "$rc"
contains "names Head" "Head" "$out"
for bad in "${tip:0:$SHA_ONE_SHORT}" "${tip}0" "$(printf '%s' "$tip" | tr a-f A-F)" "feat/gate" "${tip:0:$SHA_ABBREV}" "not-a-sha"; do
  write $'Integration branch: feat/gate\nHead: '"$bad"$'\nManual check: x\n'
  out="$(run ${ITEM_GATE})"; rc=$?; check "Head is not a 40-hex sha: '$bad'" 1 "$rc"
done

write $'Integration branch: feat/gate\nHead: '"$old"$'\nManual check: x\n'
out="$(run ${ITEM_GATE})"; rc=$?; check "branch moved: Head is not the tip" 1 "$rc"
contains "moved: prints the Head sha" "$old" "$out"
contains "moved: prints the tip sha" "$tip" "$out"

write $'Integration branch: feat/gate\nHead: '"$tip"$'\n'
out="$(run ${ITEM_GATE})"; rc=$?; check "no Manual check line" 1 "$rc"
contains "names Manual check" "Manual check" "$out"
write $'Integration branch: feat/gate\nHead: '"$tip"$'\nManual check\n'
out="$(run ${ITEM_GATE})"; rc=$?; check "Manual check without a colon is not the line" 1 "$rc"

write "$(good 'Plans: `docs/missing-plan.md`')"
out="$(run ${ITEM_GATE})"; rc=$?; check "a backticked .md path that does not exist" 1 "$rc"
contains "names the missing path" "docs/missing-plan.md" "$out"
write "$(good 'Plans: `docs/note.md` `docs/gone-1.md` `docs/gone-2.md`')"
out="$(run ${ITEM_GATE})"; rc=$?; check "second of three paths missing" 1 "$rc"
contains "names the first missing path" "docs/gone-1.md" "$out"
write "$(good 'Plans: `/nonexistent-absolute/path.md`')"
out="$(run ${ITEM_GATE})"; rc=$?; check "a backticked absolute .md path that does not exist" 1 "$rc"
contains "names the absolute path" "/nonexistent-absolute/path.md" "$out"

# the first failure wins: moved Head comes before a missing .md path (the order of the brief's list)
write $'Integration branch: feat/gate\nHead: '"$old"$'\nManual check: x\n`docs/missing-plan.md`\n'
out="$(run ${ITEM_GATE})"; rc=$?; check "moved Head and a missing path" 1 "$rc"
contains "reports the moved Head first" "$old" "$out"
lacks "does not get to the missing path" "docs/missing-plan.md" "$out"

# --- the branch tip is Head, or Head plus merges whose other parents are in the local dev branch ------------------------------
# An item landed on the dev branch (local, not pushed) after the handoff, and `catch-up` merged it into the integration branch:
# the handoff's Head is the tip before that merge. Own work after Head still sends the item back.
cm() { echo "$1" >"$repo/$1.txt"; git -C "$repo" add "$1.txt"; git -C "$repo" commit -q -m "$1"; }   # cm NAME: a commit on the checked out branch
mg() { git -C "$repo" merge -q --no-ff --no-edit "$1" >/dev/null 2>&1; }                           # mg BRANCH: merge into the checked out branch
git -C "$repo" branch feat/sync feat/gate
git -C "$repo" checkout -q main; cm landed1                                    # the dev branch (default: main) moves on
git -C "$repo" checkout -q feat/sync; mg main; sync1="$(git -C "$repo" rev-parse HEAD)"
git -C "$repo" checkout -q main
sync_h() { printf 'Integration branch: %s\nHead: %s\nManual check: x\n' "$1" "$2" >"$feat/12-gate/playtest-handoff.md"; }   # sync_h BRANCH HEAD
sync_h feat/sync "$tip"
out="$(run ${ITEM_GATE})"; rc=$?; check "tip is Head plus a merge of the local dev branch" 0 "$rc"
sync_h feat/sync "$sync1"
out="$(run ${ITEM_GATE})"; rc=$?; check "control: Head is the tip itself" 0 "$rc"
git -C "$repo" checkout -q main; cm landed2
git -C "$repo" checkout -q feat/sync; mg main
out="$(sync_h feat/sync "$tip"; run ${ITEM_GATE})"; rc=$?; check "Head plus two merges of the local dev branch" 0 "$rc"
out="$(sync_h feat/sync "$sync1"; run ${ITEM_GATE})"; rc=$?; check "Head is the first merge, a second merge came after" 0 "$rc"
# own work after the merge: not allowed
cm own-after-merge; git -C "$repo" checkout -q main
out="$(sync_h feat/sync "$tip"; run ${ITEM_GATE})"; rc=$?; check "own commit after the merges sends the item back" 1 "$rc"
contains "own commit: says the branch moved" "moved" "$out"
# a merge of a branch that is in no dev branch: not allowed
git -C "$repo" branch feat/stray feat/gate; git -C "$repo" checkout -q -b stray-src feat/gate; cm stray1; git -C "$repo" checkout -q feat/stray; mg stray-src; git -C "$repo" checkout -q main
out="$(sync_h feat/stray "$tip"; run ${ITEM_GATE})"; rc=$?; check "a merge of a commit that is not in the local dev branch" 1 "$rc"
contains "stray merge: says the branch moved" "moved" "$out"
# own work first, then a good merge: the commit after Head is not a merge
git -C "$repo" branch feat/mixed feat/gate; git -C "$repo" checkout -q feat/mixed; cm mixed-own; mixed1="$(git -C "$repo" rev-parse HEAD)"; mg main; git -C "$repo" checkout -q main
out="$(sync_h feat/mixed "$tip"; run ${ITEM_GATE})"; rc=$?; check "own commit first, then a merge: not allowed" 1 "$rc"
out="$(sync_h feat/mixed "$mixed1"; run ${ITEM_GATE})"; rc=$?; check "Head after the own commit, then the merge: allowed" 0 "$rc"
# the dev branch from the adapter
git -C "$repo" branch devx feat/gate; git -C "$repo" checkout -q devx; cm devx1
git -C "$repo" checkout -q -b feat/adapter feat/gate; mg devx; git -C "$repo" checkout -q main
out="$(sync_h feat/adapter "$tip"; run ${ITEM_GATE})"; rc=$?; check "devx1 is not in main, the default dev branch" 1 "$rc"
printf '{"environments": {"dev": {"branch": "devx"}}}\n' >"$tmp/devx.json"
out="$(sync_h feat/adapter "$tip"; AGENT_KIT_PROJECT="$tmp/devx.json" run ${ITEM_GATE})"; rc=$?; check "environments.dev.branch names the local dev branch" 0 "$rc"
sync_h feat/gate "$tip"
out="$(run ${ITEM_GATE})"; rc=$?; check "control: the original handoff is valid again" 0 "$rc"

# --- exit 2: usage and folders ----------------------------------------------------------------------------------------------------
out="$(run)"; rc=$?; check "no argument" "$EXIT_USAGE" "$rc"; [ -n "$out" ] || { echo "  no argument: no message"; fails=$((fails+1)); }
out="$(run ${ITEM_GATE} ${ITEM_EXTRA_ARG})"; rc=$?; check "two arguments" "$EXIT_USAGE" "$rc"
out="$(run "")"; rc=$?; check "empty argument" "$EXIT_USAGE" "$rc"
out="$(run ${ITEM_NO_FOLDER})"; rc=$?; check "no folder matches" "$EXIT_USAGE" "$rc"; [ -n "$out" ] || { echo "  no folder: no message"; fails=$((fails+1)); }
mkdir -p "$feat/123-other"; cp "$feat/12-gate/brief.md" "$feat/123-other/brief.md"
out="$(run 1)"; rc=$?; check "1 does not match 12-gate or 123-other" "$EXIT_USAGE" "$rc"
mkdir -p "$feat/33-a" "$feat/33-b"
out="$(run ${ITEM_TWO_FOLDERS})"; rc=$?; check "two folders match 33-*" "$EXIT_USAGE" "$rc"
# the same lookup as spec-approved: 12 does not match 123-other (12-gate alone is found)
write "$(good)"
out="$(run ${ITEM_GATE})"; rc=$?; check "12 never matches 123-other" 0 "$rc"
out="$(DIR="$tmp" run ${ITEM_GATE})"; rc=$?; check "not in a git worktree" "$EXIT_USAGE" "$rc"; [ -n "$out" ] || { echo "  not a worktree: no message"; fails=$((fails+1)); }

# --- linked worktree and private_dir ------------------------------------------------------------------------------------------------
git -C "$repo" worktree add -q --detach "$tmp/wt" main
out="$(DIR="$tmp/wt" run ${ITEM_GATE})"; rc=$?; check "linked worktree reads the main worktree's folder and paths" 0 "$rc"
write "$(good 'Plans: `docs/note.md`')"
mkdir -p "$tmp/wt/docs"; rm -f "$tmp/wt/docs/note.md"
out="$(DIR="$tmp/wt" run ${ITEM_GATE})"; rc=$?; check "relative .md path counts from the main worktree, not the cwd" 0 "$rc"
echo only-here >"$tmp/wt/docs/linked-only.md"
write "$(good 'Plans: `docs/linked-only.md`')"
out="$(DIR="$tmp/wt" run ${ITEM_GATE})"; rc=$?; check "a path that exists only in the linked worktree does not count" 1 "$rc"

mkdir -p "$repo/handoffs/features/60-custom"
write "$(good)"; cp "$feat/12-gate/playtest-handoff.md" "$repo/handoffs/features/60-custom/"
out="$(run ${ITEM_ADAPTER_PRIVATE})"; rc=$?; check "default private/ has no 60-*" "$EXIT_USAGE" "$rc"
printf '{"private_dir": "handoffs"}\n' >"$tmp/adapter.json"; export AGENT_KIT_PROJECT="$tmp/adapter.json"
out="$(run ${ITEM_ADAPTER_PRIVATE})"; rc=$?; check "private_dir from the adapter" 0 "$rc"
out="$(run ${ITEM_GATE})"; rc=$?; check "with private_dir set, private/features is not read" "$EXIT_USAGE" "$rc"

# --- missing jq is exit 2 (an adapter is present, so the script has a reason to need jq) -----------------------------------
printf '{"check": "true"}\n' >"$tmp/adapter.json"
nojq="$tmp/nojq"; nojq_bin "$nojq"
out="$(cd "$repo" && PATH="$nojq" "$fh" ${ITEM_GATE} 2>&1)"; rc=$?; check "jq missing" "$EXIT_USAGE" "$rc"
contains "jq missing says jq" "jq" "$out"

exit "$fails"
