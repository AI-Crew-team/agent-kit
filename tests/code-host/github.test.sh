#!/usr/bin/env bash
# kit/templates/project/code-hosts/github.sh: the three code_host commands over GitHub pull requests with `gh`.
# A fake `gh` is first on PATH: it logs its argv and answers with canned JSON. Fixture repos and requests are made up.
#
# Interface these tests fix (the builder implements exactly this; the contract is in kit/docs/project-adapter.md):
#   github.sh <command> [args], run by `bash` from inside the project's git repo; gh runs in that repo (never `--repo`/`-R`).
#   The dev and prod branches come from `environments.dev.branch` and `environments.prod.branch` in the adapter, found as
#   `project_config` in kit/bin/lib.sh finds it: `$AGENT_KIT_PROJECT` when it names a file, else `<git toplevel>/agent-kit.json`,
#   else `<main worktree>/private/agent-kit.json`. A missing key is exit 2 naming it (`environments.prod.branch`), before gh.
#   The open request is found with `gh pr list --head <dev> --base <prod> --state open ...`.
#   No command or an unknown command is exit 2 with a usage line, before any gh call. gh missing from PATH is exit 2 saying gh.
#   A gh that fails makes the command fail (non-zero, not swallowed).
#   open     an open request from dev into prod: its URL is printed, exit 0, no create. None: `gh pr create --base <prod>
#            --head <dev>` with a title and body (`--fill`, or `--title` plus `--body` or `--body-file`), printing gh's output.
#   merge    merges the open request from dev into prod as a merge commit: `gh pr merge ... --merge`, the call names the request
#            (its number, its URL or the dev branch). Never `--squash`, `--rebase`, `--admin` or a branch delete. No open request:
#            non-zero (a test author's guess at the exit code: the brief says only "merge the open request"), no success.
#   revert SHA   SHA is the merge commit of a release on the prod branch (the `<sha>` of the adapter's placeholders). It pushes a
#            new branch whose tree is the tree before that merge (`git revert -m 1`) and opens a request from it into prod:
#            `gh pr create --base <prod> --head <new branch>`, printing gh's output. It never pushes the prod or dev branch, never
#            forces, never deletes a ref, and leaves the caller's checkout (branch, files) as it was. An unknown SHA is non-zero
#            with no create call; no SHA is exit 2 before gh. (`revert <sha>` is the test author's reading of "opens a revert
#            request into the production branch"; the brief names no argument.)
#   create NAME ACCOUNT VISIBILITY   `gh repo create` for ACCOUNT/NAME (just NAME for ACCOUNT `me`, the signed-in personal
#            account) with `--private` or `--public`, and `origin` in the caller's repository pointing at it. Never pushes (no
#            `--push`, no `git push`), never touches the caller's branches, checkout or files. A VISIBILITY other than private or
#            public, or a missing argument: exit 2 before gh. A failing gh makes it fail and leaves no `origin`.
#   gh never acts on another repository through the environment: GH_REPO is unset before any gh call.
#   open and open-item read the title (first line) and the description from stdin. None to open: both are required, else
#            exit 2 with nothing pushed or created. One open: text given replaces its title and description; none leaves them.
#   Never: delete anything, squash or rebase, force, close a request.
source "$(dirname "$0")/../lib/lib.sh"
readonly EXIT_USAGE=2
readonly SEP=$'\037'
readonly PR_NUMBER=7
readonly PR_OTHER_NUMBER=9
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
unset AGENT_KIT_PROJECT
ch="$src/kit/templates/project/code-hosts/github.sh"

is() { [ "$2" = "$3" ] || { echo "  $1: expected '$2', got '$3'"; fails=$((fails+1)); }; }   # is LABEL EXPECTED ACTUAL

# Red until the script exists: stop here rather than print a failure for every check below.
[ -f "$ch" ] || { echo "  code-hosts/github.sh: $ch does not exist"; exit 1; }
[ -x "$ch" ] || { echo "  code-hosts/github.sh: $ch is not executable"; fails=$((fails+1)); }

bindir="$tmp/bin"; install_fake_gh "$bindir"   # the fake gh is in lib.sh
mv "$bindir/gh" "$bindir/gh-fake"
cat >"$bindir/gh" <<'GH'
#!/usr/bin/env bash
if [ "$1 ${2:-}" = "pr merge" ]; then
  "$(dirname "$0")/gh-fake" "$@" || exit $?
  if [ -f "$FAKE_GH_DIR/release-merge" ]; then
    jq --arg oid "$(cat "$FAKE_GH_DIR/release-merge")" '.[0] |= (.state = "MERGED" | .mergeCommit = {oid:$oid})' "$FAKE_GH_DIR/pr-list.json" >"$FAKE_GH_DIR/pr-merged.json" &&
      mv "$FAKE_GH_DIR/pr-merged.json" "$FAKE_GH_DIR/pr-list.json"
  fi
