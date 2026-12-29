#!/usr/bin/env bash
# kit/bin/windows/run, the one way into the kit from outside Bash, and the Windows helpers of kit/bin/lib.sh (is_windows,
# make_link, win_path). Linux and Mac with AGENT_KIT_OS=windows and the stubs of tests/lib/windows-stubs.sh.
# shellcheck disable=SC2016
source "$(dirname "$0")/../lib/lib.sh"
source "$src/tests/lib/windows-stubs.sh"
readonly EXIT_REFUSED=2
readonly SHOWN=3
readonly TOOLS_NEEDED=(bash sh env dirname basename sed awk grep head tail cat tr wc cut sort uniq mktemp mkdir rm ls readlink cp mv uname expr find xargs chmod ln printf pwd git)
tmp="$(cd "$(mktemp -d)" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
windows_stubs "$tmp/stubs"
fail() { echo "  $*"; fails=$((fails + 1)); }

# A kit of its own, in a folder with a space, an apostrophe and a non-ASCII letter.
kit="$tmp/pack o'neil é/kit"; mkdir -p "$kit"
cp -R "$src/kit/bin" "$src/kit/hooks" "$src/kit/settings" "$kit/"
run="$kit/bin/windows/run"
[ -f "$run" ] || { fail "kit/bin/windows/run is missing"; exit 1; }
printf '#!/usr/bin/env bash\nfor a in "$@"; do printf "[%%s]\\n" "$a"; done\n' >"$kit/bin/args-probe"
cat >"$kit/bin/env-probe" <<'P'
#!/usr/bin/env bash
printf 'HOME=%s\nOS=%s\nJQ=%s\nshim=%s\n' "$HOME" "${AGENT_KIT_OS:-}" "${AGENT_KIT_JQ:-}" "$(command -v jq)"
P
printf '#!/usr/bin/env bash\ncat\n' >"$kit/bin/stdin-probe"
chmod +x "$kit/bin/args-probe" "$kit/bin/env-probe" "$kit/bin/stdin-probe"
mkdir -p "$kit/bin/group"; cp "$kit/bin/args-probe" "$kit/bin/group/tool"

export HOME="$tmp/home"; mkdir -p "$HOME" "$tmp/up é" "$tmp/local app"
unset AGENT_KIT_JQ AGENT_KIT_KEEP_HOME AGENT_KIT_OS
export USERPROFILE LOCALAPPDATA
USERPROFILE="$(winback "$tmp/up é")"; LOCALAPPDATA="$(winback "$tmp/local app")"
field() { sed -n "s/^$1=//p" <<<"$2"; }

# HOME, the OS marker and the shims.
out="$(AGENT_KIT_JQ="$FAKE_JQ" bash "$run" env-probe 2>&1)"; check "env probe" 0 $?
[ "$(field HOME "$out")" = "$tmp/up é" ] || fail "HOME is not USERPROFILE as a posix path: $out"
[ "$(field OS "$out")" = windows ] || fail "AGENT_KIT_OS not exported: $out"
[ "$(field shim "$out")" = "$kit/bin/windows/shims/jq" ] || fail "the jq shim is not first on PATH: $out"
[ "$(field JQ "$out")" = "$FAKE_JQ" ] || fail "AGENT_KIT_JQ changed: $out"
out="$(AGENT_KIT_KEEP_HOME=1 AGENT_KIT_JQ="$FAKE_JQ" bash "$run" env-probe 2>&1)"
[ "$(field HOME "$out")" = "$tmp/home" ] || fail "AGENT_KIT_KEEP_HOME=1 did not keep HOME: $out"

# Which jq: the installed one under LOCALAPPDATA, else the first on PATH that is not the shim.
mkdir -p "$tmp/local app/agent-kit/tools"; cp "$FAKE_JQ" "$tmp/local app/agent-kit/tools/jq.exe"
out="$(bash "$run" env-probe 2>&1)"
[ "$(posix_of "$(field JQ "$out")")" = "$tmp/local app/agent-kit/tools/jq.exe" ] || fail "the jq under LOCALAPPDATA was not taken: $out"
rm -f "$tmp/local app/agent-kit/tools/jq.exe"
out="$(PATH="$kit/bin/windows/shims:$PATH" bash "$run" env-probe 2>&1)"
got="$(field JQ "$out")"
[ -n "$got" ] && [ "$got" != "$kit/bin/windows/shims/jq" ] && [ -x "$(posix_of "$got")" ] || fail "no real jq found past the shim: $out"

