#!/usr/bin/env bash
# kit/templates/project/land.sh: the land script a project copies. Fixture repos and the fake playtest-verdict are made up.
#
# Interface these tests fix (the builder implements exactly this):
#   land.sh [--item N] [--push]       run from the branch to land, in a linked worktree of the project; run by `bash`.
#   Dev branch: agent-kit.json `environments.dev.branch`, else `main`. The adapter is found as `project_config` in kit/bin/lib.sh
#     finds it: `$AGENT_KIT_PROJECT` when it names a file, else `<git toplevel>/agent-kit.json`, else
#     `<main folder>/private/agent-kit.json` (the folder `private`, whatever `private_dir` says).
#   private_dir: agent-kit.json `private_dir`, else `private`. Handoff folder: `<main folder>/<private_dir>/features/<N>-*/`,
#     which must hold `playtest.md`. N comes from the branch name `feature/<N>-<slug>`, or from `--item N`.
#     An item id is any string of letters, digits, `.`, `_` and `-` (`12`, `ABC-12`); an id with a space or a slash (`a b`, `../x`)
#     is exit 2 naming `--item`, before the verdict. Folders are `<id>-*` as given.
#     Exactly one folder may match `<N>-*` (`1-*` never matches `12-x`).
#   Verdict tool: `$CLAUDE_CONFIG_DIR/kit-bin/gates/playtest-verdict`, else `$HOME/.claude/kit-bin/gates/playtest-verdict`. Called once,
#     as `playtest-verdict --rev <sha> <path of playtest.md>`, where <sha> is the branch tip, read before the call. The merge
#     takes exactly that sha, even when the branch moved during the call. The output says which kit-bin was used.
#   Then, in the main folder: `git merge --no-ff <sha>` into the dev branch (hooks run; no --no-verify). The main folder must
#     be clean (ignored files do not count) and on the dev branch. A conflict: `git merge --abort`, exit 1, dev untouched.
#   Pushes only with `--push` (to origin, plain `git push origin <dev>`, never force). A failed push leaves the local merge and
#     exits 1 with a message that says the merge is local. No remote and no `--push`: just the local merge, exit 0.
#   Never: checkout, reset, stash or clean in the main folder; deleting a branch, ref or force.
# The landing goes through catch-up, which the sections below follow: without AGENT_KIT_CATCH_UP in the environment, after the verdict passed, land.sh
#   runs `catch-up <dev> --land noff --item <N>` from `<kit-bin>/catch-up` (the kit-bin that holds playtest-verdict): it merges the dev
#   branch into the branch, takes the land lock, checks, makes the no-ff merge with the `Refs:` trailer, follows a main folder that
#   has uncommitted files per file (so such a folder no longer refuses the land), and removes the landed work worktree (the branch
#   stays). catch-up's non-zero exit is land.sh's non-zero exit (a conflict: 3). With AGENT_KIT_CATCH_UP set (catch-up already merged,
#   locked and checked, and called land.sh as the project's `land` command) land.sh only gates and merges: it does not
#   call catch-up again. A main folder on another branch than the dev branch still refuses (exit 1, names the dev branch).
#   Exit 0: landed. Exit 1: refused or failed after looking (verdict exit 1 or 2, dirty main folder, main folder on another
#     branch, conflict, rejected push). Exit 2: it could not decide (no kit-bin, no playtest.md, several matching folders,
#     N not derivable, bad arguments, run from the dev branch). Each prints a one-line reason that names the thing: the
#     verdict's own line for exit 1 from the verdict, `playtest-verdict` for no kit-bin, `playtest.md` for no file, both
#     folder names for several, `--item` for N not derivable, `dirty` for a dirty main folder, the dev branch name for the
#     wrong branch, `push` and `local` for a failed push.
source "$(dirname "$0")/../lib/lib.sh"
readonly EXIT_USAGE=2
readonly ITEM_LANDED=12
readonly WANT_PARENT_FIELDS=2
readonly EXIT_CATCHUP_THREE=3
readonly EXIT_CATCHUP_FOUR=4
readonly SHIM_PART=5
readonly CR_TITLE='feat: add the feature'
readonly TITLE_LANDED="$CR_TITLE (#$ITEM_LANDED)"   # the landing title ends with the task id
readonly TITLE_LANDED_KEY="$CR_TITLE (ABC-12)"
readonly HOST_CR_NUMBER=42
readonly HOST_EXIT_NONE=3
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
unset AGENT_KIT_PROJECT CLAUDE_CONFIG_DIR
land="$src/kit/templates/project/land.sh"

is() { [ "$2" = "$3" ] || { echo "  $1: expected '$2', got '$3'"; fails=$((fails+1)); }; }   # is LABEL EXPECTED ACTUAL