else
  exec "$(dirname "$0")/gh-fake" "$@"
fi
GH
chmod +x "$bindir/gh"
export FAKE_GH_ALL="$tmp/all-gh-calls"   # real_gh_check below checks every call against the real gh

gd="$tmp/gd"; export FAKE_GH_DIR="$gd"
proj="$tmp/proj"
git init -q -b develop "$proj"; git -C "$proj" config user.email t@example.com; git -C "$proj" config user.name t
printf '{"environments":{"dev":{"branch":"develop"},"prod":{"branch":"main"}}}\n' >"$proj/agent-kit.json"
git -C "$proj" add -A; git -C "$proj" commit -q -m first

reset() { rm -rf "$gd"; mkdir -p "$gd"; : >"$gd/calls"; printf '[]' >"$gd/pr-list.json"; }
# runch ARGS: sets OUT (stdout), ERR (stderr), RC. RUNDIR=dir runs there (default: the project). The command's stdin is TEXT,
# the change request's title and description; TEXT='' gives it nothing.
default_text=$'A made-up title\n\n## What changes\n- one thing'
runch() {
  OUT="$(cd "${RUNDIR:-$proj}" && printf '%s' "${TEXT-$default_text}" | PATH="$bindir:$PATH" bash "$ch" "$@" 2>"$gd/err")"; RC=$?
  ERR="$(cat "$gd/err")"
}
calls="$gd/calls"
ncalls() { [ -f "$calls" ] && wc -l <"$calls" | tr -d ' ' || echo 0; }
call_starts() { [ -f "$calls" ] && W="$(printf '%s\037' "$@")" awk 'index($0, ENVIRON["W"]) == 1 { f = 1 } END { exit !f }' "$calls"; }
has_pair()    { [ -f "$calls" ] && W="$(printf '%s%s%s%s%s' "$SEP" "$1" "$SEP" "$2" "$SEP")" ARG_SEP="$SEP" awk 'index(ENVIRON["ARG_SEP"] $0, ENVIRON["W"]) { f = 1 } END { exit !f }' "$calls"; }
has_arg()     { [ -f "$calls" ] && W="$(printf '%s%s%s' "$SEP" "$1" "$SEP")" ARG_SEP="$SEP" awk 'index(ENVIRON["ARG_SEP"] $0, ENVIRON["W"]) { f = 1 } END { exit !f }' "$calls"; }
# merge_call_has ARG: the `pr merge` call holds ARG as one argument.
merge_call_has() { [ -f "$calls" ] && W="$(printf '%s%s%s' "$SEP" "$1" "$SEP")" ARG_SEP="$SEP" awk 'index($0, "pr" ENVIRON["ARG_SEP"] "merge" ENVIRON["ARG_SEP"]) == 1 && index(ENVIRON["ARG_SEP"] $0, ENVIRON["W"]) { f = 1 } END { exit !f }' "$calls"; }
holds() { local l="$1"; shift; "$@"; check "$l" 0 "$?"; }   # holds LABEL CMD...: the command succeeds
yes() { local l="$1"; shift; "$@"; check "$l" 0 "$?"; }   # yes LABEL CMD...: the check holds
no()  { local l="$1"; shift; "$@"; check "$l" 1 "$?"; }   # no LABEL CMD...: the check does not hold

# --- open ------------------------------------------------------------------------------------------------------------------------------
reset
runch open; check "open, none open" 0 "$RC"
yes "open: looks for an open request with gh pr list" call_starts pr list
yes "open: gh pr create" call_starts pr create
yes "open: base is the production branch" has_pair --base main
yes "open: head is the dev branch" has_pair --head develop
yes "open: the title is the first line of stdin" has_pair --title "A made-up title"
is "open: says the text was written, link last" $'text: written\nhttps://github.com/o/r/pull/5' "$OUT"
is "open: the description is the rest of stdin" $'## What changes\n- one thing' "$(cat "$gd/stdin")"
no "open: no --fill" has_arg --fill
contains "open: prints the link" "https://github.com/o/r/pull/5" "$OUT"
no "open: nothing merged" call_starts pr merge
reset; printf '[{"url":"https://github.com/o/r/pull/%s","number":%s}]' "$PR_NUMBER" "$PR_NUMBER" >"$gd/pr-list.json"
runch open; check "open, one already open" 0 "$RC"
contains "open, existing: prints its link" "https://github.com/o/r/pull/7" "$OUT"
no "open, existing: no pr create" call_starts pr create
yes "open, existing, text given: gh pr edit" call_starts pr edit https://github.com/o/r/pull/7
yes "open, existing: the new title" has_pair --title "A made-up title"
is "open, existing: the new description" $'## What changes\n- one thing' "$(cat "$gd/stdin")"
is "open, existing: says the text was written, link last" $'text: written\nhttps://github.com/o/r/pull/7' "$OUT"
reset; printf '[{"url":"https://github.com/o/r/pull/%s","number":%s}]' "$PR_NUMBER" "$PR_NUMBER" >"$gd/pr-list.json"
TEXT='' runch open; check "open, one already open, no text" 0 "$RC"
is "open, existing, no text: prints its link alone" "https://github.com/o/r/pull/7" "$OUT"
no "open, existing, no text: nothing edited" call_starts pr edit
# A description is required: nothing is opened without one.
for bad in '' $'only a title' $'only a title\n\n   \n' $'\n\nno title line'; do
  reset; TEXT="$bad" runch open; check "open without a title and a description" "$EXIT_USAGE" "$RC"
  contains "open, no text: says what stdin needs" "title on the first line" "$ERR"
  no "open, no text: no pr create" call_starts pr create
