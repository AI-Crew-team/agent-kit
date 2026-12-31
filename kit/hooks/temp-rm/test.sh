#!/usr/bin/env bash
# Reads its commands with push-guard/shell-reader.pl, runs under push-guard/guard.sh, asks agy-guard/denied.pl whether the
# deny list refuses the command and kit/bin/stages/scratch-clean whether a path is a temp one, and kit/bin/landing/worktree-guard.sh
# whether a worktree is finished (all named here so bin/tests-affected runs this suite when they change).
# Tests for the temp-rm hook: a PreToolUse hook on Bash. The deny list already refuses a recursive rm; when every target of
# such a command is a temp path or a finished worktree, the hook answers with the command to run instead. In every other
# case, a failure included, it says nothing. Fixtures lie under a made-up TMPDIR; what must be outside temp lies under
# /var/tmp, which is no temp root, so the suite runs wherever the checkout is. Exit code = failures.
# shellcheck disable=SC2016
set -uo pipefail
for v in $(env | sed -n 's/=.*//;/^GIT_/p'); do unset "$v"; done
here="$(cd "$(dirname "$0")" && pwd -P)"
kit="$(cd "$here/../.." && pwd)"
hook="$here/run.sh"
readonly OUTSIDE_PARENT=/var/tmp
readonly MARK='temp-rm: '
readonly SLOW_STUB_S=30 SHORT_DEADLINE_S=1 EXIT_STUB_CRASH=70
tmp="$(cd "$(mktemp -d)" && pwd -P)"
out_root="$(cd "$(mktemp -d "$OUTSIDE_PARENT/temp-rm-test.XXXXXX")" && pwd -P)"
trap 'rm -rf "$tmp" "$out_root"' EXIT
export TMPDIR="$tmp/temp" HOME="$out_root/home" AGENT_KIT_HELD="$tmp/held"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
mkdir -p "$TMPDIR" "$HOME"
unset AGENT_KIT_TEMP_RM AGENT_KIT_GUARD_DEADLINE
fails=0
fail() { echo "  $*"; fails=$((fails + 1)); }
[ -f "$hook" ] || fail "the hook does not exist: $hook"

t="$TMPDIR"; sc="$kit/bin/stages/scratch-clean"; sweep="$kit/bin/landing/sweep"
mkdir -p "$t/a/sub" "$t/b" "$t/sp ace's" "$t/claude-1/p/x/scratchpad/s" "$t/claude-1/p/x/tasks"
proj="$out_root/project"; mkdir -p "$proj/src"; echo x >"$proj/src/f"
ln -s "$proj" "$t/out-link"

# answer COMMAND [CWD] [HOOK]: the hook's whole output.
answer() {
  local input out rc
  input="$(jq -nc --arg cmd "$1" --arg d "${2-$proj}" '{hook_event_name: "PreToolUse", tool_name: "Bash", cwd: $d, tool_input: {command: $cmd}}')"
  out="$(bash "${3:-$hook}" <<<"$input" 2>/dev/null)"; rc=$?
  [ "$rc" = 0 ] || echo "exit $rc"
  printf '%s' "$out"
}
# told COMMAND [CWD]: the reason of the deny; nothing when the hook says nothing.
told() {
  local out; out="$(answer "$@")"
  [ -z "$out" ] && return 0
  jq -r 'select(.hookSpecificOutput.permissionDecision == "deny") | .hookSpecificOutput.permissionDecisionReason' <<<"$out" 2>/dev/null || printf '%s' "$out"
}
# says COMMAND WANT-COMMAND-LINE [CWD]: a deny whose second line is exactly WANT-COMMAND-LINE.
says() {
  local why line
  why="$(told "$1" "${3-$proj}")"
  [ "${why#"$MARK"}" != "$why" ] || { fail "want a deny for: $1 (got '$why')"; return 0; }
  line="$(sed -n 2p <<<"$why")"
  [ "$line" = "$2" ] || fail "for: $1: want command [$2], got [$line]"
}
silent() {   # silent COMMAND [CWD] [HOOK]
  local got; got="$(answer "$@")"
  [ -z "$got" ] || fail "want silence for: $1 (got '$got')"
}

