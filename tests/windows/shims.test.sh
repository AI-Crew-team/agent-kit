#!/usr/bin/env bash
# kit/bin/windows/shims: jq (LF output, file operands as Windows paths, values untouched, process substitution) and shasum
# (the real one when there is one, else shaNsum). The jq behind the shim is a stand-in for jq.exe (windows-stubs.sh).
# shellcheck disable=SC2016
source "$(dirname "$0")/../lib/lib.sh"
source "$src/tests/lib/windows-stubs.sh"
tmp="$(cd "$(mktemp -d)" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
clean_path="$PATH"
windows_stubs "$tmp/stubs"
fail() { echo "  $*"; fails=$((fails + 1)); }
shims="$src/kit/bin/windows/shims"
[ -x "$shims/jq" ] && [ -x "$shims/shasum" ] || { fail "kit/bin/windows/shims/jq and shasum are missing or not executable"; exit 1; }
export AGENT_KIT_OS=windows AGENT_KIT_JQ="$FAKE_JQ" PATH="$shims:$PATH"
export TMPDIR="$tmp/tmpdir"; mkdir -p "$TMPDIR"

d="$tmp/it's é dir"; mkdir -p "$d/mods"
printf '{"a":"x"}\n' >"$d/one.json"; printf '{"a":"y"}\n' >"$d/two.json"; printf 'raw text\n' >"$d/raw.txt"
printf '.a\n' >"$d/filter.jq"; printf 'def twice: . + .;\n' >"$d/mods/m.jq"

is() {   # is LABEL WANT GOT
  [ "$2" = "$3" ] || fail "$1: wanted $(printf '%q' "$2"), got $(printf '%q' "$3")"
}
# The stand-in does write CRLF when asked without the shim, so the next checks mean something.
is "stand-in writes CRLF" $'1\r' "$(MSYS2_ARG_CONV_EXCL='*' "$FAKE_JQ" -n 1)"
is "LF output" '"x"' "$(jq -n '"x"')"
is "two lines, no CR" $'x\ny' "$(jq -nr '"x","y"')"
is "-r" 'x' "$(jq -nr '"x"')"
is "--arg with a leading slash" '/etc/x y' "$(jq -nr --arg p '/etc/x y' '$p')"
is "--argjson and \$ENV untouched" '"/a"' "$(jq -n --argjson p '"/a"' '$p')"
is "stdin" 'x' "$(jq -r .a <<<'{"a":"x"}')"
is "a file" 'x' "$(jq -r .a "$d/one.json")"
is "two files" $'x\ny' "$(jq -r .a "$d/one.json" "$d/two.json")"
is "-s of files" '["x","y"]' "$(jq -sc 'map(.a)' "$d/one.json" "$d/two.json")"
is "-f" 'x' "$(jq -r -f "$d/filter.jq" "$d/one.json")"
is "--from-file" 'y' "$(jq -r --from-file "$d/filter.jq" "$d/two.json")"
is "--slurpfile" 'y' "$(jq -nr --slurpfile s "$d/two.json" '$s[0].a')"
is "--rawfile" 'raw text' "$(jq -nr --rawfile s "$d/raw.txt" '$s | rtrimstr("\n")')"
is "-L" 'qq' "$(jq -nr -L "$d/mods" 'include "m"; "q" | twice')"
is "--args are values" '["/a","/b"]' "$(jq -nc '$ARGS.positional' --args /a /b)"
# Windows' limits: 32767 characters of command line, and no loaded file by a path with a non-ASCII letter.
readonly LONG=40000 ITEMS=10000 PAIR=2   # ITEMS numbers are 49 KB of JSON
long="$(printf "%${LONG}s" '' | tr ' ' '"')"
is "a long --arg" "$LONG" "$(jq -n --arg v "$long" '$v | length')"
big="$(jq -nc --argjson n "$ITEMS" '[range($n)]')"
is "a long --argjson" "$ITEMS x" "$(jq -nr --argjson v "$big" --arg w x '"\($v | length) \($w)"')"
is "two long --argjson and a def" "$((ITEMS * PAIR))" "$(jq -n --argjson v "$big" --argjson w "$big" 'def n: length; ($v | n) + ($w | n)')"
is "a long --argjson with an include" "qq$ITEMS" "$(jq -nr -L "$d/mods" --argjson v "$big" $'\n  include "m";\n  ("q" | twice) + "\($v | length)"')"
printf '($v | length)\n' >"$d/long.jq"
is "a long --argjson with -f" "$ITEMS" "$(jq -n --argjson v "$big" -f "$d/long.jq")"
is "a long filter" 'x' "$(jq -nr "# $(printf "%${LONG}s" '')"$'\n"x"')"
mkdir -p "$tmp/José tmp"
is "loaded files from a temp folder with an accent" "$LONG y raw text" "$(TMPDIR="$tmp/José tmp" jq -nr --arg v "$long" --slurpfile s "$d/two.json" --rawfile r <(cat "$d/raw.txt") '"\($v | length) \($s[0].a) \($r | rtrimstr("\n"))"')"
is "a relative file beside a loaded one" 'x y' "$(cd "$d" && jq -r --slurpfile s two.json '"\(.a) \($s[0].a)"' one.json)"
[ -z "$(find "$tmp/José tmp" -type f)" ] || fail "temp copies left behind in the accented folder"
is "a relative file" 'x' "$(cd "$d" && jq -r .a one.json)"