done
reset; TEXT=$'Title\r\n\r\nbody line\r' runch open; check "open, CRLF text" 0 "$RC"
yes "open, CRLF: the title carries no carriage return" has_pair --title "Title"
release_head="$(git -C "$proj" rev-parse HEAD)"
for missing in prod dev; do
  reset; k=dev; [ "$missing" = dev ] && k=prod   # keep the other key, drop this one
  jq -n --arg k "$k" '{environments: {($k): {branch: "x"}}}' >"$proj/agent-kit.json"
  for c in open merge; do
    reset
    if [ "$c" = merge ]; then
      runch merge "$PR_NUMBER" --expected-head "$release_head"
    else
      runch open
    fi
    check "$c: no $missing branch in agent-kit.json" "$EXIT_USAGE" "$RC"
    contains "$c: names environments.$missing.branch" "environments.$missing.branch" "$OUT$ERR"
    is "$c: no $missing branch, no gh call" 0 "$(ncalls)"
  done
done
reset; rm "$proj/agent-kit.json"
runch open; check "open: no agent-kit.json" "$EXIT_USAGE" "$RC"; is "open: no agent-kit.json, no gh call" 0 "$(ncalls)"
printf '{"environments":{"dev":{"branch":"develop"},"prod":{"branch":"main"}}}\n' >"$proj/agent-kit.json"

# --- the adapter is found like project_config does: AGENT_KIT_PROJECT, then the toplevel, then <main worktree>/private/agent-kit.json ---
proj2="$tmp/proj2"
git init -q -b develop "$proj2"; git -C "$proj2" config user.email t@example.com; git -C "$proj2" config user.name t
echo x >"$proj2/x.txt"; git -C "$proj2" add x.txt; git -C "$proj2" commit -q -m first
mkdir -p "$proj2/private"; printf '{"environments":{"dev":{"branch":"dev-private"},"prod":{"branch":"prod-private"}}}\n' >"$proj2/private/agent-kit.json"
git -C "$proj2" worktree add -q -b feature/x "$tmp/proj2-wt"
for where in "$proj2" "$tmp/proj2-wt"; do
  reset; RUNDIR="$where" runch open; check "open, only a private adapter (from ${where##*/})" 0 "$RC"
  yes "open, private adapter: head is its dev branch" has_pair --head dev-private
  yes "open, private adapter: base is its prod branch" has_pair --base prod-private
done
unset RUNDIR
printf '{"environments":{"dev":{"branch":"dev-private"}}}\n' >"$proj2/private/agent-kit.json"
reset; RUNDIR="$proj2" runch open; check "open, private adapter without a prod branch" "$EXIT_USAGE" "$RC"
contains "open, private adapter: names environments.prod.branch" "environments.prod.branch" "$OUT$ERR"
is "open, private adapter without prod: no gh call" 0 "$(ncalls)"
printf '{"environments":{"dev":{"branch":"dev-private"},"prod":{"branch":"prod-private"}}}\n' >"$proj2/private/agent-kit.json"
printf '{"environments":{"dev":{"branch":"dev-env"},"prod":{"branch":"prod-env"}}}\n' >"$tmp/env-adapter.json"
reset; AGENT_KIT_PROJECT="$tmp/env-adapter.json" RUNDIR="$proj2" runch open; check "open, AGENT_KIT_PROJECT over the private adapter" 0 "$RC"
yes "open, AGENT_KIT_PROJECT: head from that file" has_pair --head dev-env
yes "open, AGENT_KIT_PROJECT: base from that file" has_pair --base prod-env
reset; AGENT_KIT_PROJECT="$tmp/env-adapter.json" runch open; check "open, AGENT_KIT_PROJECT over the toplevel adapter" 0 "$RC"
yes "open, AGENT_KIT_PROJECT over toplevel: head from that file" has_pair --head dev-env
reset; AGENT_KIT_PROJECT="$tmp/no-such-file.json" runch open; check "open, AGENT_KIT_PROJECT naming no file is ignored" 0 "$RC"
yes "open, missing AGENT_KIT_PROJECT: the toplevel adapter is used" has_pair --head develop
printf '{"environments":{"dev":{"branch":"dev-other"},"prod":{"branch":"prod-other"}}}\n' >"$proj2/private/agent-kit.json"
mkdir -p "$proj/private"; cp "$proj2/private/agent-kit.json" "$proj/private/agent-kit.json"
reset; runch open; check "open, toplevel adapter beats a private one" 0 "$RC"
yes "open, toplevel over private: head from the toplevel file" has_pair --head develop
rm -rf "$proj/private"