export AGENT_KIT_JQ="$FAKE_JQ"
# Which script: relative to kit/bin, with kit-bin/ in front, absolute posix, absolute C:/.
want=$'[a b]\n[it\'s]\n[é "q"]\n[]\n[/x/y]\n[*]'
args=("a b" "it's" 'é "q"' "" /x/y '*')
for script in args-probe group/tool kit-bin/group/tool "$kit/bin/group/tool"; do
  got="$(bash "$run" "$script" "${args[@]}" 2>&1)"; rc=$?
  [ "$rc" = 0 ] && [ "$got" = "$want" ] || fail "run $script: rc=$rc got $got"
done
got="$(cd "$WIN_ROOT" && bash "$run" "$(win_of "$kit/bin/group/tool")" "${args[@]}" 2>&1)"
[ "$got" = "$want" ] || fail "run with a C:/ script path: $got"

# An absolute path may hold `..` (kit-bin/../hooks), a relative one may not; a missing file is refused.
got="$(bash "$run" "$kit/bin/../bin/args-probe" z 2>&1)"
[ "$got" = "[z]" ] || fail "an absolute path with .. : $got"
# A hook names its script through the profile's kit-bin link; cygpath folds that `..` by text, so the link is followed first.
mkdir -p "$tmp/a profile é"; ln -s "$kit/bin" "$tmp/a profile é/kit-bin"
got="$(cd "$WIN_ROOT" && bash "$run" "$(win_of "$tmp/a profile é/kit-bin/../bin/args-probe")" z 2>&1)"
[ "$got" = "[z]" ] || fail "a C:/ path through the profile's link: $got"
for script in ../bin/args-probe group/../args-probe kit-bin/../bin/args-probe no-such-tool "$kit/bin/no-such-tool"; do
  err="$(bash "$run" "$script" 2>&1 >/dev/null)"; rc=$?
  [ "$rc" = "$EXIT_REFUSED" ] || fail "run $script: wanted exit $EXIT_REFUSED, got $rc $err"
done

# stdin arrives byte for byte.
printf 'é {"a":1}\r\nlast line without a newline' >"$tmp/in"
bash "$run" stdin-probe <"$tmp/in" >"$tmp/out" 2>&1
cmp -s "$tmp/in" "$tmp/out" || fail "stdin was changed: $(od -c "$tmp/out" | head -n "$SHOWN")"

# A missing jq or perl: one line naming it and exit 2; a guard also answers with its tool's denial and exit 0.
bare() {   # bare DIR EXTRA...: a PATH without jq and perl but for EXTRA
  local dir="$1" t p; shift; mkdir -p "$dir"
  for t in "${TOOLS_NEEDED[@]}" "$@"; do
    p="$(type -P "$t")" || continue
    ln -sf "$p" "$dir/$t"
  done
  cp "$WIN_STUBS/bin/cygpath" "$dir/cygpath"
}
bare "$tmp/no-jq" perl; bare "$tmp/no-perl" jq
for missing in jq perl; do
  p="$tmp/no-$missing"
  err="$( (unset AGENT_KIT_JQ; PATH="$p" "$p/bash" "$run" env-probe 2>&1 >/dev/null) )"; rc=$?
  [ "$missing" != perl ] || { err="$(PATH="$p" AGENT_KIT_JQ="$p/jq" "$p/bash" "$run" env-probe 2>&1 >/dev/null)"; rc=$?; }
  [ "$rc" = "$EXIT_REFUSED" ] || fail "no $missing: wanted exit $EXIT_REFUSED, got $rc: $err"
  [ "$(grep -c . <<<"$err")" = 1 ] && grep -qiF "$missing" <<<"$err" || fail "no $missing: wanted one line naming it: $err"
  for tool in codex grok claude; do
    out="$( (unset AGENT_KIT_JQ; [ "$missing" = jq ] || export AGENT_KIT_JQ="$p/jq"; PATH="$p" "$p/bash" "$run" "$kit/hooks/command-guard/run.sh" "$tool" <<<'{}' 2>/dev/null) )"; rc=$?
    [ "$rc" = 0 ] || fail "no $missing, guard $tool: exit $rc"
    case "$tool" in
      grok) jq -e '.decision == "deny" and (.reason | length > 0)' >/dev/null 2>&1 <<<"$out" || fail "no $missing: no grok denial: $out" ;;
      *) jq -e '.hookSpecificOutput.permissionDecision == "deny" and (.hookSpecificOutput.permissionDecisionReason | length > 0)' >/dev/null 2>&1 <<<"$out" || fail "no $missing: no $tool denial: $out" ;;
    esac
  done