is "process substitution" 'x' "$(jq -r .a <(cat "$d/one.json"))"
is "two process substitutions" '["x","y"]' "$(jq -sc 'map(.a)' <(cat "$d/one.json") <(cat "$d/two.json"))"
is "--slurpfile of a process substitution" 'y' "$(jq -nr --slurpfile s <(cat "$d/two.json") '$s[0].a')"
[ -z "$(find "$TMPDIR" -type f)" ] || fail "temp copies left behind: $(find "$TMPDIR" -type f)"

jq -e . <<<'true' >/dev/null; check "-e true" 0 $?
jq -e . <<<'false' >/dev/null; check "-e false" 1 $?
jq -n 'error("x")' >/dev/null 2>&1; rc=$?
want=0; PATH="$clean_path" jq -n 'error("x")' >/dev/null 2>&1 || want=$?
check "an error keeps jq's code" "$want" "$rc"
jq . "$d/nothing.json" >/dev/null 2>&1; [ $? != 0 ] || fail "a missing file exits 0"

# A plain unix jq and no cygpath: paths pass unchanged. bash 3.2 remembers the shim as jq even under another PATH, and the
# shim would start itself without end, so the lookups forget what they know.
without_shims() { (PATH="$clean_path"; hash -r; command -v "$1"); }
unix_jq="$(without_shims jq)"
got="$(PATH="$shims:$clean_path" AGENT_KIT_JQ="$unix_jq" jq .a "$d/one.json" 2>&1)"
command -v cygpath >/dev/null 2>&1 && ! without_shims cygpath >/dev/null 2>&1 && is "unix jq, no cygpath" '"x"' "$got"

# shasum without a real one: shaNsum.
mkdir -p "$tmp/sums"
for t in bash env sh dirname basename cat sed awk sha1sum sha256sum sha512sum tr cut mktemp rm head readlink grep uname; do
  p="$(type -P "$t")" && ln -sf "$p" "$tmp/sums/$t"
done
only() { PATH="$shims:$tmp/sums" "$@"; }
for n in 1 256 512; do
  want="$(printf 'abc' | "sha${n}sum")"
  is "shasum -a $n from stdin" "$want" "$(printf 'abc' | only "$shims/shasum" -a "$n" 2>&1)"
  want="$("sha${n}sum" "$d/one.json" "$d/two.json")"
  is "shasum -a $n of files" "$want" "$(only "$shims/shasum" -a "$n" "$d/one.json" "$d/two.json" 2>&1)"
done
# A real shasum further down PATH is used.
mkdir -p "$tmp/real"; printf '#!/bin/sh\necho "real shasum $*"\n' >"$tmp/real/shasum"; chmod +x "$tmp/real/shasum"
is "the real shasum wins" "real shasum -a 256 x" "$(PATH="$shims:$tmp/real:$tmp/sums" shasum -a 256 x 2>&1)"
printf '#!/bin/sh\ncat\n' >"$tmp/real/shasum"
is "the real shasum reads the caller's stdin" abc "$(printf 'abc' | PATH="$shims:$tmp/real:$tmp/sums" shasum -a 256 2>&1)"
exit "$((fails > 0))"