# --- open-item: pushes the item's branch and opens a request from it into the dev branch -----------------------------------------
iorigin="$tmp/iorigin.git"; iproj="$tmp/iproj"
git init -q --bare "$iorigin"
git init -q -b develop "$iproj"; git -C "$iproj" config user.email t@example.com; git -C "$iproj" config user.name t
printf '{"environments":{"dev":{"branch":"develop"},"prod":{"branch":"main"}}}\n' >"$iproj/agent-kit.json"
git -C "$iproj" add -A; git -C "$iproj" commit -q -m first
git -C "$iproj" remote add origin "$iorigin"; git -C "$iproj" push -q origin develop
git -C "$iproj" switch -q -c feature/7-x; echo x >"$iproj/x.txt"; git -C "$iproj" add x.txt; git -C "$iproj" commit -q -m x
reset; RUNDIR="$iproj" runch open-item; check "open-item, none open" 0 "$RC"
is "open-item: the item's branch is pushed at its head" "$(git -C "$iproj" rev-parse HEAD)" "$(git -C "$iorigin" rev-parse refs/heads/feature/7-x 2>/dev/null)"
yes "open-item: gh pr create" call_starts pr create
yes "open-item: base is the dev branch" has_pair --base develop
yes "open-item: head is the item's branch" has_pair --head feature/7-x
contains "open-item: prints the link" "https://github.com/o/r/pull/5" "$OUT"
yes "open-item: the title is the first line of stdin" has_pair --title "A made-up title"
is "open-item: the description is the rest of stdin" $'## What changes\n- one thing' "$(cat "$gd/stdin")"
is "open-item: says the text was written, link last" $'text: written\nhttps://github.com/o/r/pull/5' "$OUT"
for a in --force -f --force-with-lease; do no "open-item: no '$a'" has_arg "$a"; done
echo y >"$iproj/y.txt"; git -C "$iproj" add y.txt; git -C "$iproj" commit -q -m y
reset; printf '[{"url":"https://github.com/o/r/pull/%s","number":%s}]' "$PR_OTHER_NUMBER" "$PR_OTHER_NUMBER" >"$gd/pr-list.json"
RUNDIR="$iproj" runch open-item; check "open-item, one already open" 0 "$RC"
contains "open-item, existing: prints its link" "https://github.com/o/r/pull/9" "$OUT"
no "open-item, existing: no pr create" call_starts pr create
yes "open-item, existing, text given: gh pr edit" call_starts pr edit https://github.com/o/r/pull/9
is "open-item, existing: the push updates the request's branch" "$(git -C "$iproj" rev-parse HEAD)" "$(git -C "$iorigin" rev-parse refs/heads/feature/7-x)"
echo z >"$iproj/z.txt"; git -C "$iproj" add z.txt; git -C "$iproj" commit -q -m z
reset; printf '[{"url":"https://github.com/o/r/pull/%s","number":%s}]' "$PR_OTHER_NUMBER" "$PR_OTHER_NUMBER" >"$gd/pr-list.json"
TEXT='' RUNDIR="$iproj" runch open-item; check "open-item, one already open, no text" 0 "$RC"
no "open-item, existing, no text: nothing edited" call_starts pr edit
is "open-item, existing, no text: still pushed" "$(git -C "$iproj" rev-parse HEAD)" "$(git -C "$iorigin" rev-parse refs/heads/feature/7-x)"
before="$(git -C "$iorigin" rev-parse refs/heads/feature/7-x)"
echo w >"$iproj/w.txt"; git -C "$iproj" add w.txt; git -C "$iproj" commit -q -m w
reset; TEXT='' RUNDIR="$iproj" runch open-item; check "open-item, none open, no text" "$EXIT_USAGE" "$RC"
no "open-item, no text: no pr create" call_starts pr create
is "open-item, no text: nothing pushed" "$before" "$(git -C "$iorigin" rev-parse refs/heads/feature/7-x)"
for b in develop main; do
  git -C "$iproj" switch -q -C "$b"; reset; RUNDIR="$iproj" runch open-item
  check "open-item on the $b branch" "$EXIT_USAGE" "$RC"; is "open-item on $b: no gh call" 0 "$(ncalls)"
done
git -C "$iproj" switch -q feature/7-x; git -C "$iproj" remote remove origin
reset; RUNDIR="$iproj" runch open-item; check "open-item without origin" 1 "$RC"; no "open-item without origin: no pr create" call_starts pr create
unset RUNDIR

