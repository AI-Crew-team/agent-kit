#!/usr/bin/env bash
# Programs a Linux install may lack. Without lsof no merged worktree is removed, nothing hangs, and doctor and the sup
# leftover list say why. Without sqlite3 doctor warns where T3 Code is used. Without uuidgen the stage loop still makes a
# session id. Fixtures are made up; PATH is a folder of links to every command but the hidden ones.
source "$(dirname "$0")/../lib/lib.sh"
readonly HIDDEN=" lsof sqlite3 uuidgen "
readonly DEADLINE_SECONDS=120   # far above any real run, also on a loaded machine: reached only by a command that hangs
readonly HOLD_SECONDS=600
readonly EXIT_KEPT=1
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; holder=""
trap '[ -z "$holder" ] || kill "$holder" 2>/dev/null; rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME"
unset AGENT_KIT_SETTINGS AGENT_KIT_PROJECT T3CODE_HOME
export AGENT_KIT_HELD="$tmp/held"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null

bare="$tmp/bin"; mkdir -p "$bare"
for d in $(tr ':' ' ' <<<"$PATH") /usr/bin /bin /usr/sbin /sbin; do
  for f in "$d"/*; do
    case "$HIDDEN" in *" ${f##*/} "*) continue ;; esac
    [ ! -x "$f" ] || [ -d "$f" ] || [ -e "$bare/${f##*/}" ] || ln -s "$f" "$bare/${f##*/}"
  done
done
[ -z "$(PATH="$bare" command -v lsof)" ] || { echo "  fixture: lsof is still on PATH"; fails=$((fails+1)); }
# bounded COMMAND...: the command with the hidden programs off PATH; one that does not end is killed with its children.
bounded() { PATH="$bare" perl "$src/tests/lib/bounded.pl" "$DEADLINE_SECONDS" "$@"; }

# --- without lsof a merged worktree is kept ----------------------------------------------------------------------------
repo="$tmp/repo"; wt="$repo.worktrees/busy"
git init -q -b main "$repo"
git -C "$repo" config user.email t@example.com; git -C "$repo" config user.name t; git -C "$repo" config commit.gpgsign false
printf '{"environments": {"dev": {"branch": "develop"}, "prod": {"branch": "main"}}}\n' >"$repo/agent-kit.json"
git -C "$repo" add -A; git -C "$repo" commit -q -m C0; git -C "$repo" checkout -q -b develop
git -C "$repo" worktree add -q -b feat/busy "$wt"
echo work >"$wt/work.txt"; git -C "$wt" add -A; git -C "$wt" commit -q -m work
git -C "$repo" merge -q --no-ff -m "Merge branch 'feat/busy'" feat/busy
( cd "$wt" && exec sleep "$HOLD_SECONDS" ) & holder=$!

out="$(cd "$repo" && bounded "$src/kit/bin/landing/sweep" --landed 2>&1)"; check "no lsof: sweep exit" 0 $?
[ -d "$wt" ] || { echo "  no lsof: sweep removed a worktree it could not check"; fails=$((fails+1)); }
out="$(cd "$repo" && bounded "$src/kit/bin/landing/sweep" --landed --dry-run 2>&1)"
contains "no lsof: the dry run says why it stays" "kept $wt: cannot tell whether a process uses it" "$out"
out="$(cd "$repo" && bounded "$src/kit/bin/landing/retire-worktree" --unused "$wt" 2>&1)"; check "no lsof: retire-worktree keeps it" "$EXIT_KEPT" $?
contains "no lsof: retire-worktree says why" "cannot tell whether a process uses it" "$out"
[ -d "$wt" ] || { echo "  no lsof: retire-worktree removed the worktree"; fails=$((fails+1)); }

out="$(bounded "$src/kit/skills/sup/scripts/leftovers.sh" "$repo" 2>&1)"; check "no lsof: leftovers exit" 0 $?
contains "no lsof: leftovers says what it cannot list" "lsof is not installed" "$out"

# The same fixture with lsof goes once nothing is in it, so the cases above kept a worktree that was due.
kill "$holder" 2>/dev/null; wait "$holder" 2>/dev/null; holder=""
if command -v lsof >/dev/null 2>&1; then
  out="$(cd "$repo" && "$src/kit/bin/landing/sweep" --landed 2>&1)"
  [ ! -e "$wt" ] || { echo "  with lsof: the merged worktree stayed: $out"; fails=$((fails+1)); }
