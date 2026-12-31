#!/usr/bin/env bash
# kit/bin/projects/refresh-merge-script: replaces an unedited, older release merge script in a project, as a request into the dev branch.
# Every project is a fixture repository with a bare origin. Its open_item pushes the branch and prints a made-up link.
source "$(dirname "$0")/../lib/lib.sh"
readonly EXIT_FAILED=1 EXIT_USAGE=2
readonly DEV=develop SCRIPT=scripts/code-host.sh HOST=gitlab.sh
readonly LINK=https://host.test/cr/1
readonly OFF=off SHA_BITS=256 EXECUTABLE=100755
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL="$tmp/gitconfig"
git config --file "$GIT_CONFIG_GLOBAL" user.name t; git config --file "$GIT_CONFIG_GLOBAL" user.email t@example.com
unset AGENT_KIT_PROJECT AGENT_KIT_REFRESH_MERGE_SCRIPT
export AGENT_KIT_AUTO_LAND_PROJECTS="$tmp/projects.txt" AGENT_KIT_AUTO_LAND_LOG="$tmp/auto-land.jsonl"
export AGENT_KIT_AUTO_LAND_LOCK_DIR="$tmp/lock" AGENT_KIT_OPEN_REQUEST_POLL=0

# A copy of the kit whose list knows one more, older version of the script: the tests need an old copy that is unedited.
kit="$tmp/kit"; cp -R "$src/kit" "$kit"
templates="$kit/templates/project/code-hosts"
old="$tmp/old.sh"; { cat "$templates/$HOST"; echo "# an older version"; } >"$old"
echo "$(shasum -a "$SHA_BITS" <"$old" | cut -d' ' -f1)  $HOST" >>"$templates/released.sha256"
tool="$kit/bin/projects/refresh-merge-script"

cat >"$tmp/open.sh" <<OPEN
#!/bin/sh
cat >"$tmp/request.md"
[ ! -e "$tmp/refuse" ] || { echo "host refused" >&2; exit 1; }
git push -q origin HEAD || exit 1
[ ! -e "$tmp/refuse-after-push" ] || { echo "host stopped" >&2; exit 1; }
echo "text: written"; echo "$LINK"
OPEN

# A code host that shows no checks for the request, so the merge waits for a local pass of the project's check.
cat >"$tmp/driver.sh" <<DRIVER
#!/usr/bin/env bash
case "\$1" in
  info) echo '{"driver":"fake","change_requests":true,"viewer":"v","default_branch":"develop","merge_methods":["squash"],"closes":null}' ;;
  list) echo "$LINK" ;;
  find) ;;
  snapshot)
    branch="\$(git --git-dir="\$(git remote get-url origin)" for-each-ref --format='%(refname:short)' 'refs/heads/chore/*')"
    jq -n --arg url "$LINK" --arg branch "\$branch" --arg head "\$(git --git-dir="\$(git remote get-url origin)" rev-parse "\$branch")" '
      {url: \$url, state: "open", draft: false, title: "t", body: "", base: "develop", branch: \$branch, head: \$head,
       head_date: "2026-12-01T10:00:00Z", created: "2026-12-01T09:00:00Z", labels: [], merge: "clean", decision: "none",
       queued: false, merge_commit: null, viewer: "v", checks: [], talk: [], head_marks: [], unresolved: []}' ;;
  *) exit 3 ;;
esac
DRIVER

