#!/usr/bin/env bash
# kit/bin/notify TITLE TEXT: osascript on the Mac, notify-send on Linux. Fakes are first on a PATH of its own: nothing real is shown.
source "$(dirname "$0")/../lib/lib.sh"
readonly NOTIFY="$src/kit/bin/notify"
readonly EXIT_USAGE=2
readonly EXIT_NO_TOOL=3
readonly EXIT_FAILED=1
readonly HANG_SECONDS=30
readonly LIMIT_SECONDS=1
readonly SLOW_LIMIT=20
readonly TEXT_LINE=4
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
eq() { [ "$2" = "$3" ] || { echo "  $1: expected '$2', got '$3'"; fails=$((fails+1)); }; }
mkdir -p "$tmp/tools" "$tmp/osa" "$tmp/ns"
for t in bash env dirname basename sed awk cat grep tr cut head tail printf sort rm mktemp perl sleep timeout; do
  p="$(command -v "$t" 2>/dev/null)" && [ -n "$p" ] && ln -sf "$p" "$tmp/tools/$t"
done
export LOGF="$tmp/call.log" MODEF="$tmp/mode"
fake() {   # fake DIR NAME: logs "--call", its arguments one per line, then stdin; the mode file says ok, fail or hang
  cat >"$1/$2" <<'FAKE_EOF'
#!/usr/bin/env bash
{ echo "--call"; printf '%s\n' "$@"; echo "stdin=[$([ -t 0 ] || cat)]"; } >>"$LOGF"
case "$(cat "$MODEF" 2>/dev/null)" in
  fail) echo "boom" >&2; exit 1 ;;
  hang) sleep "$HANG" >/dev/null 2>&1; exit 0 ;;
esac
exit 0
FAKE_EOF
  chmod +x "$1/$2"
}
fake "$tmp/osa" osascript; fake "$tmp/ns" notify-send
export HANG="$HANG_SECONDS"
reset() { rm -f "$LOGF" "$MODEF"; : >"$LOGF"; }
run() { out="$("$@" 2>&1)"; rc=$?; }
runp() { local p="$1"; shift; out="$(PATH="$p" "$@" 2>&1)"; rc=$?; }
MAC="$tmp/osa:$tmp/tools"; LINUX="$tmp/ns:$tmp/tools"; NONE="$tmp/tools"

# --- the Mac: the same osascript call as auto-land makes today -----------------------------------------------------------
reset; runp "$MAC" "$NOTIFY" "A title" "The text"
check "mac: exit" 0 "$rc"
eq "mac: the call" "--call
-e
on run argv
-e
display notification (item 2 of argv) with title (item 1 of argv)
-e
end run
A title
The text
stdin=[]" "$(/bin/cat "$LOGF")"

# --- Linux ---------------------------------------------------------------------------------------------------------------
reset; runp "$LINUX" "$NOTIFY" "A title" "The text"
check "linux: exit" 0 "$rc"
eq "linux: the call" "--call
--
A title
The text
stdin=[]" "$(/bin/cat "$LOGF")"
reset; runp "$LINUX" "$NOTIFY" "-title" "-text -e --help"
check "dash: exit" 0 "$rc"
eq "dash: texts after the end of options" "--call
--
-title
-text -e --help
stdin=[]" "$(/bin/cat "$LOGF")"
reset; runp "$LINUX" "$NOTIFY" "a & b" '<b>bold</b> & "q" $(touch '"$tmp"'/pwned) `x`'
eq "markup: the body is escaped" "--call
--
a & b
&lt;b&gt;bold&lt;/b&gt; &amp; \"q\" \$(touch $tmp/pwned) \`x\`
stdin=[]" "$(/bin/cat "$LOGF")"
[ ! -e "$tmp/pwned" ] || { echo "  markup: the text ran as code"; fails=$((fails+1)); }
reset; runp "$LINUX" "$NOTIFY" "Zażółć" "gęślą jaźń ✓"
eq "non-ascii: kept" "gęślą jaźń ✓" "$(sed -n "${TEXT_LINE}p" "$LOGF")"
reset; runp "$LINUX" "$NOTIFY" "t" "line one
line two"
eq "newline: kept in the body" "line one
line two" "$(sed -n "${TEXT_LINE},$((TEXT_LINE + 1))p" "$LOGF")"

# --- exit codes ----------------------------------------------------------------------------------------------------------
reset; echo fail >"$MODEF"; runp "$LINUX" "$NOTIFY" t x
check "a tool that fails: exit" "$EXIT_FAILED" "$rc"
reset; runp "$NONE" "$NOTIFY" t x
check "no tool: its own exit" "$EXIT_NO_TOOL" "$rc"; eq "no tool: no output" "" "$out"
for args in "" "only-one" "a b c"; do
  # shellcheck disable=SC2086
  reset; runp "$LINUX" "$NOTIFY" $args
  check "usage '$args': exit" "$EXIT_USAGE" "$rc"
done

# --- the time limit ------------------------------------------------------------------------------------------------------
reset; echo hang >"$MODEF"
start=$SECONDS; out="$(PATH="$LINUX" AGENT_KIT_NOTIFY_SECONDS="$LIMIT_SECONDS" "$NOTIFY" t x 2>&1)"; rc=$?
[ "$rc" -ne 0 ] || { echo "  limit: a hung tool counted as shown"; fails=$((fails+1)); }
[ $((SECONDS - start)) -lt "$SLOW_LIMIT" ] || { echo "  limit: waited $((SECONDS - start)) s for a hung tool"; fails=$((fails+1)); }
reset; echo hang >"$MODEF"
start=$SECONDS; out="$(PATH="$MAC" AGENT_KIT_NOTIFY_SECONDS="$LIMIT_SECONDS" "$NOTIFY" t x 2>&1)"; rc=$?
[ "$rc" -ne 0 ] && [ $((SECONDS - start)) -lt "$SLOW_LIMIT" ] || { echo "  limit (mac tool): exit $rc after $((SECONDS - start)) s"; fails=$((fails+1)); }
# a value that is no positive whole number gives the default, which is long enough for a quick tool
while IFS= read -r v; do
  reset; out="$(PATH="$LINUX" AGENT_KIT_NOTIFY_SECONDS="$v" "$NOTIFY" t x 2>&1)"; rc=$?
  check "limit '$v': a quick tool is shown" 0 "$rc"
done <<'VALUES_EOF'
abc
0
-3
1.5

VALUES_EOF

# --- stdin is /dev/null --------------------------------------------------------------------------------------------------
reset; out="$(echo stdin-marker | PATH="$LINUX" "$NOTIFY" t x 2>&1)"
/usr/bin/grep -qxF 'stdin=[]' "$LOGF" || { echo "  stdin: the tool saw the caller's stdin"; fails=$((fails+1)); }

[ "$fails" = 0 ] && echo "notify: all tests pass"
exit "$fails"