# --- Speaks, with the exact command. ---
says "rm -rf $t/a" "$sc $t/a"
says "rm -rf $t/claude-1/p/x/scratchpad/s" "$sc $t/claude-1/p/x/scratchpad/s"
says "rm -rf $t/a $t/b" "$sc $t/a $t/b"
says "rm -rf \"$t/sp ace's\"" "$sc '$t/sp ace'\\''s'"
says "rm -rf $t/none/such" "$sc $t/none/such"
says "rm -rf a b" "$sc $t/a $t/b" "$t"
says "cd $t && rm -rf a" "$sc $t/a"
says "cd $t/a; rm -rf sub" "$sc $t/a/sub"
says "echo x && rm -rf $t/a" "$sc $t/a"
says "rm -f $t/b/one && rm -rf $t/a" "$sc $t/a"
says "rm -rf $t/a && rm -rf $t/b" "$sc $t/a $t/b"
says "bash -c 'rm -rf $t/a'" "$sc $t/a"
says "bash -c 'cd $t && rm -rf a'" "$sc $t/a"
says "eval rm -rf $t/a" "$sc $t/a"
says $'bash <<\'END\'\nrm -rf '"$t/a"$'\nEND' "$sc $t/a"
says "env X=1 rm -rf $t/a" "$sc $t/a"
says "command rm -rf $t/a" "$sc $t/a"
says "if true; then rm -rf $t/a; fi" "$sc $t/a"
says "rm -fr $t/a" "$sc $t/a"
says "rm -r $t/a" "$sc $t/a"
says "rm -R $t/a" "$sc $t/a"
says "rm -Rf $t/a" "$sc $t/a"
says "rm -r -f $t/a" "$sc $t/a"
says "rm -f -r $t/a" "$sc $t/a"
says "rm --recursive $t/a" "$sc $t/a"
says "rm -rf -- $t/a" "$sc $t/a"
says 'rm -rf "$TMPDIR/a"' "$sc $t/a"
says 'rm -rf $TMPDIR/a' "$sc $t/a"
says 'rm -rf "${TMPDIR}/a"' "$sc $t/a"
# A folder the command itself writes out in a variable, once, before the rm.
says "d=$t/a; rm -rf \"\$d\"" "$sc $t/a"
says "d=$t/a; wc -l \"\$d/f\" && rm -rf \"\$d\"" "$sc $t/a"
says "d=$t/a && rm -rf \$d/sub \${d}/x" "$sc $t/a/sub $t/a/x"
says "d='$t/sp ace'; rm -rf \"\$d\"" "$sc '$t/sp ace'"
says "/bin/rm -rf $t/a" "$sc $t/a"
says "\\rm -rf $t/a" "$sc $t/a"
contains_why="$(told "rm -rf $t/a && echo done")"
for want in "not the owner's no" "without asking the owner" "without the rm" "cannot tell whose"; do
  case "$contains_why" in *"$want"*) ;; *) fail "the reason lacks '$want': $contains_why" ;; esac
done
# The answer is a deny, never allow or ask.
[ "$(jq -r '.hookSpecificOutput | .hookEventName + " " + .permissionDecision' <<<"$(answer "rm -rf $t/a")")" = "PreToolUse deny" ] || fail "not a PreToolUse deny"

# --- The printed command really removes the folder. ---
mkdir -p "$t/gone/deep"
why="$(told "rm -rf $t/gone")"; run_it="$(sed -n 2p <<<"$why")"
[ -n "$run_it" ] && bash -c "$run_it" >/dev/null 2>&1 && [ ! -e "$t/gone" ] || fail "the printed command did not remove the folder: $run_it"
mkdir -p "$t/o'n e"
run_it="$(sed -n 2p <<<"$(told "rm -rf \"$t/o'n e\"")")"
[ -n "$run_it" ] && bash -c "$run_it" >/dev/null 2>&1 && [ ! -e "$t/o'n e" ] || fail "the quoted command did not remove the folder: $run_it"

# --- Silent: spellings the deny list misses. ---
silent "rm -vrf $t/a"
silent "rm -fR $t/a"
silent "rm --force --recursive $t/a"
silent "rm $t/a -rf"
silent "rm --rec $t/a"
# targets.pl still reads them: one of them on a real path keeps a listed rm on a temp path quiet.
silent "rm -rf $t/a && rm -vrf $proj"
silent "rm -rf $t/a && rm -fR $proj"
silent "rm -rf $t/a; rm --force --recursive $proj"
silent "rm -rf $t/a; rm $proj -rf"

# --- Silent: not a temp target. ---
silent "rm -rf $proj"
silent "rm -rf src" "$proj"
silent 'rm -rf "$HOME"'
silent "rm -rf ~"
silent "rm -rf ~/x"
silent "rm -rf ~other/x"
silent "rm -rf /"
silent "rm -rf /tmp"
silent "rm -rf $t"
silent "rm -rf $t/"
silent "rm -rf $t/."
silent "rm -rf ." "$t/a"
silent "rm -rf $t/out-link"
silent "rm -rf $t/out-link/src"
silent "rm -rf $t/a/../../../..$proj"
up="$(sed 's|/[^/]*|/..|g' <<<"$t")"   # one .. for each folder of the temp path
silent "rm -rf $t$up$out_root/outside"
silent "rm -rf $t/a $proj"
silent "rm -rf $t/a && rm -rf $proj"
silent "rm -rf $t/claude-1/p/x/tasks"