bad() { echo "  $1"; fails=$((fails+1)); }
# project NAME [ADAPTER-FILTER] [SCRIPT-SOURCE]: sets P (the main folder) and O (its origin); the script is the older version.
project() {
  P="$tmp/$1"; O="$tmp/$1.git"
  git init -q --bare -b main "$O"; git init -q -b "$DEV" "$P"; git -C "$P" remote add origin "$O"
  mkdir -p "$P/scripts"; cp "${3:-$old}" "$P/$SCRIPT"; chmod +x "$P/$SCRIPT"; echo .worktrees/ >"$P/.gitignore"
  jq -n --arg open "sh $tmp/open.sh" --arg merge "bash $SCRIPT merge" \
    '{environments: {dev: {branch: "develop"}, prod: {branch: "main"}}, auto_merge: {},
      code_host: {driver: "false", open_item: $open, merge: $merge}}' | jq "${2:-.}" >"$P/agent-kit.json"
  git -C "$P" add -A; git -C "$P" commit -q -m "chore: start"; git -C "$P" push -q origin "$DEV"
}
run() { out="$(bash "$tool" "$@" 2>&1)"; rc=$?; }
pushed() { git --git-dir="$O" for-each-ref --format='%(refname:short)' 'refs/heads/chore/*'; }
untouched() {   # untouched LABEL: no branch here or on origin, no worktree, a clean main folder
  [ -z "$(pushed)" ] || bad "$1: a branch was pushed"
  [ -z "$(git -C "$P" branch --list 'chore/*')" ] || bad "$1: a branch was left"
  [ ! -e "$P/.worktrees" ] || [ -z "$(ls "$P/.worktrees")" ] || bad "$1: a worktree was left"
  [ -z "$(git -C "$P" status --porcelain)" ] || bad "$1: the main folder changed"
}

# --- the list knows every script the kit ships now ---------------------------------------------------------------------
for f in git github gitlab; do
  grep -q "^$(shasum -a "$SHA_BITS" <"$src/kit/templates/project/code-hosts/$f.sh" | cut -d' ' -f1)  $f.sh$" \
    "$src/kit/templates/project/code-hosts/released.sha256" || bad "released.sha256 lacks the current $f.sh: add its line"
done

# --- an unedited older copy is replaced through a request ---------------------------------------------------------------
project old
run --dry-run "$P"; check "dry run: exit" 0 "$rc"; contains "dry run" "old: would replace $SCRIPT" "$out"; untouched "dry run"
echo mine >"$P/notes.txt"; before="$(git -C "$P" status --porcelain; git -C "$P" rev-parse HEAD)"
run "$P"; check "replace: exit" 0 "$rc"; contains "replace: the link" "old: opened $LINK" "$out"
[ "$before" = "$(git -C "$P" status --porcelain; git -C "$P" rev-parse HEAD)" ] || bad "replace: the main folder changed"
branch="$(pushed)"; [ -n "$branch" ] || bad "replace: no branch on origin"
git --git-dir="$O" show "$branch:$SCRIPT" | cmp -s - "$templates/$HOST" || bad "replace: the pushed script is not the kit's"
[ "$(git --git-dir="$O" diff --name-only "$DEV" "$branch")" = "$SCRIPT" ] || bad "replace: another file changed"
git --git-dir="$O" ls-tree "$branch" "$SCRIPT" | grep -q '^'"$EXECUTABLE" || bad "replace: the script lost its executable bit"
(cd "$P/.worktrees/${branch#*/}" && bash "$kit/bin/checks/project-checks" . --only release-merge-current >/dev/null) || bad "replace: the check still fails"
run "$P"; check "again: exit" 0 "$rc"; contains "again" "waits: the branch $branch" "$out"
git -C "$P" worktree remove --force "$P/.worktrees/${branch#*/}"; git -C "$P" branch -q -D "$branch"
run "$P"; check "again from another computer: exit" 0 "$rc"; contains "again from another computer" "waits: the branch $branch is already on origin" "$out"
[ -z "$(git -C "$P" branch --list 'chore/*')" ] || bad "again from another computer: a branch was made"

# --- what holds the merge is said ---------------------------------------------------------------------------------------
project find-fails; run "$P"; contains "a request nobody recorded" "find-fails: open-request: " "$out"; contains "a request nobody recorded" "not recorded" "$out"
project no-host-checks ".code_host.driver = \"bash $tmp/driver.sh\" | .check = \"true\""
run "$P"; check "no checks on the host: exit" 0 "$rc"; contains "no checks on the host" "no-host-checks: merge: waits: the host shows no check" "$out"

