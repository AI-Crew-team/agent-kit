#!/usr/bin/env bash
# kit/bin/checks/commit-hooks and the hooks it places (kit/templates/git-hooks/commit-msg and pre-push): git's template folder, one repo,
# --check, a foreign hook, core.hooksPath, and where the hook applies (adapter, no remote, owners file).
source "$(dirname "$0")/../lib/lib.sh"
readonly EXIT_FOUND=1
readonly EXIT_USAGE=2
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL="$HOME/.gitconfig" XDG_CONFIG_HOME="$HOME/.config"
export AGENT_KIT_COMMIT_OWNERS="$tmp/owners.txt"
unset AGENT_KIT_PROJECT CLAUDE_CONFIG_DIR
tool="$src/kit/bin/checks/commit-hooks"
hook_src="$src/kit/templates/git-hooks/commit-msg"
checker_src="$src/kit/templates/project/check-commits.sh"
git config --global user.email t@example.com; git config --global user.name t; git config --global commit.gpgsign false
is() { [ "$2" = "$3" ] || { echo "  $1: expected '$2', got '$3'"; fails=$((fails+1)); }; }
# try REPO MESSAGE: commit a new file in REPO with MESSAGE through the hooks; prints git's output, returns git's code.
try() { local f; f="$(mktemp "$1/f.XXXXXX")"; echo "$f" >"$f"; git -C "$1" add -A; git -C "$1" commit -q -m "$2" 2>&1; }

[ -x "$tool" ] || { echo "  commit-hooks: $tool is not executable"; fails=$((fails+1)); }
[ -x "$hook_src" ] || { echo "  commit-hooks: $hook_src is not executable"; fails=$((fails+1)); }

# --- usage -----------------------------------------------------------------------------------------------------------------
"$tool" >/dev/null 2>&1; check "no command" "$EXIT_USAGE" $?
"$tool" nonsense >/dev/null 2>&1; check "unknown command" "$EXIT_USAGE" $?
"$tool" machine --nope >/dev/null 2>&1; check "unknown option" "$EXIT_USAGE" $?
"$tool" repo "$tmp/none" >/dev/null 2>&1; check "repo: a folder that does not exist" "$EXIT_USAGE" $?
mkdir -p "$tmp/plain"; "$tool" repo "$tmp/plain" >/dev/null 2>&1; check "repo: not a git repo" "$EXIT_USAGE" $?

# --- machine: sets init.templateDir and fills it ---------------------------------------------------------------------------
out="$("$tool" machine --check 2>&1)"; rc=$?; check "machine --check before setup" "$EXIT_FOUND" "$rc"
contains "machine --check before setup: names the fix" "kit-bin/checks/commit-hooks machine" "$out"
is "machine --check sets nothing" "" "$(git config --global --get init.templateDir)"
out="$("$tool" machine 2>&1)"; rc=$?; check "machine" 0 "$rc"
tdir="$XDG_CONFIG_HOME/git/template"
is "machine: init.templateDir" "$tdir" "$(git config --global --get init.templateDir)"
cmp -s "$hook_src" "$tdir/hooks/commit-msg" || { echo "  machine: the hook was not copied"; fails=$((fails+1)); }
cmp -s "$checker_src" "$tdir/hooks/check-commits.sh" || { echo "  machine: the checker was not copied"; fails=$((fails+1)); }
[ -x "$tdir/hooks/commit-msg" ] || { echo "  machine: the hook is not executable"; fails=$((fails+1)); }
for f in pre-push hook-scope.sh check-branch.sh; do
  [ -f "$tdir/hooks/$f" ] || { echo "  machine: $f was not copied"; fails=$((fails+1)); }
done
[ -x "$tdir/hooks/pre-push" ] || { echo "  machine: the pre-push hook is not executable"; fails=$((fails+1)); }
out="$("$tool" machine --check 2>&1)"; rc=$?; check "machine --check after setup" 0 "$rc"
out="$("$tool" machine 2>&1)"; rc=$?; check "machine again changes nothing" 0 "$rc"
contains "machine again: says it is in place" "has the kit's commit-msg hook" "$out"
echo "# old" >>"$tdir/hooks/check-commits.sh"
out="$("$tool" machine --check 2>&1)"; rc=$?; check "machine --check with a stale copy" "$EXIT_FOUND" "$rc"
contains "stale copy: says older" "older copy" "$out"
"$tool" machine >/dev/null 2>&1
cmp -s "$checker_src" "$tdir/hooks/check-commits.sh" || { echo "  machine: a stale copy was not refreshed"; fails=$((fails+1)); }