# --- merge -----------------------------------------------------------------------------------------------------------------------------
readonly release_merge=1234567890123456789012345678901234567890
release_request() {
  jq -nc --arg head "$release_head" --argjson id "$PR_NUMBER" --argjson other "$PR_OTHER_NUMBER" '[
    {url:"https://github.com/o/r/pull/7",number:$id,headRefOid:$head,headRefName:"develop",baseRefName:"main",state:"OPEN"},
    {url:"https://github.com/o/r/pull/9",number:$other,headRefOid:$head,headRefName:"wrong",baseRefName:"main",state:"OPEN"}
  ]' >"$gd/pr-list.json"
  printf '%s\n' "$release_merge" >"$gd/release-merge"
}
reset; release_request
runch merge "$PR_NUMBER" --expected-head "$release_head"; check "merge approved request" 0 "$RC"
is "merge returns the actual commit" "merged $release_merge" "$OUT"
yes "merge: names the approved request" merge_call_has "$PR_NUMBER"
yes "merge: conditions the operation on the approved head" has_pair --match-head-commit "$release_head"
yes "merge: as a merge commit (--merge)" merge_call_has --merge
for bad in --squash --rebase --admin --delete-branch -d -s -r --auto; do no "merge: no $bad" has_arg "$bad"; done
no "merge: no pr create" call_starts pr create

reset; release_request
runch merge; holds "merge, no approval: fails" [ "$RC" != 0 ]
no "merge, no approval: does not merge" call_starts pr merge

reset
runch merge "$PR_NUMBER" --expected-head "$release_head"; holds "merge, none open: fails" [ "$RC" != 0 ]
no "merge, none open: no pr create" call_starts pr create
reset; release_request
FAKE_GH_FAIL=1 runch merge "$PR_NUMBER" --expected-head "$release_head"; holds "merge: a failing gh is not swallowed" [ "$RC" != 0 ]
reset; FAKE_GH_FAIL=1 runch open; holds "open: a failing gh is not swallowed" [ "$RC" != 0 ]

# --- revert ----------------------------------------------------------------------------------------------------------------------------
# revproj: main holds A and the release merge M of develop (B); develop is checked out; origin is a bare repo with all three branches.
rorigin="$tmp/rorigin.git"; revproj="$tmp/revproj"
git init -q --bare "$rorigin"
git init -q -b main "$revproj"; git -C "$revproj" config user.email t@example.com; git -C "$revproj" config user.name t
git -C "$revproj" config commit.gpgsign false
printf '{"environments":{"dev":{"branch":"develop"},"prod":{"branch":"main"}}}\n' >"$revproj/agent-kit.json"
echo one >"$revproj/base.txt"; git -C "$revproj" add -A; git -C "$revproj" commit -q -m A
git -C "$revproj" remote add origin "$rorigin"; git -C "$revproj" push -q origin main
git -C "$revproj" checkout -q -b develop; echo feat >"$revproj/feat.txt"; echo two >>"$revproj/base.txt"
git -C "$revproj" add -A; git -C "$revproj" commit -q -m B; git -C "$revproj" push -q origin develop
git -C "$revproj" checkout -q main; git -C "$revproj" merge -q --no-ff develop -m "Release"; git -C "$revproj" push -q origin main
git -C "$revproj" checkout -q develop
M="$(git -C "$revproj" rev-parse main)"; A_TREE="$(git -C "$revproj" rev-parse "$M^1^{tree}")"
refs_before="$(git -C "$rorigin" for-each-ref --format='%(refname) %(objectname)')"
local_before="$(git -C "$revproj" for-each-ref --format='%(refname) %(objectname)')"
reset
# `git merge-tree --merge-base` came with git 2.40; before it the script stops with a line that says so (Debian 12 has 2.39).
revert_cases=("revert $M"); head_branch=""
if git -C "$revproj" merge-tree --write-tree --merge-base="$M" "$M" "$M" >/dev/null 2>&1; then
RUNDIR="$revproj" runch revert "$M"; check "revert of the release merge" 0 "$RC"
yes "revert: gh pr create" call_starts pr create
yes "revert: into the production branch" has_pair --base main
head_branch="$(awk -F"$SEP" -v sep="$SEP" 'index($0, "pr" sep "create" sep) == 1 { for (i = 1; i < NF; i++) if ($i == "--head") print $(i+1) }' "$calls" | head -n 1)"
holds "revert: the request has a head branch" [ -n "$head_branch" ]
holds "revert: the head branch is neither prod nor dev" [ "$head_branch" != main -a "$head_branch" != develop ]
if has_arg --fill || { has_arg --title && { has_arg --body || has_arg --body-file; }; }; then :; else echo "  revert: pr create has neither --fill nor a title and a body"; fails=$((fails+1)); fi
contains "revert: prints the link" "https://github.com/o/r/pull/5" "$OUT"
git -C "$rorigin" rev-parse --verify -q "refs/heads/$head_branch" >/dev/null; check "revert: the head branch is pushed to origin" 0 "$?"
is "revert: the pushed branch holds the tree from before the merge" "$A_TREE" "$(git -C "$rorigin" rev-parse "refs/heads/$head_branch^{tree}" 2>/dev/null)"
is "revert: origin's other branches are untouched (only the new branch is added)" "$refs_before" "$(git -C "$rorigin" for-each-ref --format='%(refname) %(objectname)' | grep -vF "refs/heads/$head_branch")"
is "revert: prod is not changed on origin" "$M" "$(git -C "$rorigin" rev-parse main)"
is "revert: the caller's branch is still develop" develop "$(git -C "$revproj" symbolic-ref --short HEAD)"
is "revert: the caller's checkout is clean" "" "$(git -C "$revproj" status --porcelain)"
is "revert: the local prod and dev branches are untouched" "" "$(diff <(printf '%s\n' "$local_before") <(git -C "$revproj" for-each-ref --format='%(refname) %(objectname)' | grep -vE "refs/(heads/$head_branch|remotes/origin/$head_branch)") )"
for a in --force -f --force-with-lease --delete-branch --squash --rebase --admin delete api; do no "revert: no '$a' argument to gh" has_arg "$a"; done
else
  revert_cases=()
  RUNDIR="$revproj" runch revert "$M"; holds "old git: revert fails" [ "$RC" != 0 ]; no "old git: opens nothing" call_starts pr create
  echo "  this git is older than 2.40, so a working revert is not checked"