else echo "  lsof is not installed here, so the case with it is not run"; fi

# --- doctor names the missing package: a warning, never a failure ------------------------------------------------------
kit="$tmp/kit"; prof="$tmp/profile"; mkdir -p "$kit/bin" "$kit/skills/alpha" "$kit/settings/claude" "$prof"
cp -R "$src"/kit/bin/. "$kit/bin/"; cp "$src/kit/budgets.json" "$src/kit/tiers.json" "$kit/"
printf -- '---\nname: alpha\ndescription: Does alpha things.\nmetadata:\n  origin: own\n  licence: MIT\n  share: yes\n---\nBody\n' >"$kit/skills/alpha/SKILL.md"
echo '{"permissions": {"deny": ["NotebookEdit"]}}' >"$kit/settings/claude/base.json"
"$kit/bin/install" --profile "$prof" >/dev/null 2>&1 || { echo "  fixture: install failed"; exit 1; }
doc() { out="$(bounded "$kit/bin/doctor" --profile "$prof" 2>&1 </dev/null)"; rc=$?; }
warned() { /usr/bin/grep "^  warn .*$1" <<<"$out" || true; }

doc; check "no lsof: doctor exit" 0 "$rc"
contains "no lsof: a warning that names the package" "install the lsof package" "$(warned lsof)"
[ -z "$(warned sqlite3)" ] || { echo "  no T3 Code: doctor asks for sqlite3"; fails=$((fails+1)); }
mkdir -p "$HOME/.t3/userdata"; : >"$HOME/.t3/userdata/statev2.sqlite"; doc
check "T3 Code and no sqlite3: doctor exit" 0 "$rc"
contains "T3 Code and no sqlite3: a warning with the Fedora name" "Fedora: sqlite" "$(warned sqlite3)"
printf '#!/bin/sh\nexit 0\n' >"$bare/sqlite3"; printf '#!/bin/sh\nexit 0\n' >"$bare/lsof"; chmod +x "$bare/sqlite3" "$bare/lsof"; doc
[ -z "$(warned lsof)$(warned sqlite3)" ] || { echo "  both there: doctor still warns"; fails=$((fails+1)); }
# An older git: undoing a release needs 2.40, and Debian 12 has 2.39.
real_git="$(command -v git)"; rm -f "$bare/git"
fake_git() { printf '#!/bin/sh\n[ "$1" != --version ] || { echo "git version %s"; exit 0; }\nexec "%s" "$@"\n' "$1" "$real_git" >"$bare/git"; chmod +x "$bare/git"; }
for v in 2.39.5 2.9.1 1.99.0; do fake_git "$v"; doc; check "git $v: doctor exit" 0 "$rc"; contains "git $v: a warning with both versions" "git is $v" "$(warned "git is")"; done
for v in 2.40.0 "2.50.1 (Apple Git-155)" 3.0.0 2.100.0; do fake_git "$v"; doc; [ -z "$(warned 'git is')" ] || { echo "  git $v: doctor warns"; fails=$((fails+1)); }; done
rm -f "$bare/sqlite3" "$bare/lsof"

# --- the stage loop's session id without uuidgen -----------------------------------------------------------------------
new_id="$(sed -n '/^new_session_id()/,/^}/p' "$src/kit/bin/slices/session-lib.sh")"
printf 'ABCD-0001\n' >"$tmp/kernel-uuid"
out="$(PATH="$bare" bash -c 'KERNEL_UUID_FILE="$1"; eval "$2"; new_session_id' _ "$tmp/kernel-uuid" "$new_id")"
[ "$out" = abcd-0001 ] || { echo "  no uuidgen: want the kernel's id in lower case, got '$out'"; fails=$((fails+1)); }
out="$(PATH="$bare" bash -c 'KERNEL_UUID_FILE="$1"; eval "$2"; new_session_id' _ "$tmp/absent" "$new_id")"
[ -z "$out" ] || { echo "  no uuidgen and no kernel file: want no id, got '$out'"; fails=$((fails+1)); }

[ "$fails" = 0 ] && echo "missing-programs: all tests pass"
exit "$fails"