# An init.templateDir that is already set is used as it is, a ~ in it included.
# shellcheck disable=SC2088  # a literal ~ on purpose: git expands it, the tool must too
git config --global init.templateDir "~/own-template"
"$tool" machine >/dev/null 2>&1; check "machine with an init.templateDir already set" 0 $?
[ -f "$HOME/own-template/hooks/commit-msg" ] || { echo "  machine: did not use the init.templateDir that was set"; fails=$((fails+1)); }
# shellcheck disable=SC2088  # a literal ~ on purpose: git expands it, the tool must too
is "machine: leaves init.templateDir as it was" "~/own-template" "$(git config --global --get init.templateDir)"
printf '#!/bin/sh\n# someone else\nexit 0\n' >"$HOME/own-template/hooks/commit-msg"
out="$("$tool" machine 2>&1)"; rc=$?; check "machine with a foreign hook in the template" "$EXIT_FOUND" "$rc"
contains "foreign hook: names it" "has its own commit-msg hook" "$out"
is "foreign hook: left alone" "# someone else" "$(sed -n 2p "$HOME/own-template/hooks/commit-msg")"
git config --global init.templateDir "$tdir"

# --- a repo in a temp folder is skipped unless AGENT_KIT_COMMIT_HOOK=on ------------------------------------------------------
git init -q -b main "$tmp/intemp"
out="$(try "$tmp/intemp" "work 7")"; rc=$?; check "a repo in the temp folder: the hook does nothing" 0 "$rc"
out="$(AGENT_KIT_COMMIT_HOOK=on try "$tmp/intemp" "work 8")"; rc=$?; check "AGENT_KIT_COMMIT_HOOK=on: checked in the temp folder" "$EXIT_FOUND" "$rc"
export AGENT_KIT_COMMIT_HOOK=on

# --- new repos get the hook; where it applies ------------------------------------------------------------------------------
git init -q -b main "$tmp/noremote"
[ -f "$tmp/noremote/.git/hooks/commit-msg" ] || { echo "  git init did not copy the hook"; fails=$((fails+1)); }
out="$(try "$tmp/noremote" "add stuff")"; rc=$?; check "no remote: a bad message is refused" "$EXIT_FOUND" "$rc"
contains "no remote: says why" "is not 'type(scope)!: description'" "$out"
out="$(try "$tmp/noremote" "feat: add stuff")"; rc=$?; check "no remote: a good message" 0 "$rc"

printf '# mine\nOwnerA\n  owner-b  \n' >"$AGENT_KIT_COMMIT_OWNERS"
i=0
for url in "git@github.com:ownera/x.git" "https://github.com/OWNER-B/x" "ssh://git@example.com:22/ownera/x.git" "https://user@gitlab.com/owner-b/g/x.git"; do
  i=$((i + 1)); r="$tmp/listed-$i"; git init -q -b main "$r"; git -C "$r" remote add origin "$url"
  out="$(try "$r" "bad message")"; rc=$?; check "listed owner ($url): refused" "$EXIT_FOUND" "$rc"