# --- Silent: not certain. ---
silent "rm -rf $t/\$X"
silent 'rm -rf "$X"'
silent "rm \$FLAGS $t/a; rm -rf $t/b"
silent "d=$proj; rm -rf \"\$d\""
silent "d=$t/a; d=$proj; rm -rf \"\$d\""
silent "d=$t/a; rm -rf \"\$d\" $proj"
silent "d=$t/a; rm -rf \"\$d\$X\""
silent "d=$t/a; rm -rf \"\$d/../../../../../..$proj\""
silent "d=$t/out-link; rm -rf \$d"
silent "d=$t; rm -rf \$d"
silent "d=$t/\$X; rm -rf \$d"
silent "d=\$(mktemp -d); rm -rf \$d"
silent "d='$t/sp ace'; rm -rf \$d"
silent "d='$t/*'; rm -rf \$d"
silent "d=~/x; rm -rf \$d"
silent "d=a; rm -rf \$d" "$t"
silent "d=$t/a rm -rf \$d"
silent "rm -rf \$d; d=$t/a"
silent "d=$t/a; read d; rm -rf \$d"
silent "d=$t/a; read -r d <list; rm -rf \$d"
silent "d=$t/a; for d in $proj; do rm -rf \$d; done"
silent "(d=$t/a); rm -rf \$d"
silent "true || d=$t/a; rm -rf \$d"
silent "if false; then d=$t/a; fi; rm -rf \$d"
silent "d=$t/a; eval \"\$Y\"; rm -rf \$d"
silent "d=$t/a; . ./env; rm -rf \$d"
silent "d=$t/a; source env; rm -rf \$d"
silent "d=$t/a; bash -c 'rm -rf \$d'"
silent "d=$t/a; printf -v d %s $proj; rm -rf \$d"
silent "d=$t/a; rm -rf \${d%/*}"
silent "d=$t/a; rm -rf \${d:-$proj}"
silent "rm -rf \$(cat list)"
silent "rm -rf $t/\`id\`"
silent 'rm -rf "$TMPDIR/`id`"'
silent 'rm -rf "$TMPDIR/$(id)"'
silent 'rm -rf "$TMPDIR/$X"'
silent 'rm -rf "$TMPDIR"'
silent "rm -rf $t/*"
silent "rm -rf '$t/*'"
silent "rm -rf $t/{a,b}"
silent "rm -rf $t/a?"
silent $'rm -rf "'"$t/a"$'\nb"'
silent 'rm -rf ""'
silent "rm -rf"
silent 'TMPDIR=/srv; rm -rf "$TMPDIR/a"'
silent 'export TMPDIR=/srv && rm -rf "$TMPDIR/a"'
silent "HOME=$proj; rm -rf \$HOME/src; rm -rf $t/a"
silent "cd \"\$X\" && rm -rf y" "$t"
silent "cd .. && rm -rf y" "$t/a/sub"
silent "cd && rm -rf y" "$t"
silent "pushd $t && rm -rf a"
silent "(cd $t); rm -rf a" "$t"
silent "cd $t || rm -rf a" "$t"
silent "cd $t & rm -rf a" "$t"
silent "rm -rf a" ""
silent "rm -rf a" "relative/dir"
silent "sudo rm -rf $t/a"
silent "doas rm -rf $t/a"
silent "sudo bash -c 'rm -rf $t/a'"
silent "ls | xargs rm -rf"
silent "xargs rm -rf $t/a"
silent "env -C $t rm -rf a"
silent "find $proj -exec rm -rf {} + ; rm -rf $t/a"
silent "find $t/a -exec rm -rf {} +"
silent "ssh host rm -rf /srv/x; rm -rf $t/a"
silent "ssh host 'rm -rf /srv/x'; rm -rf $t/a"
silent "docker run img /bin/rm -rf /srv; rm -rf $t/a"
silent $'python3 <<\'END\'\nimport os; os.system("rm -rf /srv")\nEND\nrm -rf '"$t/a"
silent "bash -c \"rm -rf \$X\"; rm -rf $t/a"
silent "eval \"\$X\"; rm -rf $t/a"
silent "echo 'rm -rf $t/a'"
silent "git commit -m 'rm -rf $t/a'"
silent "echo rm"
silent "grep -r rm $t"
silent "rm $t/a/file"
silent "rm -f $t/a/file"
silent "ls $t"