fi
# an unknown sha, and no sha
reset; RUNDIR="$revproj" runch revert 0123456789abcdef0123456789abcdef01234567; holds "revert: an unknown sha fails" [ "$RC" != 0 ]
no "revert: an unknown sha opens nothing" call_starts pr create
reset; RUNDIR="$revproj" runch revert; check "revert without a sha" "$EXIT_USAGE" "$RC"; is "revert without a sha: no gh call" 0 "$(ncalls)"
reset; RUNDIR="$revproj" runch revert '$(touch '"$tmp"'/pwned)'; holds "revert: a hostile sha fails" [ "$RC" != 0 ]
holds "revert: a hostile sha is never run" [ ! -e "$tmp/pwned" ]
unset RUNDIR

# --- GH_REPO never reaches gh: the script acts on the repo it runs in --------------------------------------------------------------------
[ -z "$head_branch" ] || git -C "$rorigin" branch -q -D "$head_branch"   # the revert above left its branch on origin; start this one clean
for c in open "merge $PR_NUMBER --expected-head $release_head" ${revert_cases[@]+"${revert_cases[@]}"}; do
  reset; printf '[{"url":"https://github.com/o/r/pull/%s","number":%s}]' "$PR_NUMBER" "$PR_NUMBER" >"$gd/pr-list.json"
  # shellcheck disable=SC2086
  GH_REPO=someone/else RUNDIR="$revproj" runch $c
  holds "GH_REPO exported, ${c%% *}: gh was called" [ "$(ncalls)" -ge 1 ]
  is "GH_REPO exported, ${c%% *}: every gh call saw an empty GH_REPO" "" "$(awk 'length($0) > 0' "$gd/gh-repo")"
  is "GH_REPO exported, ${c%% *}: one gh-repo line per gh call" "$(ncalls)" "$(wc -l <"$gd/gh-repo" | tr -d ' ')"
done
unset RUNDIR

# --- refused before any gh call ----------------------------------------------------------------------------------------------------------
reset; runch frobnicate; check "unknown command" "$EXIT_USAGE" "$RC"; is "unknown command: no gh call" 0 "$(ncalls)"
holds "unknown command: a usage message" [ -n "$OUT$ERR" ]
reset; runch; check "no command" "$EXIT_USAGE" "$RC"; is "no command: no gh call" 0 "$(ncalls)"
reset; runch open-pr; check "open-pr is not a command here" "$EXIT_USAGE" "$RC"