done
r="$tmp/other"; git init -q -b main "$r"; git -C "$r" remote add origin "git@github.com:someone/x.git"
out="$(try "$r" "bad message")"; rc=$?; check "another owner: the hook does nothing" 0 "$rc"
git -C "$r" remote add fork "git@github.com:ownera/x.git"
out="$(try "$r" "bad message")"; rc=$?; check "one remote of a listed owner is enough" "$EXIT_FOUND" "$rc"
r="$tmp/localremote"; git init -q -b main "$r"; git -C "$r" remote add origin "$tmp/noremote"
out="$(try "$r" "bad message")"; rc=$?; check "a remote that is a local path has no owner" 0 "$rc"
rm -f "$AGENT_KIT_COMMIT_OWNERS"
r="$tmp/noowners"; git init -q -b main "$r"; git -C "$r" remote add origin "git@github.com:ownera/x.git"
out="$(try "$r" "bad message")"; rc=$?; check "no owners file: a repo with a remote is left alone" 0 "$rc"
echo '{}' >"$r/agent-kit.json"
out="$(try "$r" "bad message")"; rc=$?; check "an adapter makes it apply" "$EXIT_FOUND" "$rc"
r="$tmp/privadapter"; git init -q -b main "$r"; git -C "$r" remote add origin "git@github.com:someone/x.git"
mkdir -p "$r/private"; echo '{}' >"$r/private/agent-kit.json"; mkdir -p "$r/.git/info"; echo private/ >"$r/.git/info/exclude"
out="$(try "$r" "bad message")"; rc=$?; check "private/agent-kit.json makes it apply" "$EXIT_FOUND" "$rc"
git -C "$r" commit -q --allow-empty -m "chore: first" 2>/dev/null
git -C "$r" worktree add -q "$tmp/privadapter-wt" -b wt >/dev/null 2>&1
out="$(try "$tmp/privadapter-wt" "bad message")"; rc=$?; check "private adapter, from a linked worktree" "$EXIT_FOUND" "$rc"
rm "$r/.git/hooks/check-commits.sh"
out="$(try "$r" "feat: fine")"; rc=$?; check "the checker is missing: refused" "$EXIT_FOUND" "$rc"
contains "missing checker: names the fix" "commit-hooks repo" "$out"

# --- repo ------------------------------------------------------------------------------------------------------------------
git config --global --unset init.templateDir
r="$tmp/repo"; git init -q -b main "$r"
[ ! -e "$r/.git/hooks/commit-msg" ] || { echo "  fixture: the repo already has a hook"; fails=$((fails+1)); }
out="$("$tool" repo "$r" --check 2>&1)"; rc=$?; check "repo --check without the hook" "$EXIT_FOUND" "$rc"
contains "repo --check: names the fix" "kit-bin/checks/commit-hooks repo $r" "$out"
out="$( cd "$r" && "$tool" repo 2>&1 )"; rc=$?; check "repo in the current folder" 0 "$rc"
cmp -s "$hook_src" "$r/.git/hooks/commit-msg" || { echo "  repo: the hook was not copied"; fails=$((fails+1)); }
out="$("$tool" repo "$r" --check 2>&1)"; rc=$?; check "repo --check with the hook" 0 "$rc"
git -C "$r" commit -q --allow-empty -m "chore: first" 2>/dev/null
git -C "$r" worktree add -q "$tmp/repo-wt" -b wt >/dev/null 2>&1
out="$(try "$tmp/repo-wt" "bad message")"; rc=$?; check "a linked worktree uses the repo's hook" "$EXIT_FOUND" "$rc"
out="$("$tool" repo "$tmp/repo-wt" --check 2>&1)"; rc=$?; check "repo --check from a linked worktree" 0 "$rc"

r="$tmp/foreign"; git init -q -b main "$r"; printf '#!/bin/sh\n# lefthook\nexit 0\n' >"$r/.git/hooks/commit-msg"
out="$("$tool" repo "$r" 2>&1)"; rc=$?; check "repo with a foreign hook" "$EXIT_FOUND" "$rc"
contains "foreign repo hook: says how to add the check" "check-commits.sh\" --commit-msg" "$out"
[ -x "$r/.git/hooks/pre-push" ] || { echo "  foreign commit-msg hook: the pre-push hook was not put in anyway"; fails=$((fails+1)); }
is "foreign repo hook: left alone" "# lefthook" "$(sed -n 2p "$r/.git/hooks/commit-msg")"

printf 'commit-msg:\n  commands:\n    cc:\n      run: bash scripts/check-commits.sh --commit-msg {1}\n' >"$r/lefthook.yml"
out="$("$tool" repo "$r" --check 2>&1)"; rc=$?; check "a lefthook config that runs the checker" 0 "$rc"
contains "lefthook config: names it" "hook manager runs check-commits.sh" "$out"