# A fake playtest-verdict: logs "<its own path> <args>", can commit on a branch while it runs, exits $FAKE_VERDICT_RC (default 0).
fake_profile() {   # fake_profile DIR: DIR/kit-bin/gates/playtest-verdict
  mkdir -p "$1/kit-bin"
  local f n   # land.sh calls catch-up from the same kit-bin, and catch-up needs its sibling tools; only the verdict is fake
  for f in "$src"/kit/bin/*; do n="$(basename "$f")"; if [ -d "$f" ]; then mkdir -p "$1/kit-bin/$n"; for g in "$f"/*; do m="$(basename "$g")"; [ "$m" = playtest-verdict ] || ln -sf "$g" "$1/kit-bin/$n/$m"; done; else ln -sf "$f" "$1/kit-bin/$n"; fi; done
  cat >"$1/kit-bin/gates/playtest-verdict" <<'EOF'
#!/usr/bin/env bash
printf '%s %s\n' "$0" "$*" >>"$FAKE_VERDICT_LOG"
if [ -n "${FAKE_VERDICT_COMMIT:-}" ]; then
  echo late >"$FAKE_VERDICT_COMMIT/late.txt"
  git -C "$FAKE_VERDICT_COMMIT" add late.txt && git -C "$FAKE_VERDICT_COMMIT" commit -q -m late
fi
rc="${FAKE_VERDICT_RC:-0}"
[ "$rc" = 0 ] || echo "playtest-verdict: not ready: the fake says no"
exit "$rc"
EOF
  chmod +x "$1/kit-bin/gates/playtest-verdict"
}
profile="$tmp/profile"; fake_profile "$profile"
export FAKE_VERDICT_LOG="$tmp/verdict.log"

# mkfix NAME [DEV] [PRIV]: a project in $tmp/NAME. Sets M (main folder, on DEV), W (linked worktree on feature/12-thing, one
# commit ahead), R (bare origin, DEV pushed), SHA (the feature tip), OLD (the dev tip). DEV other than main, or PRIV other than
# private, is set in a checked-in agent-kit.json. The handoff folder 12-thing/playtest.md exists and is gitignored.
mkfix() {
  local name="$1" dev="${2:-main}" priv="${3:-private}"
  M="$tmp/$name/main"; W="$tmp/$name/wt"; R="$tmp/$name/remote.git"
  mkdir -p "$tmp/$name"
  git init -q -b "$dev" "$M"
  git -C "$M" config user.email t@example.com; git -C "$M" config user.name t; git -C "$M" config commit.gpgsign false
  printf '%s/\n' "$priv" >"$M/.gitignore"
  if [ -z "${NOADAPTER:-}" ] && { [ "$dev" != main ] || [ "$priv" != private ]; }; then
    jq -n --arg d "$dev" --arg p "$priv" '{environments: {dev: {branch: $d}}, private_dir: $p}' >"$M/agent-kit.json"
  fi
  printf 'one\ntwo\nthree\n' >"$M/base.txt"; printf 'a\nb\nc\n' >"$M/conflict.txt"
  git -C "$M" add -A; git -C "$M" commit -q -m base
  git init -q --bare "$R"; git -C "$M" remote add origin "$R"; git -C "$M" push -q origin "$dev" 2>/dev/null
  git -C "$M" worktree add -q -b feature/12-thing "$W"
  echo f >"$W/feature.txt"; git -C "$W" add feature.txt; git -C "$W" commit -q -m "feature work"
  SHA="$(git -C "$W" rev-parse HEAD)"; OLD="$(git -C "$M" rev-parse "$dev")"
  mkdir -p "$M/$priv/features/12-thing"; printf '%s\n\n## Why\n\nThe feature is missing.\n\n## What changes\n\n- The feature exists.\n' "$CR_TITLE" >"$M/$priv/features/12-thing/change-request.md"
  printf '# Playtest\n\nHead: %s\nVerdict: ready\n' "$SHA" >"$M/$priv/features/12-thing/playtest.md"
  HOOKLOG="$tmp/$name/hook.log"
  printf '#!/bin/sh\necho merge-hook-ran >>"%s"\n' "$HOOKLOG" >"$M/.git/hooks/pre-merge-commit"; chmod +x "$M/.git/hooks/pre-merge-commit"
  printf '#!/bin/sh\necho "$(head -n 1 "$1")" >>"%s.msg"\n' "$HOOKLOG" >"$M/.git/hooks/commit-msg"; chmod +x "$M/.git/hooks/commit-msg"
  : >"$FAKE_VERDICT_LOG"
}
# mkpriv NAME BRANCH ADAPTER_DEV [PRIV]: like mkfix NAME BRANCH PRIV, but nothing is checked in. The adapter is the untracked
# $M/private/agent-kit.json (kept out of the status by .git/info/exclude), saying dev ADAPTER_DEV and private_dir PRIV.
mkpriv() {
  local name="$1" branch="$2" adev="$3" priv="${4:-private}"
  NOADAPTER=1 mkfix "$name" "$branch" "$priv"
  mkdir -p "$M/private"; echo 'private/' >>"$M/.git/info/exclude"
  jq -n --arg d "$adev" --arg p "$priv" '{environments: {dev: {branch: $d}}, private_dir: $p}' >"$M/private/agent-kit.json"
}
# runland DIR [ARGS]: land.sh from DIR with the fake profile; output and exit status as for a command.
runland() { local d="$1"; shift; ( cd "$d" && CLAUDE_CONFIG_DIR="${PROFILE:-$profile}" bash "$land" "$@" 2>&1 ); }
holds() { local l="$1"; shift; "$@"; check "$l" 0 "$?"; }   # holds LABEL CMD...: the command succeeds
tip() { git -C "$M" rev-parse "$1"; }
# sq LABEL DEV COMMIT: DEV's tip is one squash commit (one parent) whose tree is COMMIT's tree.
sq() {
  local nwords; nwords="$(git -C "$M" rev-list --parents -n 1 "$2" | wc -w | tr -d ' ')"
  is "$1: one parent" "$WANT_PARENT_FIELDS" "$nwords"
  is "$1: the tree is the landed tree" "$(git -C "$M" rev-parse "$3^{tree}")" "$(git -C "$M" rev-parse "$2^{tree}")"
}
remote_refs() { git -C "$R" for-each-ref; }

[ -f "$land" ] || { echo "  land.sh: $land does not exist"; fails=$((fails+1)); }
[ -x "$land" ] || { echo "  land.sh: $land is not executable"; fails=$((fails+1)); }

# --- verdict passes: a no-ff merge of exactly the branch tip, nothing pushed, nothing deleted --------------------------------------
mkfix pass develop
refs_before="$(remote_refs)"
out="$(runland "$W")"; rc=$?; check "verdict pass" 0 "$rc"
sq "pass: dev tip is one squash commit" develop "$SHA"
is "pass: its parent is the old dev tip" "$OLD" "$(tip develop^)"
is "pass: the subject is the change request's title and the task id" "$TITLE_LANDED" "$(git -C "$M" log -1 --format=%s develop)"
contains "pass: the body is the change request's Why and What changes" "The feature exists." "$(git -C "$M" log -1 --format=%b develop)"
( cd "$M" && "$src/kit/bin/landing/landing-message" --check develop --item "$ITEM_LANDED" >/dev/null ); check "pass: the landing passes landing-message --check" 0 "$?"
git -C "$M" merge-base --is-ancestor "$SHA" develop; check "pass: the branch tip is not an ancestor of dev (a squash)" 1 "$?"
is "pass: main folder still on dev" develop "$(git -C "$M" symbolic-ref --short HEAD)"
is "pass: main folder clean" "" "$(git -C "$M" status --porcelain)"
is "pass: nothing pushed without --push" "$refs_before" "$(remote_refs)"
git -C "$M" rev-parse --verify -q feature/12-thing >/dev/null; check "pass: feature branch kept" 0 "$?"
lacks "pass: catch-up removed the landed work worktree" "$W" "$(git -C "$M" worktree list)"
is "pass: no stash made" "" "$(git -C "$M" stash list)"
log="$(cat "$FAKE_VERDICT_LOG")"
contains "pass: verdict got --rev and the branch tip" "--rev $SHA" "$log"
is "pass: the merge carries the Refs trailer" "#${ITEM_LANDED}" "$(git -C "$M" log -1 --format='%(trailers:key=Refs,valueonly)' develop | tr -d '\n')"
( cd "$M" && "$src/kit/bin/landing/landed-refs" "$ITEM_LANDED" develop >/dev/null ); check "pass: landed-refs finds the landing" 0 "$?"
contains "pass: verdict got the handoff playtest.md" "$M/private/features/12-thing/playtest.md" "$log"
is "pass: verdict called once" 1 "$(wc -l <"$FAKE_VERDICT_LOG" | tr -d ' ')"
contains "pass: output says which kit-bin it used" "$profile/kit-bin" "$out"
# the project's commit-msg hook saw the landing message; pre-merge-commit did not run (catch-up ran the check on this tree)
is "pass: the commit-msg hook ran once, on the landing message" "$TITLE_LANDED" "$(cat "$HOOKLOG.msg")"
holds "pass: no pre-merge-commit hook ran for the squash commit" [ ! -s "$HOOKLOG" ]

# --- a project's commit-msg hook that refuses: nothing lands; one that edits the message: the edit lands ----------------------------
mkfix hookrefuse develop
printf '#!/bin/sh\necho "commit-msg hook: not this message" >&2\nexit 1\n' >"$M/.git/hooks/commit-msg"
out="$(runland "$W")"; rc=$?; check "a refusing commit-msg hook" 1 "$rc"
contains "refusing hook: its output is shown" "commit-msg hook: not this message" "$out"
is "refusing hook: dev is unmoved" "$OLD" "$(tip develop)"
mkfix hookedit develop
printf '#!/bin/sh\nprintf "Reviewed-by: Hook <h@example.org>\\n" >>"$1"\n' >"$M/.git/hooks/commit-msg"
out="$(runland "$W")"; rc=$?; check "an editing commit-msg hook" 0 "$rc"
contains "editing hook: the edit is in the landed message" "Reviewed-by: Hook <h@example.org>" "$(git -C "$M" log -1 --format=%B develop)"
is "editing hook: the Refs trailer is still read" "#${ITEM_LANDED}" "$(git -C "$M" log -1 --format='%(trailers:key=Refs,valueonly)' develop | tr -d '\n')"

# --- --push: the same, then plain push of the dev branch -----------------------------------------------------------------------------
mkfix push develop
out="$(runland "$W" --push)"; rc=$?; check "--push" 0 "$rc"
is "--push: remote dev is the merge" "$(tip develop)" "$(git -C "$R" rev-parse develop)"
is "--push: remote has only the dev branch" "refs/heads/develop" "$(git -C "$R" for-each-ref --format='%(refname)')"

# --- defaults: dev branch main, private_dir private (no agent-kit.json) --------------------------------------------------------------
mkfix defaults
out="$(runland "$W")"; rc=$?; check "defaults: dev main" 0 "$rc"
sq "defaults: main got the merge of the branch tip" main "$SHA"

# --- private_dir from the adapter ------------------------------------------------------------------------------------------------------
mkfix priv develop notes
out="$(runland "$W")"; rc=$?; check "private_dir notes" 0 "$rc"
contains "private_dir: verdict got the file under notes/" "$M/notes/features/12-thing/playtest.md" "$(cat "$FAKE_VERDICT_LOG")"

# --- where the verdict tool is found -----------------------------------------------------------------------------------------------------
mkfix homefallback develop
fake_profile "$HOME/.claude"
out="$(cd "$W" && env -u CLAUDE_CONFIG_DIR bash "$land" 2>&1)"; rc=$?; check "no CLAUDE_CONFIG_DIR: \$HOME/.claude/kit-bin" 0 "$rc"
contains "home fallback: the verdict ran from \$HOME/.claude" "$HOME/.claude/kit-bin/gates/playtest-verdict" "$(cat "$FAKE_VERDICT_LOG")"
contains "home fallback: output names it" "$HOME/.claude/kit-bin" "$out"
mkfix bothprofiles develop
out="$(runland "$W")"; rc=$?; check "both exist" 0 "$rc"
contains "CLAUDE_CONFIG_DIR wins" "$profile/kit-bin/gates/playtest-verdict" "$(cat "$FAKE_VERDICT_LOG")"
lacks "CLAUDE_CONFIG_DIR wins: home one not called" "$HOME/.claude/kit-bin" "$(cat "$FAKE_VERDICT_LOG")"
rm -rf "$HOME/.claude"

mkfix nokitbin develop
PROFILE="$tmp/emptyprofile"; mkdir -p "$PROFILE"
out="$(PROFILE="$PROFILE" runland "$W")"; rc=$?; check "no kit-bin anywhere: fails closed" "$EXIT_USAGE" "$rc"
contains "no kit-bin: names playtest-verdict" "playtest-verdict" "$out"
is "no kit-bin: dev untouched" "$OLD" "$(tip develop)"
unset PROFILE

# --- the verdict refuses -----------------------------------------------------------------------------------------------------------------
for vrc in 1 "$EXIT_USAGE"; do
  mkfix "verdict$vrc" develop
  refs_before="$(remote_refs)"
  out="$(FAKE_VERDICT_RC=$vrc runland "$W" --push)"; rc=$?; check "verdict exit $vrc" 1 "$rc"
  contains "verdict exit $vrc: its line is relayed" "not ready" "$out"
  is "verdict exit $vrc: dev untouched" "$OLD" "$(tip develop)"
  is "verdict exit $vrc: nothing pushed" "$refs_before" "$(remote_refs)"
  is "verdict exit $vrc: main folder clean" "" "$(git -C "$M" status --porcelain)"
done

# --- the real playtest-verdict: a commit after the verdict is refused (it is not a merge, so the verdict does not cover it) ----------
real="$tmp/realprofile"; mkdir -p "$real"; ln -s "$src/kit/bin" "$real/kit-bin"
mkfix real develop
out="$(PROFILE="$real" runland "$W")"; rc=$?; check "real verdict, Head is the tip" 0 "$rc"
sq "real verdict: merged the branch tip" develop "$SHA"
mkfix realafter develop
echo more >"$W/more.txt"; git -C "$W" add more.txt; git -C "$W" commit -q -m "after the verdict"
out="$(PROFILE="$real" runland "$W")"; rc=$?; check "real verdict, commit after Head" 1 "$rc"
is "real verdict, commit after Head: dev untouched" "$OLD" "$(tip develop)"
mkfix realno develop
printf '# Playtest\n\nHead: %s\nVerdict: not ready\n' "$SHA" >"$M/private/features/12-thing/playtest.md"
out="$(PROFILE="$real" runland "$W")"; rc=$?; check "real verdict, not ready" 1 "$rc"
is "real verdict, not ready: dev untouched" "$OLD" "$(tip develop)"

# --- a commit that lands on the branch while the verdict runs is not merged (in gate-and-merge mode, AGENT_KIT_CATCH_UP set) ----
# Without the variable, catch-up lands the branch tip as it is when catch-up reads it, after the verdict; that window is catch-up's.
mkfix late develop
out="$(AGENT_KIT_CATCH_UP=1 FAKE_VERDICT_COMMIT="$W" runland "$W")"; rc=$?; check "branch moves during the verdict (AGENT_KIT_CATCH_UP set)" 0 "$rc"
sq "late commit: the merge took exactly the sha the verdict saw" develop "$SHA"
git -C "$M" merge-base --is-ancestor "$(git -C "$W" rev-parse HEAD)" develop; check "late commit: the new tip is not on dev" 1 "$?"

# --- land.sh hands the landing to catch-up, unless catch-up already ran ------------------------------------------------------
# A stub catch-up (everything else in the profile is real, the verdict is the fake) logs how it was called and never lands.
stub="$tmp/stubprofile"; fake_profile "$stub"; rm -f "$stub/kit-bin/landing/catch-up"
cat >"$stub/kit-bin/landing/catch-up" <<'EOF'
#!/usr/bin/env bash
printf 'AGENT_KIT_CATCH_UP=%s verdicts-so-far=%s cwd=%s args=%s\n' "${AGENT_KIT_CATCH_UP:-}" "$(wc -l <"$FAKE_VERDICT_LOG" | tr -d ' ')" "$PWD" "$*" >>"$FAKE_CATCHUP_LOG"
while [ $# -gt 0 ]; do if [ "$1" = --message-file ]; then cp "$2" "$FAKE_CATCHUP_MSG"; fi; shift; done
[ "${FAKE_CATCHUP_RC:-0}" = 0 ] || echo "catch-up: the stub says no"
exit "${FAKE_CATCHUP_RC:-0}"
EOF
chmod +x "$stub/kit-bin/landing/catch-up"
export FAKE_CATCHUP_LOG="$tmp/catchup.log" FAKE_CATCHUP_MSG="$tmp/catchup.msg"

mkfix handover develop
: >"$FAKE_CATCHUP_LOG"
out="$(PROFILE="$stub" runland "$W")"; rc=$?
is "handover: catch-up is called once" 1 "$(wc -l <"$FAKE_CATCHUP_LOG" | tr -d ' ')"
cu="$(cat "$FAKE_CATCHUP_LOG")"
contains "handover: the target is the dev branch" "args=develop " "$cu"
contains "handover: --land squash" "--land squash" "$cu"
contains "handover: the message file is handed over" "--message-file " "$cu"
is "handover: the message file holds the change request as landing-message composes it" "$TITLE_LANDED

The feature is missing.

- The feature exists.

Refs: #${ITEM_LANDED}" "$(cat "$FAKE_CATCHUP_MSG")"
contains "handover: the item" "--item ${ITEM_LANDED}" "$cu"
contains "handover: run from the work worktree" "cwd=$W " "$cu"
contains "handover: the verdict ran before catch-up" "verdicts-so-far=1 " "$cu"
lacks "handover: catch-up is not told it already ran" "AGENT_KIT_CATCH_UP=1" "$cu"
is "handover: land.sh made no merge of its own" "$OLD" "$(tip develop)"
mkfix handoverfail develop
: >"$FAKE_CATCHUP_LOG"
for crc in 1 "$EXIT_CATCHUP_THREE" "$EXIT_CATCHUP_FOUR"; do
  out="$(FAKE_CATCHUP_RC=$crc PROFILE="$stub" runland "$W")"; rc=$?
  is "handover: catch-up exit $crc is a failure" 1 "$([ "$rc" -ne 0 ] && echo 1 || echo 0)"
  contains "handover: catch-up exit $crc: its line is relayed" "the stub says no" "$out"
done
is "handover: nothing landed after a failed catch-up" "$OLD" "$(tip develop)"
mkfix handoverrefused develop
: >"$FAKE_CATCHUP_LOG"
out="$(FAKE_VERDICT_RC=1 PROFILE="$stub" runland "$W")"; rc=$?; check "handover: a refusing verdict" 1 "$rc"
is "handover: catch-up is not called after a refusing verdict" "" "$(cat "$FAKE_CATCHUP_LOG")"

# No change request, or a message landing-message refuses: land.sh stops before catch-up, and says what is missing.
mkfix nocr develop
rm "$M/private/features/12-thing/change-request.md"; : >"$FAKE_CATCHUP_LOG"
out="$(PROFILE="$stub" runland "$W")"; rc=$?; check "no change request anywhere" 1 "$rc"
contains "no change request: it names change-request.md" "change-request.md" "$out"
contains "no change request: it names the format" "Conventional Commits header" "$out"
contains "no change request: it says the blank line" "a blank line" "$out"
contains "no change request: it says Why and What changes" "Why and What changes" "$out"
is "no change request: catch-up is not called" "" "$(cat "$FAKE_CATCHUP_LOG")"
is "no change request: dev untouched" "$OLD" "$(tip develop)"
badcr() {   # badcr NAME TEXT: the change request text is TEXT; catch-up is a stub that must not be called
  mkfix "$1" develop; : >"$FAKE_CATCHUP_LOG"
  printf '%b' "$2" >"$M/private/features/12-thing/change-request.md"
  out="$(PROFILE="$stub" runland "$W")"; rc=$?
}
badcr badtitle 'add the feature\n\n## Why\n\nBecause.\n'
check "a title that is not Conventional Commits" 1 "$rc"; contains "bad title: landing-message's line is shown" "Conventional Commits" "$out"
is "bad title: catch-up is not called" "" "$(cat "$FAKE_CATCHUP_LOG")"; is "bad title: dev untouched" "$OLD" "$(tip develop)"
badcr nobody 'feat: add the feature\n'
check "a title and no description" 1 "$rc"; contains "no description: landing-message's line is shown" "no description" "$out"
is "no description: catch-up is not called" "" "$(cat "$FAKE_CATCHUP_LOG")"; is "no description: dev untouched" "$OLD" "$(tip develop)"
# the code host gives the change request: its text wins over the handoff file
mkfix hostcr develop
jq -nc '{title: "fix: the host title", body: "## Why\n\nHost why.\n\n## What changes\n\n- Host change.\n", head: "x", base: "develop"}' >"$tmp/hostsnap.json"
printf '#!/bin/sh\ncase "$1" in find) echo %s ;; snapshot) cat "%s" ;; *) exit %s ;; esac\n' "$HOST_CR_NUMBER" "$tmp/hostsnap.json" "$HOST_EXIT_NONE" >"$tmp/hostdriver.sh"
jq -n --arg d "sh $tmp/hostdriver.sh" '{environments: {dev: {branch: "develop"}}, code_host: {driver: $d}}' >"$tmp/hostadapter.json"
out="$(AGENT_KIT_PROJECT="$tmp/hostadapter.json" PROFILE="$real" runland "$W")"; rc=$?; check "the code host gives the change request" 0 "$rc"
is "host change request: its title is the subject" "fix: the host title (#$ITEM_LANDED)" "$(git -C "$M" log -1 --format=%s develop)"
contains "host change request: its text is the body" "Host change." "$(git -C "$M" log -1 --format=%b develop)"
mkfix hostbroken develop
cat >"$tmp/hostdriver.sh" <<'DRV'
#!/bin/sh
case "$1" in find) echo 42 ;; *) echo "the host is down" >&2; exit 1 ;; esac
DRV
out="$(AGENT_KIT_PROJECT="$tmp/hostadapter.json" PROFILE="$stub" runland "$W")"; rc=$?; check "the host finds a change request it cannot read" 1 "$rc"
contains "unreadable host change request: says so" "the host is down" "$out"
is "unreadable host change request: dev untouched" "$OLD" "$(tip develop)"

# AGENT_KIT_CATCH_UP set: catch-up ran and called land.sh as the project's land command; land.sh only gates and merges
mkfix gatemerge develop
: >"$FAKE_CATCHUP_LOG"
out="$(AGENT_KIT_CATCH_UP=1 PROFILE="$stub" runland "$W")"; rc=$?; check "AGENT_KIT_CATCH_UP set: gates and merges" 0 "$rc"
is "AGENT_KIT_CATCH_UP set: catch-up is not called again" "" "$(cat "$FAKE_CATCHUP_LOG")"
sq "AGENT_KIT_CATCH_UP set: develop got one squash commit of the branch tip" develop "$SHA"
is "AGENT_KIT_CATCH_UP set: the subject is the change request's title" "$TITLE_LANDED" "$(git -C "$M" log -1 --format=%s develop)"
is "AGENT_KIT_CATCH_UP set: its parent is the old dev tip" "$OLD" "$(tip develop^)"
is "AGENT_KIT_CATCH_UP set: the verdict ran once" 1 "$(wc -l <"$FAKE_VERDICT_LOG" | tr -d ' ')"
is "AGENT_KIT_CATCH_UP set: the Refs trailer" "#${ITEM_LANDED}" "$(git -C "$M" log -1 --format='%(trailers:key=Refs,valueonly)' develop | tr -d '\n')"
mkfix gatehook develop
printf '#!/bin/sh\necho "the hook says no" >&2\nexit 1\n' >"$M/.git/hooks/pre-commit"; chmod +x "$M/.git/hooks/pre-commit"
out="$(AGENT_KIT_CATCH_UP=1 PROFILE="$stub" runland "$W")"; rc=$?; check "AGENT_KIT_CATCH_UP set: a commit hook refuses" 1 "$rc"
contains "commit hook refuses: the hook's line is shown" "the hook says no" "$out"
contains "commit hook refuses: it says how to undo the staged files" "reset --merge" "$out"
is "commit hook refuses: dev has no new commit" "$OLD" "$(tip develop)"
mkfix gatemergeno develop
out="$(AGENT_KIT_CATCH_UP=1 FAKE_VERDICT_RC=1 PROFILE="$stub" runland "$W")"; rc=$?; check "AGENT_KIT_CATCH_UP set: a refusing verdict still refuses" 1 "$rc"
is "AGENT_KIT_CATCH_UP set, refused: dev untouched" "$OLD" "$(tip develop)"

# End to end with the real catch-up: another item reached develop after the branch was cut. catch-up merges it in, then lands.
mkfix moved develop
echo other >"$M/other.txt"; git -C "$M" add other.txt; git -C "$M" commit -q -m "another item landed"
DEVMOVED="$(tip develop)"
out="$(PROFILE="$real" runland "$W")"; rc=$?; check "develop moved after the handoff: land.sh lands through catch-up" 0 "$rc"
sq "moved: dev tip is one squash commit of the merged branch" develop feature/12-thing
is "moved: its parent is the moved develop tip" "$DEVMOVED" "$(tip develop^)"
is "moved: the landing holds the item that landed meanwhile and the feature" "feature.txt other.txt" "$(git -C "$M" ls-tree --name-only develop | /usr/bin/grep -E '^(feature|other)\.txt$' | tr '\n' ' ' | sed 's/ $//')"
holds "moved: both items' files are in the main folder" [ -f "$M/other.txt" ] && [ -f "$M/feature.txt" ]
is "moved: main folder clean" "" "$(git -C "$M" status --porcelain)"
( cd "$M" && "$src/kit/bin/landing/landed-refs" "$ITEM_LANDED" develop >/dev/null ); check "moved: landed-refs finds the landing" 0 "$?"
mkfix moveddirty develop
echo other >"$M/other.txt"; git -C "$M" add other.txt; git -C "$M" commit -q -m "another item landed"
echo mine >>"$M/base.txt"; echo draft >"$M/draft.txt"
out="$(PROFILE="$real" runland "$W")"; rc=$?; check "develop moved and the main folder has the owner's files: lands" 0 "$rc"
is "moved, dirty: only the owner's files stay uncommitted" " M base.txt
?? draft.txt" "$(git -C "$M" status --porcelain)"
holds "moved, dirty: the landed files are in the main folder" [ -f "$M/other.txt" ] && [ -f "$M/feature.txt" ]

# The real verdict accepts Head plus a merge from the local dev branch, which is what catch-up leaves on the branch, even when
# origin/develop is behind (the item landed on develop was never pushed).
mkfix headmerge develop
echo other >"$M/other.txt"; git -C "$M" add other.txt; git -C "$M" commit -q -m "another item landed, not pushed"
git -C "$W" merge -q --no-edit develop
HM="$(git -C "$W" rev-parse HEAD)"
is "headmerge: origin/develop is still behind" "$OLD" "$(git -C "$M" rev-parse origin/develop)"
out="$(AGENT_KIT_CATCH_UP=1 PROFILE="$real" runland "$W")"; rc=$?; check "real verdict: Head plus a merge from the local develop (origin/develop behind)" 0 "$rc"
sq "headmerge: develop got the merge of the branch tip" develop "$HM"
mkfix headown develop
echo other >"$M/other.txt"; git -C "$M" add other.txt; git -C "$M" commit -q -m "another item landed, not pushed"
git -C "$W" merge -q --no-edit develop; echo own >"$W/own.txt"; git -C "$W" add own.txt; git -C "$W" commit -q -m "own work after the merge"
devbefore="$(tip develop)"
out="$(AGENT_KIT_CATCH_UP=1 PROFILE="$real" runland "$W")"; rc=$?; check "real verdict: own work after the merge from develop is refused" 1 "$rc"
is "headown: develop untouched by the refused land" "$devbefore" "$(tip develop)"

# --- no playtest.md, several folders, N ---------------------------------------------------------------------------------------------------
mkfix nofile develop
rm "$M/private/features/12-thing/playtest.md"
out="$(runland "$W")"; rc=$?; check "folder without playtest.md" "$EXIT_USAGE" "$rc"
contains "no playtest.md: names the file" "playtest.md" "$out"
is "no playtest.md: verdict not called" "" "$(cat "$FAKE_VERDICT_LOG")"
is "no playtest.md: dev untouched" "$OLD" "$(tip develop)"
rm -rf "$M/private/features/12-thing"
out="$(runland "$W")"; rc=$?; check "no handoff folder" "$EXIT_USAGE" "$rc"
contains "no folder: names playtest.md" "playtest.md" "$out"

mkfix twofolders develop
mkdir -p "$M/private/features/12-other"; cp "$M/private/features/12-thing/playtest.md" "$M/private/features/12-other/"
out="$(runland "$W")"; rc=$?; check "two matching folders" "$EXIT_USAGE" "$rc"
contains "two folders: names the first" "12-thing" "$out"; contains "two folders: names the second" "12-other" "$out"
is "two folders: dev untouched" "$OLD" "$(tip develop)"

mkfix prefix develop
mkdir -p "$M/private/features/1-one"; cp "$M/private/features/12-thing/playtest.md" "$M/private/features/12-thing/change-request.md" "$M/private/features/1-one/"
out="$(runland "$W" --item 1)"; rc=$?; check "--item 1 beside folder 12-thing" 0 "$rc"
contains "--item 1: uses the 1-* folder" "private/features/1-one/playtest.md" "$(cat "$FAKE_VERDICT_LOG")"
lacks "--item 1: not the 12-* folder" "12-thing" "$(cat "$FAKE_VERDICT_LOG")"

mkfix noitem develop
git -C "$M" worktree add -q -b fix/typo "$tmp/noitem/wt2"; echo t >"$tmp/noitem/wt2/typo.txt"
git -C "$tmp/noitem/wt2" add typo.txt; git -C "$tmp/noitem/wt2" commit -q -m typo
out="$(runland "$tmp/noitem/wt2")"; rc=$?; check "branch name has no item number" "$EXIT_USAGE" "$rc"
contains "N not derivable: says --item" "--item" "$out"
is "N not derivable: dev untouched" "$OLD" "$(tip develop)"
: >"$FAKE_VERDICT_LOG"; devnow="$(tip develop)"
for bad in "" "a b" "../x" "a/b" 'x;y' '$(touch '"$tmp"'/pwned)' "${ITEM_LANDED} "; do
  out="$(runland "$tmp/noitem/wt2" --item "$bad")"; rc=$?; check "--item '$bad'" "$EXIT_USAGE" "$rc"
  contains "--item '$bad': names --item" "--item" "$out"
  is "--item '$bad': the verdict is not called" "" "$(cat "$FAKE_VERDICT_LOG")"
  is "--item '$bad': dev untouched" "$devnow" "$(tip develop)"
done
is "--item: a hostile id is never run" "no" "$([ -e "$tmp/pwned" ] && echo yes || echo no)"
out="$(runland "$tmp/noitem/wt2" --item)"; rc=$?; check "--item without a value" "$EXIT_USAGE" "$rc"
out="$(runland "$tmp/noitem/wt2" --bogus)"; rc=$?; check "unknown flag" "$EXIT_USAGE" "$rc"
# The landing run goes last: catch-up removes the landed work worktree, so the refusals above need it still there
out="$(runland "$tmp/noitem/wt2" --item ${ITEM_LANDED})"; rc=$?; check "--item 12 on fix/typo" 0 "$rc"

# --- an item id is any string of letters, digits, `.`, `_` and `-` -----------------------------------------------------------------
mkfix keyid develop
mkdir -p "$M/private/features/ABC-12-login" "$M/private/features/12-thing" "$M/private/x-bait"
printf '# Playtest\n\nHead: %s\nVerdict: ready\n' "$SHA" >"$M/private/features/ABC-12-login/playtest.md"
cp "$M/private/features/12-thing/change-request.md" "$M/private/features/ABC-12-login/"
cp "$M/private/features/ABC-12-login/playtest.md" "$M/private/x-bait/playtest.md"   # what '../x' would reach: features/../x-*
git -C "$M" worktree add -q -b fix/typo "$tmp/keyid/wt2"; echo t >"$tmp/keyid/wt2/typo.txt"
git -C "$tmp/keyid/wt2" add typo.txt; git -C "$tmp/keyid/wt2" commit -q -m typo
SHA2="$(git -C "$tmp/keyid/wt2" rev-parse HEAD)"
out="$(runland "$tmp/keyid/wt2" --item "a b")"; rc=$?; check "--item 'a b' with a bait folder" "$EXIT_USAGE" "$rc"
out="$(runland "$tmp/keyid/wt2" --item "../x")"; rc=$?; check "--item '../x' with a bait folder" "$EXIT_USAGE" "$rc"
is "--item '../x': the bait folder's playtest.md is never used" "" "$(cat "$FAKE_VERDICT_LOG")"
is "--item bad ids: dev untouched" "$OLD" "$(tip develop)"
out="$(runland "$tmp/keyid/wt2" --item ABC-12)"; rc=$?; check "--item ABC-12" 0 "$rc"
contains "--item ABC-12: uses the ABC-12-* folder" "private/features/ABC-12-login/playtest.md" "$(cat "$FAKE_VERDICT_LOG")"
lacks "--item ABC-12: not the 12-* folder" "12-thing" "$(cat "$FAKE_VERDICT_LOG")"
sq "--item ABC-12: dev tip is a merge of the branch tip" develop "$SHA2"
is "--item ABC-12: the subject is the change request's title" "$TITLE_LANDED_KEY" "$(git -C "$M" log -1 --format=%s develop)"
is "--item ABC-12: trailer without #" "ABC-12" "$(git -C "$M" log -1 --format='%(trailers:key=Refs,valueonly)' develop | tr -d '\n')"
mkfix dotkey develop
mkdir -p "$M/private/features/v1.2_x-y-thing"; cp "$M/private/features/12-thing/change-request.md" "$M/private/features/v1.2_x-y-thing/"; printf '# Playtest\n\nHead: %s\nVerdict: ready\n' "$SHA" >"$M/private/features/v1.2_x-y-thing/playtest.md"
git -C "$M" worktree add -q -b fix/dots "$tmp/dotkey/wt2"; echo t >"$tmp/dotkey/wt2/d.txt"
git -C "$tmp/dotkey/wt2" add d.txt; git -C "$tmp/dotkey/wt2" commit -q -m dots
out="$(runland "$tmp/dotkey/wt2" --item v1.2_x-y)"; rc=$?; check "--item with a dot, an underscore and a hyphen" 0 "$rc"

# --- the main folder -----------------------------------------------------------------------------------------------------------------------
# A main folder with unrelated uncommitted files no longer refuses the land: catch-up builds the merge elsewhere, moves the
# branch, and brings the folder along file by file, so the owner's edits stay.
mkfix dirtytracked develop
echo changed >>"$M/base.txt"; before="$(cat "$M/base.txt")"
out="$(runland "$W")"; rc=$?; check "tracked file modified in the main folder: lands" 0 "$rc"
sq "dirty: dev tip is one squash commit of the branch tip" develop "$SHA"
is "dirty: its parent is the old dev tip" "$OLD" "$(tip develop^)"
is "dirty: the change is still there (no reset or stash)" "$before" "$(cat "$M/base.txt")"
is "dirty: no stash" "" "$(git -C "$M" stash list)"
holds "dirty: the landed file is in the main folder" [ -f "$M/feature.txt" ]
is "dirty: the only thing left uncommitted is the owner's edit" " M base.txt" "$(git -C "$M" status --porcelain)"
is "dirty: main folder still on dev" develop "$(git -C "$M" symbolic-ref --short HEAD)"
is "dirty: the merge carries the Refs trailer" "#${ITEM_LANDED}" "$(git -C "$M" log -1 --format='%(trailers:key=Refs,valueonly)' develop | tr -d '\n')"
( cd "$M" && "$src/kit/bin/landing/landed-refs" "$ITEM_LANDED" develop >/dev/null ); check "dirty: landed-refs finds the landing" 0 "$?"
mkfix dirtyuntracked develop
echo x >"$M/scratch.txt"
out="$(runland "$W")"; rc=$?; check "untracked file in the main folder: lands" 0 "$rc"
holds "untracked: file kept (no clean)" [ -f "$M/scratch.txt" ]
sq "untracked: dev tip is a merge of the branch tip" develop "$SHA"
is "untracked: the only thing left uncommitted is the owner's file" "?? scratch.txt" "$(git -C "$M" status --porcelain)"
# the same edit, but in a file the landing also changes: merged, with the owner's lines kept
mkfix dirtysame develop
printf 'one\ntwo\nthree\nfour\n' >"$W/base.txt"; git -C "$W" commit -q -am "feature adds four"
SHA="$(git -C "$W" rev-parse HEAD)"; printf '# Playtest\n\nHead: %s\nVerdict: ready\n' "$SHA" >"$M/private/features/12-thing/playtest.md"
printf 'zero\none\ntwo\nthree\n' >"$M/base.txt"
out="$(runland "$W")"; rc=$?; check "a file edited in the main folder that the landing also changes (different lines)" 0 "$rc"
is "dirty, same file: both edits are in the main folder file" "zero one two three four" "$(tr '\n' ' ' <"$M/base.txt" | sed 's/ $//')"

mkfix otherbranch develop
git -C "$M" checkout -q -b other
out="$(runland "$W")"; rc=$?; check "main folder on another branch" 1 "$rc"
contains "other branch: names the dev branch" "develop" "$out"
is "other branch: main folder not switched" other "$(git -C "$M" symbolic-ref --short HEAD)"
is "other branch: dev untouched" "$OLD" "$(git -C "$M" rev-parse develop)"

mkfix fromdev develop
out="$(runland "$M")"; rc=$?; check "run from the dev branch" "$EXIT_USAGE" "$rc"
is "from dev: dev untouched" "$OLD" "$(tip develop)"

# --- a merge conflict leaves dev untouched ---------------------------------------------------------------------------------------------------
mkfix conflict develop
printf 'a\nDEV\nc\n' >"$M/conflict.txt"; git -C "$M" commit -q -am "dev edit"
printf 'a\nFEATURE\nc\n' >"$W/conflict.txt"; git -C "$W" commit -q -am "feature edit"
SHA="$(git -C "$W" rev-parse HEAD)"; printf '# Playtest\n\nHead: %s\nVerdict: ready\n' "$SHA" >"$M/private/features/12-thing/playtest.md"
REMOTE_OLD="$(git -C "$R" rev-parse develop)"; OLD="$(tip develop)"
out="$(runland "$W" --push)"; rc=$?
# The conflict now shows up when catch-up merges develop into the branch, in the work worktree: it stays there, in progress, for
# the session's merge-fix; the main folder is never touched. Exit status is catch-up's (3), not a fixed 1: anything but 0 is "not landed".
is "merge conflict: not landed, non-zero exit" 1 "$([ "$rc" -ne 0 ] && echo 1 || echo 0)"
contains "merge conflict: names the conflicting path" "conflict: conflict.txt" "$out"
is "conflict: dev untouched" "$OLD" "$(tip develop)"
is "conflict: main folder clean" "" "$(git -C "$M" status --porcelain)"
git -C "$M" rev-parse -q --verify MERGE_HEAD >/dev/null; check "conflict: no merge in progress in the main folder" 1 "$?"
git -C "$W" rev-parse -q --verify MERGE_HEAD >/dev/null; check "conflict: the merge waits in the work worktree" 0 "$?"
is "conflict: main folder still on dev" develop "$(git -C "$M" symbolic-ref --short HEAD)"
is "conflict: nothing pushed" "$REMOTE_OLD" "$(git -C "$R" rev-parse develop)"

# --- remotes -------------------------------------------------------------------------------------------------------------------------------
mkfix noremote develop
git -C "$M" remote remove origin
out="$(runland "$W")"; rc=$?; check "no remote" 0 "$rc"
sq "no remote: merged locally" develop "$SHA"

mkfix rejected develop
printf '#!/bin/sh\necho "no pushes today" >&2\nexit 1\n' >"$R/hooks/pre-receive"; chmod +x "$R/hooks/pre-receive"
out="$(runland "$W" --push)"; rc=$?; check "--push rejected by the remote" 1 "$rc"
contains "rejected push: says push" "push" "$out"; contains "rejected push: says the merge is local" "local" "$out"
sq "rejected push: the local merge stays" develop "$SHA"
is "rejected push: remote untouched" "$OLD" "$(git -C "$R" rev-parse develop)"

mkfix nonff develop
git clone -q -b develop "$R" "$tmp/nonff/other"; git -C "$tmp/nonff/other" config user.email t@example.com; git -C "$tmp/nonff/other" config user.name t
git -C "$tmp/nonff/other" checkout -q develop; echo x >"$tmp/nonff/other/x.txt"; git -C "$tmp/nonff/other" add x.txt; git -C "$tmp/nonff/other" commit -q -m "someone else"
git -C "$tmp/nonff/other" push -q origin develop; theirs="$(git -C "$R" rev-parse develop)"
out="$(runland "$W" --push)"; rc=$?; check "--push when the remote moved on (no force)" 1 "$rc"
is "non-ff: the remote keeps the other commit" "$theirs" "$(git -C "$R" rev-parse develop)"
sq "non-ff: the local merge stays" develop "$SHA"

# --- the adapter is found like project_config does: AGENT_KIT_PROJECT, then the toplevel, then <main>/private/agent-kit.json -----------
mkpriv privdev develop develop
holds "private adapter: the linked worktree has no adapter of its own" [ ! -e "$W/agent-kit.json" ]
refs_before="$(remote_refs)"
out="$(runland "$W")"; rc=$?; check "private adapter says dev develop, main folder on develop" 0 "$rc"
sq "private adapter: develop got the merge of the branch tip" develop "$SHA"
is "private adapter: the parent is the old develop tip" "$OLD" "$(tip develop^)"
is "private adapter: main folder still on develop" develop "$(git -C "$M" symbolic-ref --short HEAD)"
is "private adapter: main folder clean" "" "$(git -C "$M" status --porcelain)"

mkpriv privwrong main develop
out="$(runland "$W")"; rc=$?; check "private adapter says dev develop, main folder on main" 1 "$rc"
contains "private adapter, wrong branch: names the dev branch" "develop" "$out"
is "private adapter, wrong branch: main untouched" "$OLD" "$(tip main)"
is "private adapter, wrong branch: main folder still on main" main "$(git -C "$M" symbolic-ref --short HEAD)"
is "private adapter, wrong branch: verdict not called" "" "$(cat "$FAKE_VERDICT_LOG")"

mkpriv privdir develop develop notes
out="$(runland "$W")"; rc=$?; check "private adapter with private_dir notes" 0 "$rc"
contains "private adapter: verdict got the playtest.md under notes/" "$M/notes/features/12-thing/playtest.md" "$(cat "$FAKE_VERDICT_LOG")"
sq "private adapter with private_dir: develop got the merge" develop "$SHA"

mkfix envfile develop
git -C "$M" checkout -q -b release
jq -n '{environments: {dev: {branch: "release"}}}' >"$tmp/envfile/adapter.json"
OLD="$(tip release)"
out="$(AGENT_KIT_PROJECT="$tmp/envfile/adapter.json" runland "$W")"; rc=$?; check "AGENT_KIT_PROJECT beats the toplevel adapter" 0 "$rc"
sq "AGENT_KIT_PROJECT: release got the merge of the branch tip" release "$SHA"
is "AGENT_KIT_PROJECT: develop untouched" "$OLD" "$(tip develop)"

mkpriv envpriv develop develop
git -C "$M" checkout -q -b release
jq -n '{environments: {dev: {branch: "release"}}}' >"$tmp/envpriv/adapter.json"
out="$(AGENT_KIT_PROJECT="$tmp/envpriv/adapter.json" runland "$W")"; rc=$?; check "AGENT_KIT_PROJECT beats the private adapter" 0 "$rc"
sq "AGENT_KIT_PROJECT over private: release got the merge" release "$SHA"

mkfix envmissing develop
out="$(AGENT_KIT_PROJECT="$tmp/envmissing/nothing.json" runland "$W")"; rc=$?; check "AGENT_KIT_PROJECT naming no file is ignored" 0 "$rc"
sq "AGENT_KIT_PROJECT missing file: the toplevel adapter is used" develop "$SHA"

mkfix toplevelwins develop
mkdir -p "$M/private"; echo 'private/' >>"$M/.git/info/exclude"
jq -n '{environments: {dev: {branch: "other"}}}' >"$M/private/agent-kit.json"
out="$(runland "$W")"; rc=$?; check "the toplevel adapter beats the private one" 0 "$rc"
sq "toplevel over private: develop got the merge" develop "$SHA"

# --- the old file name is gone: land.sh reads playtest.md only -----------------------------------------------------------------------
mkfix oldfile develop
mv "$M/private/features/12-thing/playtest.md" "$M/private/features/12-thing/final-cut.md"
out="$(runland "$W")"; rc=$?; check "only final-cut.md: not read, exit ${EXIT_USAGE}" "$EXIT_USAGE" "$rc"
contains "only final-cut.md: the message names playtest.md" "playtest.md" "$out"
is "only final-cut.md: the verdict is not called" "" "$(cat "$FAKE_VERDICT_LOG")"
is "only final-cut.md: dev untouched" "$OLD" "$(tip develop)"
mkfix bothfiles develop
cp "$M/private/features/12-thing/playtest.md" "$M/private/features/12-thing/final-cut.md"
out="$(runland "$W")"; rc=$?; check "both summary files: lands" 0 "$rc"
contains "both summary files: the verdict got playtest.md" "$M/private/features/12-thing/playtest.md" "$(cat "$FAKE_VERDICT_LOG")"
lacks "both summary files: final-cut.md is not used" "final-cut.md" "$(cat "$FAKE_VERDICT_LOG")"
/usr/bin/grep -q 'final-cut' "$land" && { echo "  the land.sh template still names final-cut"; fails=$((fails+1)); }

# --- a project whose land.sh is still the old template: kit-bin/final-cut-verdict is gone, the template fails closed ---------------------
oldland="$src/tests/fixtures/land-old-template.sh"
[ -f "$oldland" ] || { echo "  fixture: $oldland is missing"; fails=$((fails+1)); }
[ ! -e "$real/kit-bin/final-cut-verdict" ] || { echo "  kit/bin/final-cut-verdict still exists (part ${SHIM_PART} removes the shim)"; fails=$((fails+1)); }
[ -x "$real/kit-bin/gates/playtest-verdict" ] || { echo "  playtest-verdict is not an executable in kit/bin"; fails=$((fails+1)); }
oldrun() { ( cd "$W" && CLAUDE_CONFIG_DIR="${PROFILE:-$real}" bash "$oldland" 2>&1 ); }   # the old template, real kit-bin
mkfix oldtpl develop
mv "$M/private/features/12-thing/playtest.md" "$M/private/features/12-thing/final-cut.md"
out="$(oldrun)"; rc=$?; check "old template, final-cut.md: no shim, exit ${EXIT_USAGE}" "$EXIT_USAGE" "$rc"
contains "old template: the message names the script it cannot find" "final-cut-verdict" "$out"
is "old template: dev untouched" "$OLD" "$(tip develop)"
# the old template and a handoff folder that holds only the new summary name: the old file is missing, loudly
mkfix oldtplnew develop
out="$(oldrun)"; rc=$?; check "old template, only playtest.md: exit ${EXIT_USAGE}" "$EXIT_USAGE" "$rc"
contains "old template, only playtest.md: the message names final-cut.md" "final-cut.md" "$out"
is "old template, only playtest.md: dev untouched" "$OLD" "$(tip develop)"

exit "$fails"