# --- gh missing --------------------------------------------------------------------------------------------------------------------------
nogh="$tmp/nogh"; nojq_bin "$nogh"
# A kit installed on this computer is asked about the merge too, and needs perl.
for t in jq xargs date printf test ps perl; do p="$(command -v "$t" 2>/dev/null)"; case "$p" in /*) ln -sf "$p" "$nogh/$t" ;; esac; done
for c in open "merge $PR_NUMBER --expected-head $release_head"; do
  # shellcheck disable=SC2086
  out="$(cd "$proj" && PATH="$nogh" "$(command -v bash)" "$ch" $c 2>&1)"; rc=$?; check "$c: gh missing" "$EXIT_USAGE" "$rc"
  contains "$c: gh missing: says gh" "gh" "$out"
done

# --- revert refuses a sha that is not a release on the production branch, and a revert that changes nothing --------------------
# Both are exit 2 before anything is pushed or opened (a push of an empty or wrong revert would open a request that does nothing).
origin_refs() { git -C "$rorigin" for-each-ref --format='%(refname) %(objectname)'; }
# a commit on develop that is not in prod
git -C "$revproj" checkout -q develop; echo extra >"$revproj/c.txt"; git -C "$revproj" add -A; git -C "$revproj" commit -q -m C
git -C "$revproj" push -q origin develop
Csha="$(git -C "$revproj" rev-parse develop)"
before="$(origin_refs)"; reset
RUNDIR="$revproj" runch revert "$Csha"; check "revert: a sha that is not on the production branch" "$EXIT_USAGE" "$RC"
no "revert: a sha not on prod opens nothing" call_starts pr create
is "revert: a sha not on prod pushes nothing" "$before" "$(origin_refs)"
is "revert: a sha not on prod leaves the checkout on develop" develop "$(git -C "$revproj" symbolic-ref --short HEAD)"
# the release M is already reverted on prod: a revert commit R on main undoes it
git -C "$revproj" checkout -q main; git -C "$revproj" revert -m 1 --no-edit "$M" >/dev/null 2>&1
git -C "$revproj" push -q origin main; git -C "$revproj" checkout -q develop
before="$(origin_refs)"; reset
RUNDIR="$revproj" runch revert "$M"
if [ "${#revert_cases[@]}" -gt 0 ]; then check "revert: a release that is already reverted (changes nothing)" "$EXIT_USAGE" "$RC"
else holds "old git: revert of a reverted release fails" [ "$RC" != 0 ]; fi
no "revert: already reverted opens nothing" call_starts pr create
is "revert: already reverted pushes nothing" "$before" "$(origin_refs)"
is "revert: already reverted leaves the checkout clean" "" "$(git -C "$revproj" status --porcelain)"
unset RUNDIR

# --- create: the remote repository, and origin -------------------------------------------------------------------------------------
# `create NAME ACCOUNT VISIBILITY` makes the repository on the code host and adds it as `origin` in the caller's repository. It never
# pushes and changes nothing else. ACCOUNT `me` is the signed-in personal account (the fake's `fakeuser`). The fake gh keeps each
# repository it creates as a bare repository under $FAKE_GH_DIR/remotes/OWNER/NAME.git, so a push shows as refs in it.
newrepo() {   # newrepo DIR: a repository with one commit on develop and a main branch, no remote
  local r="$tmp/$1"; rm -rf "$r"
  git init -q -b develop "$r"; git -C "$r" config user.email t@example.com; git -C "$r" config user.name t
  printf '{"environments":{"dev":{"branch":"develop"},"prod":{"branch":"main"}}}\n' >"$r/agent-kit.json"
  echo x >"$r/x.txt"; git -C "$r" add -A; git -C "$r" commit -q -m first; git -C "$r" branch main
}
snap() { git -C "$1" for-each-ref --format='%(refname) %(objectname)'; git -C "$1" symbolic-ref HEAD; git -C "$1" status --porcelain; git -C "$1" ls-files; }
origin_path() { git -C "$1" remote get-url origin 2>/dev/null | sed 's|^file://||'; }
nrefs() { git -C "$1" for-each-ref 2>/dev/null | wc -l | tr -d ' '; }

for c in "demo acme private" "demo acme public" "demo me private" "demo me public"; do
  set -- $c; name="$1"; acct="$2"; vis="$3"
  newrepo cr; before="$(snap "$tmp/cr")"; reset
  RUNDIR="$tmp/cr" runch create "$name" "$acct" "$vis"; check "create $c" 0 "$RC"
  owner="$acct"; [ "$acct" = me ] && owner=fakeuser
  yes "create $c: gh repo create" call_starts repo create
  is "create $c: one repository, in the right account, with the right visibility" "$owner/$name $vis" "$(cat "$gd/repos-created" 2>/dev/null)"
  yes "create $c: --$vis" has_arg "--$vis"
  for other in --public --private --internal; do [ "$other" = "--$vis" ] || no "create $c: no $other" has_arg "$other"; done
  for a in --push --clone --repo -R --force; do no "create $c: no $a" has_arg "$a"; done
  if [ "$acct" = me ]; then
    no "create $c: the word me is never an argument" has_arg me
    no "create $c: nor me/$name" has_arg "me/$name"
  else
    yes "create $c: the repository is named ACCOUNT/NAME" has_arg "$acct/$name"
  fi
  is "create $c: origin is the new repository" "$gd/remotes/$owner/$name.git" "$(origin_path "$tmp/cr")"
  is "create $c: origin is the only remote" origin "$(git -C "$tmp/cr" remote)"
  is "create $c: nothing was pushed (the new repository has no refs)" 0 "$(nrefs "$gd/remotes/$owner/$name.git")"
  is "create $c: the caller's branches, checkout and files are as they were" "$before" "$(snap "$tmp/cr")"
  git -C "$tmp/cr" push -q origin develop 2>/dev/null; check "create $c: origin takes a push afterwards" 0 "$?"
done
unset RUNDIR

# a failing gh is not swallowed, and leaves no origin
newrepo cr; reset
FAKE_GH_FAIL=1 RUNDIR="$tmp/cr" runch create demo acme private; holds "create: a failing gh is not swallowed" [ "$RC" != 0 ]
yes "create: the failing gh was asked to create" call_starts repo create
is "create: a failing gh leaves no remote" "" "$(git -C "$tmp/cr" remote)"
# gh fails for a reason of its own (no visibility reaches it): same
# a repository that has an origin keeps it; the command fails
newrepo cr; git -C "$tmp/cr" remote add origin "https://example.test/keep.git"; reset
RUNDIR="$tmp/cr" runch create demo acme private; holds "create: a repository that already has origin is refused" [ "$RC" != 0 ]
contains "create: an existing origin: the message names origin" "origin" "$OUT$ERR"
is "create: an existing origin is left as it was" "https://example.test/keep.git" "$(git -C "$tmp/cr" remote get-url origin)"
unset RUNDIR

# refused before any gh call: a visibility that is not private or public, and missing arguments
for bad in internal Private PUBLIC secret ""; do
  newrepo cr; reset
  RUNDIR="$tmp/cr" runch create demo acme "$bad"; check "create: visibility '$bad'" "$EXIT_USAGE" "$RC"
  is "create: visibility '$bad': no gh call" 0 "$(ncalls)"
  is "create: visibility '$bad': no remote" "" "$(git -C "$tmp/cr" remote)"
  holds "create: visibility '$bad': a message" [ -n "$OUT$ERR" ]
  contains "create: visibility '$bad': the message names the visibility" "visibility" "$(tr 'A-Z' 'a-z' <<<"$OUT$ERR")"
done
for a in "" "demo" "demo acme"; do
  newrepo cr; reset
  # shellcheck disable=SC2086
  RUNDIR="$tmp/cr" runch create $a; check "create with arguments '$a'" "$EXIT_USAGE" "$RC"
  is "create with arguments '$a': no gh call" 0 "$(ncalls)"
  is "create with arguments '$a': no remote" "" "$(git -C "$tmp/cr" remote)"
  contains "create with arguments '$a': the message names create" "create" "$OUT$ERR"
done
# arguments are arguments: nothing in NAME or ACCOUNT is run
for pos in name account; do
  newrepo cr; reset
  if [ "$pos" = name ]; then RUNDIR="$tmp/cr" runch create '$(touch '"$tmp"'/pwned4)' acme private
  else RUNDIR="$tmp/cr" runch create demo '`touch '"$tmp"'/pwned4`' private; fi
  holds "create: a hostile $pos is never run" [ ! -e "$tmp/pwned4" ]
done
unset RUNDIR

# an option-like NAME or ACCOUNT never reaches gh as a flag: `--push` would make gh push, `-x` is any other flag. Exit 2 before gh,
# no remote. (NAME and ACCOUNT are letters, digits and `.` `_` `-`; neither may start with `-`, and ACCOUNT has no `.` or `_`.)
for bad in "--push me private" "-x acme private" "--push acme public" "- me private" "demo --push private" "demo -x private" "demo - public" "me/x acme private" "demo acme/x private"; do
  newrepo cr; reset
  # shellcheck disable=SC2086
  RUNDIR="$tmp/cr" runch create $bad; check "create $bad" "$EXIT_USAGE" "$RC"
  is "create $bad: no gh call" 0 "$(ncalls)"
  no "create $bad: no --push reaches gh" has_arg --push
  is "create $bad: no remote" "" "$(git -C "$tmp/cr" remote)"
  holds "create $bad: a message" [ -n "$OUT$ERR" ]
done
unset RUNDIR

# GH_REPO never reaches gh
newrepo cr; reset
GH_REPO=someone/else RUNDIR="$tmp/cr" runch create demo acme private; check "GH_REPO exported: create" 0 "$RC"
holds "GH_REPO exported, create: gh was called" [ "$(ncalls)" -ge 1 ]
is "GH_REPO exported, create: every gh call saw an empty GH_REPO" "" "$(awk 'length($0) > 0' "$gd/gh-repo")"
unset RUNDIR

# gh missing: exit 2 saying gh, no remote
newrepo cr
out="$(cd "$tmp/cr" && PATH="$nogh" "$(command -v bash)" "$ch" create demo acme private 2>&1)"; rc=$?; check "create: gh missing" "$EXIT_USAGE" "$rc"
contains "create: gh missing: says gh" "gh" "$out"
is "create: gh missing: no remote" "" "$(git -C "$tmp/cr" remote)"

real_gh_check "$FAKE_GH_ALL"

[ "$fails" -eq 0 ] || exit 1   # not `exit "$fails"`: 256 failures would wrap to a pass
exit 0