r="$tmp/hookspath"; git init -q -b main "$r"; git -C "$r" config core.hooksPath .husky
out="$("$tool" repo "$r" 2>&1)"; rc=$?; check "repo with core.hooksPath" "$EXIT_FOUND" "$rc"
contains "core.hooksPath: names it" "core.hooksPath" "$out"
[ ! -e "$r/.git/hooks/commit-msg" ] || { echo "  core.hooksPath: a hook was written anyway"; fails=$((fails+1)); }
mkdir -p "$r/.husky"; printf 'bash scripts/check-commits.sh --commit-msg "$1"\n' >"$r/.husky/commit-msg"
out="$("$tool" repo "$r" --check 2>&1)"; rc=$?; check "husky runs only the commit checker" "$EXIT_FOUND" "$rc"
contains "husky without the branch check: names the step" "add a pre-push step" "$out"
printf 'bash scripts/check-branch.sh --pre-push\n' >"$r/.husky/pre-push"
out="$("$tool" repo "$r" --check 2>&1)"; rc=$?; check "a husky hook that runs the checker" 0 "$rc"


# --- pre-push: only a branch the push creates on the remote is checked --------------------------------------------------------
bare="$tmp/remote.git"; git init -q --bare "$bare"
r="$tmp/pusher"; git init -q -b main "$r"; "$tool" repo "$r" >/dev/null 2>&1
git -C "$r" remote add origin "$bare"; echo '{}' >"$r/agent-kit.json"
git -C "$r" commit -q --allow-empty -m "chore: first" 2>/dev/null
out="$(git -C "$r" push -q origin main 2>&1)"; rc=$?; check "push: main is never checked" 0 "$rc"
git -C "$r" branch codex/x
out="$(git -C "$r" push -q origin codex/x 2>&1)"; rc=$?; check "push: a new badly named branch is refused" "$EXIT_FOUND" "$rc"
contains "push: says why" "does not start with a type" "$out"
git -C "$r" branch feat/12-login-page
out="$(git -C "$r" push -q origin feat/12-login-page 2>&1)"; rc=$?; check "push: a good new branch" 0 "$rc"
git -C "$r" branch old-name; git -C "$r" push -q --no-verify origin old-name 2>/dev/null
git -C "$r" commit -q --allow-empty -m "chore: more" 2>/dev/null; git -C "$r" push -q --no-verify origin main 2>/dev/null
git -C "$r" checkout -q old-name; git -C "$r" merge -q --ff-only main 2>/dev/null
out="$(git -C "$r" push -q origin old-name 2>&1)"; rc=$?; check "push: a branch the remote has already is not checked" 0 "$rc"
out="$(git -C "$r" push -q origin --delete old-name 2>&1)"; rc=$?; check "push: a deletion is not checked" 0 "$rc"
echo '{"tracker": {"show": "true"}}' >"$r/agent-kit.json"
git -C "$r" branch chore/tidy
out="$(git -C "$r" push -q origin chore/tidy 2>&1)"; rc=$?; check "push: a tracker needs the id" "$EXIT_FOUND" "$rc"
# a bare repo (git clone --bare or --mirror gets the template hooks) is never checked
git clone -q --bare "$r" "$tmp/bare-clone.git" 2>/dev/null; "$tool" repo "$tmp/bare-clone.git" >/dev/null 2>&1
printf 'refs/heads/bad x refs/heads/bad 0000000000000000000000000000000000000000\n' | (cd "$tmp/bare-clone.git" && bash hooks/pre-push origin "$bare" >/dev/null 2>&1)
check "a bare repo: the pre-push hook does nothing" 0 $?
# a lefthook script that runs the branch checker counts
r="$tmp/lefthook-scripts"; git init -q -b main "$r"; git -C "$r" config core.hooksPath .lefthook-hooks
printf 'commit-msg:\n  commands:\n    cc:\n      run: bash scripts/check-commits.sh --commit-msg {1}\n' >"$r/lefthook.yml"
mkdir -p "$r/.lefthook/pre-push"; printf 'bash scripts/check-branch.sh --pre-push\n' >"$r/.lefthook/pre-push/push-checks.sh"
out="$("$tool" repo "$r" --check 2>&1)"; rc=$?; check "a lefthook script that runs the branch checker" 0 "$rc"

exit "$fails"