done

# lib.sh: is_windows, win_path, make_link.
os() { AGENT_KIT_OS="$1" PATH="$2:$PATH" bash -c 'source "$0"; is_windows' "$kit/bin/lib.sh"; }
mkdir -p "$tmp/uname"
os windows "$tmp/uname" || fail "is_windows: AGENT_KIT_OS=windows"
for name in MINGW64_NT-10.0-26100 MSYS_NT-10.0 CYGWIN_NT-10.0; do
  printf '#!/bin/sh\necho %s\n' "$name" >"$tmp/uname/uname"; chmod +x "$tmp/uname/uname"
  os "" "$tmp/uname" || fail "is_windows: uname $name"
  ! os linux "$tmp/uname" || fail "is_windows: AGENT_KIT_OS=linux must win over uname $name"
done
printf '#!/bin/sh\necho Linux\n' >"$tmp/uname/uname"
! os "" "$tmp/uname" || fail "is_windows: true on Linux"
os windows "$tmp/uname" || fail "is_windows: AGENT_KIT_OS=windows on Linux"

lib() { bash -c 'source "$0"; "$@"' "$kit/bin/lib.sh" "$@"; }
got="$(AGENT_KIT_OS=windows lib win_path "$tmp/a b")"
[ "$got" = "$(win_of "$tmp/a b")" ] || fail "win_path: $got"

mkdir -p "$tmp/link src é" "$tmp/dest o'k"
: >"$MKLINK_LOG"
AGENT_KIT_OS=windows lib make_link "$tmp/link src é" "$tmp/dest o'k/j" >/dev/null 2>&1 || fail "make_link on Windows failed"
[ -L "$tmp/dest o'k/j" ] && [ "$(readlink "$tmp/dest o'k/j")" = "$tmp/link src é" ] || fail "make_link on Windows: no link"
grep -qF "$(winback "$tmp/dest o'k/j")"$'\t'"$(winback "$tmp/link src é")" "$MKLINK_LOG" || fail "make_link did not use mklink /J with Windows paths: $(cat "$MKLINK_LOG")"
: >"$MKLINK_LOG"
AGENT_KIT_OS=linux lib make_link "$tmp/link src é" "$tmp/dest o'k/s" || fail "make_link elsewhere failed"
[ -L "$tmp/dest o'k/s" ] && [ ! -s "$MKLINK_LOG" ] || fail "make_link elsewhere must use ln -s"
mkdir -p "$tmp/refuse"; printf '#!/bin/sh\nexit 1\n' >"$tmp/refuse/cmd.exe"; chmod +x "$tmp/refuse/cmd.exe"
err="$(AGENT_KIT_OS=windows PATH="$tmp/refuse:$PATH" lib make_link "$tmp/link src é" "$tmp/dest o'k/no" 2>&1)"; rc=$?
[ "$rc" != 0 ] && [ -n "$err" ] && [ ! -e "$tmp/dest o'k/no" ] || fail "make_link must fail with a line when it cannot: rc=$rc $err"
exit "$((fails > 0))"