# --- copies and projects it leaves alone --------------------------------------------------------------------------------
{ cat "$old"; echo "# mine"; } >"$tmp/edited.sh"
project edited . "$tmp/edited.sh"; run "$P"; check "edited: exit" 0 "$rc"; contains "edited" "edited: kept $SCRIPT" "$out"; untouched edited
silent() { run "$P"; check "$1: exit" 0 "$rc"; [ -z "$out" ] || bad "$1: expected no output, got: $out"; untouched "$1"; }
project current . "$templates/$HOST"; silent current
project no-auto-merge 'del(.auto_merge)'; silent no-auto-merge
project auto-merge-off '.auto_merge = false'; silent auto-merge-off
project own-command '.code_host.merge = "sh -c \"echo refused; exit 1\""'; silent own-command
project outside '.code_host.merge = "bash ../elsewhere/code-host.sh merge"'; silent outside
project not-ignored; echo nothing >"$P/.gitignore"; git -C "$P" commit -qam "chore: ignore nothing"; git -C "$P" push -q origin "$DEV"
run "$P"; check "not ignored: exit" 0 "$rc"; contains "not ignored" "add .worktrees/ to .gitignore" "$out"; untouched not-ignored

# --- failures ----------------------------------------------------------------------------------------------------------
project refused; : >"$tmp/refuse"
run "$P"; check "host refuses: exit" "$EXIT_FAILED" "$rc"; contains "host refuses" "refused: failed: no request was opened" "$out"; untouched "host refuses"
rm "$tmp/refuse"; run "$P"; check "host refuses, then not: exit" 0 "$rc"; contains "host refuses, then not" "opened $LINK" "$out"
project hook; printf '#!/bin/sh\necho no such message >&2\nexit 1\n' >"$P/.git/hooks/commit-msg"; chmod +x "$P/.git/hooks/commit-msg"
run "$P"; check "hook refuses: exit" "$EXIT_FAILED" "$rc"; contains "hook refuses" "the commit was refused" "$out"; untouched "hook refuses"
project checkout-hook; printf '#!/bin/sh\nexit 1\n' >"$P/.git/hooks/post-checkout"; chmod +x "$P/.git/hooks/post-checkout"
run "$P"; check "checkout hook fails: exit" "$EXIT_FAILED" "$rc"; contains "checkout hook fails" "could not make the worktree" "$out"; untouched "checkout hook fails"
rm "$P/.git/hooks/post-checkout"; run "$P"; contains "checkout hook fails, then not" "opened $LINK" "$out"
project pushed-first; : >"$tmp/refuse-after-push"
run "$P"; check "the host fails after the push: exit" "$EXIT_FAILED" "$rc"; contains "the host fails after the push" "failed: the change is on chore/" "$out"
[ -n "$(pushed)" ] && [ -n "$(git -C "$P" branch --list 'chore/*')" ] || bad "the host fails after the push: the branch is gone"
rm "$tmp/refuse-after-push"
run --bogus; check "unknown argument: exit" "$EXIT_USAGE" "$rc"

# --- the hourly merge's list, and the switch ----------------------------------------------------------------------------
project listed; printf '%s\n' "$tmp/gone" "$P" >"$AGENT_KIT_AUTO_LAND_PROJECTS"
out="$(AGENT_KIT_REFRESH_MERGE_SCRIPT="$OFF" bash "$tool" 2>&1)"; check "off: exit" 0 $?; [ -z "$out" ] || bad "off: expected no output"; untouched off
run; check "a listed folder that is gone: exit" "$EXIT_FAILED" "$rc"
contains "a listed folder that is gone" "gone: failed: no such folder" "$out"; contains "the next project still runs" "listed: opened $LINK" "$out"

[ "$fails" = 0 ] && echo "refresh-merge-script: all tests pass"
exit "$fails"