# --- Worktrees: a finished one in a session folder gets the sweep command. ---
git_() { git -c user.name=t -c user.email=t@example.com "$@"; }
repo="$out_root/repo"; git init -q -b main "$repo"; git_ -C "$repo" commit -q --allow-empty -m one
git -C "$repo" worktree add -q -b "done" "$repo/.worktrees/done" 2>/dev/null
git -C "$repo" worktree add -q -b dirty "$repo/.worktrees/dirty" 2>/dev/null; echo x >"$repo/.worktrees/dirty/new"
git -C "$repo" worktree add -q -b locked "$repo/.worktrees/locked" 2>/dev/null; git -C "$repo" worktree lock "$repo/.worktrees/locked"
git -C "$repo" worktree add -q -b elsewhere "$out_root/elsewhere" 2>/dev/null
says "rm -rf $repo/.worktrees/done" "cd $repo && $sweep --landed"
says "rm -rf .worktrees/done" "cd $repo && $sweep --landed" "$repo"
why="$(told "rm -rf $repo/.worktrees/done")"
case "$why" in *"if it stays, leave it"*) ;; *) fail "the worktree reason lacks what to do when it stays: $why" ;; esac
both="$(told "rm -rf $t/a $repo/.worktrees/done")"
[ "$(sed -n 2p <<<"$both")" = "$sc $t/a" ] && [ "$(sed -n 3p <<<"$both")" = "cd $repo && $sweep --landed" ] || fail "temp and worktree: $both"
silent "rm -rf $repo/.worktrees/dirty"
silent "rm -rf $repo/.worktrees/locked"
silent "rm -rf $out_root/elsewhere"
silent "rm -rf $repo"
silent "rm -rf $repo/.worktrees"
silent "rm -rf $repo/.worktrees/none"

# --- Failures and switches: silence. ---
AGENT_KIT_TEMP_RM=off silent "rm -rf $t/a"
[ -z "$(printf 'not json rm -rf' | bash "$hook" 2>/dev/null)" ] || fail "bad JSON: output"
[ -z "$(jq -nc --arg c "rm -rf $t/a" '{tool_name: "Read", cwd: "/", tool_input: {command: $c}}' | bash "$hook" 2>/dev/null)" ] || fail "another tool: output"

# A copy of the parts the hook uses, to break one at a time.
copy_kit() {   # copy_kit NAME: prints the hook of the copy
  local k="$tmp/kits/$1"
  mkdir -p "$k/hooks" "$k/bin" "$k/settings"
  cp -R "$kit/hooks/temp-rm" "$kit/hooks/push-guard" "$kit/hooks/agy-guard" "$k/hooks/"
  cp -R "$kit/bin/stages" "$kit/bin/landing" "$k/bin/"
  cp -R "$kit/settings/claude" "$k/settings/"
  echo "$k/hooks/temp-rm/run.sh"
}
h="$(copy_kit whole)"
case "$(answer "rm -rf $t/a" "$proj" "$h")" in *"$tmp/kits/whole/bin/stages/scratch-clean $t/a"*) ;; *) fail "the copy does not speak" ;; esac
h="$(copy_kit no-clean)"; rm "$tmp/kits/no-clean/bin/stages/scratch-clean"; silent "rm -rf $t/a" "$proj" "$h"
h="$(copy_kit crash-clean)"; printf '#!/bin/sh\nexit %s\n' "$EXIT_STUB_CRASH" >"$tmp/kits/crash-clean/bin/stages/scratch-clean"; silent "rm -rf $t/a" "$proj" "$h"
h="$(copy_kit no-deny)"; rm "$tmp/kits/no-deny/settings/claude/deny.json"; silent "rm -rf $t/a" "$proj" "$h"
h="$(copy_kit no-matcher)"; rm "$tmp/kits/no-matcher/hooks/agy-guard/denied.pl"; silent "rm -rf $t/a" "$proj" "$h"
h="$(copy_kit no-reader)"; rm "$tmp/kits/no-reader/hooks/temp-rm/targets.pl"; silent "rm -rf $t/a" "$proj" "$h"
h="$(copy_kit slow)"; printf '#!/bin/sh\nsleep %s\n' "$SLOW_STUB_S" >"$tmp/kits/slow/bin/stages/scratch-clean"
AGENT_KIT_GUARD_DEADLINE="$SHORT_DEADLINE_S" silent "rm -rf $t/a" "$proj" "$h"
# No perl: a PATH with the other programs only.
bin="$tmp/no-perl"; mkdir -p "$bin"
for p in bash sh env jq sed cat dirname basename git awk mktemp rm; do ln -sf "$(command -v "$p")" "$bin/$p"; done
if ! PATH="$bin" command -v perl >/dev/null 2>&1 && [ ! -x /usr/local/bin/perl ] && [ ! -x /opt/homebrew/bin/perl ]; then
  PATH="$bin" silent "rm -rf $t/a"
fi

[ "$fails" = 0 ] && echo "temp-rm: all tests pass"
exit "$((fails > 0))"
