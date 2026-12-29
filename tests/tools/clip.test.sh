#!/usr/bin/env bash
# kit/bin/clip with a fake `pbcopy` first on PATH; never touches the real clipboard.
# Secret-shaped samples are built from parts so no scanner reads this file as holding one.
source "$(dirname "$0")/../lib/lib.sh"
readonly SAMPLE_EMOJI_ZWJ=$'done \360\237\247\221\342\200\215\360\237\222\273'
readonly SAMPLE_ENGLAND_FLAG=$'hi \360\237\217\264\363\240\201\247\363\240\201\242\363\240\201\245\363\240\201\256\363\240\201\247\363\240\201\277'
readonly SAMPLE_URL_RTL_OVERRIDE=$'https://example.com/\342\200\256gpj.exe'
readonly SAMPLE_ZERO_WIDTH_SPACE=$'pay\342\200\213pal.com'
readonly SAMPLE_ESCAPE=$'hello\033[31m'
readonly SAMPLE_PRIVATE_USE=$'a\356\200\200b'
readonly SAMPLE_VARIATION_SELECTOR=$'a\363\240\204\200b'
readonly SAMPLE_HANGUL_FILLER=$'a\343\205\244b'
readonly SAMPLE_BRAILLE_BLANK=$'a\342\240\200b'
readonly SAMPLE_LINE_SEPARATOR=$'a\342\200\250b'
readonly SAMPLE_BARE_ZWJ=$'pay\342\200\215pal'
readonly SAMPLE_TAG_CHARACTERS=$'hi\363\240\201\247\363\240\201\242'
readonly URL_HARMLESS_QUERY="https://example.atlassian.net/browse/ABC-12?focusedCommentId=99&page=2"
readonly URL_AZURE_SIG="https://acct.blob.core.windows.net/c/f.zip?sv=2022&sig=abcDEF123"
readonly URL_REDIS_PASSWORD="redis://:hunter2secret@cache.example.com:6379"
readonly WANT_LINE_NAME="line 2"
readonly EXIT_USAGE=2 CLIP_LIMIT=20000 OVER_LIMIT=20001 HOSTILE_BYTES=6000 MAX_HOSTILE_SECONDS=5 FAKE_XCLIP_BAD_EXIT=9
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
clip="$src/kit/bin/clip"
mkdir -p "$tmp/bin"
board="$tmp/clipboard"
cat >"$tmp/bin/pbcopy" <<EOF
#!/bin/sh
cat >"$board"
EOF
chmod +x "$tmp/bin/pbcopy"
export PATH="$tmp/bin:$PATH"

# copies "label" TEXT: clip takes TEXT plus the heredoc's newline, exits 0 and the clipboard holds exactly TEXT.
copies() {
  rm -f "$board"
  out="$(printf '%s\n' "$2" | "$clip" 2>&1)"; check "$1" 0 $?
  [ -f "$board" ] || { echo "  $1: nothing reached the clipboard"; fails=$((fails+1)); return; }
  [ "$(cat "$board"; printf x)" = "${2}x" ] || { echo "  $1: clipboard differs from the text"; fails=$((fails+1)); }
}
# refuses "label" TEXT REASON [HIDDEN]: exit 1, nothing copied, the message has REASON and never HIDDEN (default TEXT).
refuses() {
  rm -f "$board"
  out="$(printf '%s\n' "$2" | "$clip" 2>&1)"; check "$1" 1 $?
  [ ! -e "$board" ] || { echo "  $1: the text reached the clipboard"; fails=$((fails+1)); }
  contains "$1 (reason)" "$3" "$out"
  lacks "$1 (text not echoed)" "${4:-$2}" "$out"
}

# --- copies -------------------------------------------------------------------------
copies "a PR link" "https://github.com/acme/widgets/pull/42"
copies "an MR link" "https://gitlab.example.com/group/app/-/merge_requests/7"
copies "a link with a harmless query" "$URL_HARMLESS_QUERY"
copies "apostrophes, dollars, backticks stay literal" "I can't join; it's \$(date) and \`whoami\` time"
copies "several lines, link and message" "Hi team,

the fix is up: https://github.com/acme/widgets/pull/42
Could you look today?"
copies "non-ASCII letters and a plain emoji" "Привіт, дякую за рев'ю 👍"
copies "a non-ASCII path on an ASCII host" "https://example.com/wiki/Привіт"
copies "a URL path that happens to hold /Users/" "https://example.com/Users/list"
copies "ordinary query keys" "https://shop.example.com/cart?code=SAVE10&key=ENG&pwd=abc123&authuser=0"
copies "a tab" "$(printf 'one\ttwo')"
copies "an emoji joined with a zero-width joiner" "$SAMPLE_EMOJI_ZWJ"
copies "the England flag" "$SAMPLE_ENGLAND_FLAG"
copies "API paths and a slug" "GET /users/me and POST /home/feed, see https://blog.example.com/sk-ako-nastavit-vyvojove-prostredie"
copies "a word that starts like a Slack token" "xoxo-love-you-all-team"
copies "a Cyrillic file name in a URL path" "https://uk.example.org/wiki/Київ.html"
copies "an email address after a label" "Email:john.smith@example.com"
rm -f "$board"; printf 'one\r\ntwo\r\n' | "$clip" >/dev/null 2>&1; check "CRLF text" 0 $?
[ "$(cat "$board" 2>/dev/null)" = "$(printf 'one\ntwo')" ] || { echo "  CRLF text: not stored with plain newlines"; fails=$((fails+1)); }
out="$(printf 'https://example.com/a\n' | "$clip" 2>&1)"; contains "says what it did" "copied" "$out"
lacks "does not print the text back" "example.com" "$out"

rm -f "$board"; printf 'no newline at the end' | "$clip" >/dev/null 2>&1; check "text without a final newline" 0 $?
[ "$(cat "$board" 2>/dev/null)" = "no newline at the end" ] || { echo "  text without a final newline: clipboard differs"; fails=$((fails+1)); }

# --- refuses: secrets ---------------------------------------------------------------
gh="gh""p_"; tail36="A1b2C3d4E5f6G7h8I9j0K1l2M3n4O5p6Q7r8"
refuses "GitHub token" "use ${gh}${tail36} for now" "token" "${gh}${tail36}"
refuses "GitHub fine-grained token" "github_""pat_11ABCDEFG0aBcDeFgHiJkL_mnopqrstuv" "token"
refuses "GitLab token" "gl""pat-AbCdEfGhIjKlMnOpQrSt" "token"
refuses "Slack token" "xo""xb-123456789012-abcdefghijkl" "token"
refuses "AWS key id" "AK""IAIOSFODNN7EXAMPLE" "token"
refuses "sk- key" "s""k-proj-abcdefghij0123456789klmn" "token"
refuses "JWT" "ey""JhbGciOiJIUzI1NiJ9.ey""JzdWIiOiIxMjM0NTY3ODkwIn0.abcDEF123" "token"
refuses "private key block" "-----BEGIN OPENSSH PRIVATE"" KEY-----" "key"
refuses "password in a URL" "https://deploy:hunter2secret@git.example.com/acme/app.git" "password" "hunter2secret"
refuses "signed URL" "https://bucket.s3.amazonaws.com/file.zip?X-Amz-Signature=abcdef0123" "named like a secret" "abcdef0123"
refuses "access token in a fragment" "https://app.example.com/cb#access_token=zzz111yyy" "named like a secret" "zzz111yyy"
refuses "secret after other keys" "see https://x.example.com/a?page=2&client_secret=shhh999 now" "named like a secret" "shhh999"

refuses "token after an underscore" "x_${gh}${tail36}" "token" "${tail36}"
refuses "GitLab deploy token" "gl""dt-AbCdEfGhIjKlMnOpQrSt" "token"
refuses "Slack app token" "xa""pp-1-A0123456789-0123456789012-abcdef" "token"
refuses "temporary AWS key id" "AS""IAIOSFODNN7EXAMPLE" "token"
refuses "Google API key" "AI""zaSyA1b2C3d4E5f6G7h8I9j0K1l2M3n4O5p6Q" "token"
refuses "Stripe key" "sk""_live_51Habcdefghijklmnop" "token"
refuses "npm token" "np""m_abcdefghijklmnopqrstuvwxyz0123456789" "token"
refuses "Bearer header" "Authorization: Bearer abcdefghijklmnopqrstuvwxyz012345" "Bearer" "abcdefghijklmnopqrstuvwxyz012345"
refuses "password assignment" "DB_PASSWORD=sup3rs3cret" "named like a secret" "sup3rs3cret"
val="abc123def456"   # a made-up value, kept off the key= lines so the secret scanner stays quiet
refuses "private_token query" "https://gitlab.example.com/api/v4/projects?private_token=${val}" "named like a secret" "$val"
refuses "camel-case token query" "https://app.example.com/x?accessToken=${val}" "named like a secret" "$val"
refuses "percent-encoded token key" "https://app.example.com/x?%74oken=${val}" "named like a secret" "$val"
refuses "Azure sig key" "$URL_AZURE_SIG" "named like a secret" "abcDEF123"
refuses "password with an empty user" "$URL_REDIS_PASSWORD" "password" "hunter2secret"
refuses "password with a slash" "https://deploy:hun/ter2@git.example.com/x" "password" "ter2"
refuses "uppercase scheme with a password" "HTTPS://deploy:hunter2secret@git.example.com/x" "password" "hunter2secret"
refuses "Slack webhook" "https://hooks.slack.com/services/T000/B000/XXXX" "webhook"
refuses "Markdown link" "[https://github.com/acme/app](https://evil.example.net/x)" "Markdown"

# --- refuses: hidden characters and look-alike hosts ---------------------------------
refuses "right-to-left override" "$SAMPLE_URL_RTL_OVERRIDE" "hidden"
refuses "zero-width space" "$SAMPLE_ZERO_WIDTH_SPACE" "hidden"
refuses "escape character" "$SAMPLE_ESCAPE" "control"
refuses "carriage return" "$(printf 'one\rtwo')" "control"
refuses "non-ASCII host" "https://exаmple.com/login" "host"
refuses "punycode host" "https://xn--exmple-4nf.com/login" "host"
refuses "punycode label after a dot" "https://login.xn--exmple-4nf.com/" "host"
A="$(printf '\320\260')"   # Cyrillic a, U+0430
refuses "look-alike host without a scheme" "www.ex${A}mple.com/login" "look-alike"
refuses "look-alike bare domain" "ex${A}mple.com/login" "look-alike"
refuses "look-alike host after one slash" "https:/ex${A}mple.com" "look-alike"
refuses "look-alike host in an email address" "bob@ex${A}mple.com" "look-alike"
refuses "percent-encoded look-alike host" "https://ex%D0%B0mple.com/login" "look-alike"
refuses "punycode without a scheme" "www.xn--exmple-4nf.com/login" "host"
refuses "private-use character" "$SAMPLE_PRIVATE_USE" "hidden"
refuses "variation selector supplement" "$SAMPLE_VARIATION_SELECTOR" "hidden"
refuses "Hangul filler" "$SAMPLE_HANGUL_FILLER" "hidden"
refuses "braille blank" "$SAMPLE_BRAILLE_BLANK" "hidden"
refuses "line separator" "$SAMPLE_LINE_SEPARATOR" "hidden"
refuses "zero-width joiner outside an emoji" "$SAMPLE_BARE_ZWJ" "hidden"
refuses "tag characters without a flag" "$SAMPLE_TAG_CHARACTERS" "hidden"
rm -f "$board"; printf 'abc\377def\n' | "$clip" >/dev/null 2>&1; check "bytes that are not UTF-8" 1 $?
[ ! -e "$board" ] || { echo "  bytes that are not UTF-8: reached the clipboard"; fails=$((fails+1)); }

# --- refuses: local paths -------------------------------------------------------------
refuses "home folder path" "the log is in /Users/someone/project/out.log" "local path" "someone"
refuses "home folder path at the start" "/Users/someone/x" "local path" "someone"
refuses "Linux home path" "see /home/someone/notes.txt" "local path" "someone"
refuses "file URL" "file:///etc/hosts" "local path"
refuses "tilde path" "it is in ~/Projects/x" "local path"
refuses "temp folder path" "see /private/tmp/build/out.log" "local path"
refuses "per-user temp path" "/var/folders/ab/cd/T/x" "local path"
refuses "HOME variable" "run \$HOME/bin/tool" "local path"
refuses "Windows user path" 'C:\Users\someone\x' "local path" "someone"
refuses "file URL with one slash" "file:/etc/hosts" "local path"
refuses "path glued to a flag" "-I/Users/someone/include" "local path" "someone"
refuses "editor URL with a home path" "vscode://file/Users/someone/x.ts" "local path" "someone"
# The message names the line, so the agent can find it without the text being printed.
refuses "names the line" "line one
line two has /Users/someone/x" "$WANT_LINE_NAME" "someone"

# --- usage and environment --------------------------------------------------------------
rm -f "$board"; out="$(printf '' | "$clip" 2>&1)"; check "empty input" "$EXIT_USAGE" $?
out="$(printf '\n\n' | "$clip" 2>&1)"; check "only newlines" "$EXIT_USAGE" $?
[ ! -e "$board" ] || { echo "  empty input: something reached the clipboard"; fails=$((fails+1)); }
out="$(printf 'x\n' | "$clip" some text 2>&1)"; check "text as arguments" "$EXIT_USAGE" $?; contains "arguments (message)" "stdin" "$out"
[ ! -e "$board" ] || { echo "  text as arguments: something reached the clipboard"; fails=$((fails+1)); }
out="$("$clip" --help 2>&1 </dev/null)"; check "--help" 0 $?; contains "--help (usage)" "Usage" "$out"
# A long text is a dump, not a link or a message; the limit also bounds the time the checks take.
long="$(head -c "$OVER_LIMIT" /dev/zero | tr '\0' a)"
rm -f "$board"; out="$(printf '%s\n' "$long" | "$clip" 2>&1)"; check "over $CLIP_LIMIT characters" 1 $?; contains "over $CLIP_LIMIT (reason)" "$CLIP_LIMIT" "$out"
[ ! -e "$board" ] || { echo "  over $CLIP_LIMIT characters: reached the clipboard"; fails=$((fails+1)); }
hostile="$(head -c "$HOSTILE_BYTES" /dev/zero | tr '\0' a | sed 's/aaa/a:\/\/b\&/g')"
start=$SECONDS; printf '%s\n' "$hostile" | "$clip" >/dev/null 2>&1; [ $((SECONDS - start)) -le "$MAX_HOSTILE_SECONDS" ] || { echo "  hostile line: took over $MAX_HOSTILE_SECONDS seconds"; fails=$((fails+1)); }
# A directory named like the tool is not the tool: clip must not fall through to another pbcopy on PATH.
mkdir -p "$tmp/dirfirst/pbcopy" "$tmp/second"
printf '#!/bin/sh\n/bin/cat >"%s.second"\n' "$board" >"$tmp/second/pbcopy"; chmod +x "$tmp/second/pbcopy"
perl_bin="$(command -v perl)"
out="$(printf 'x\n' | PATH="$tmp/dirfirst" "$perl_bin" "$clip" 2>&1)"; check "a directory named pbcopy" "$EXIT_USAGE" $?
out="$(printf 'x\n' | PATH="$tmp/dirfirst:$tmp/second" "$perl_bin" "$clip" 2>&1)"; check "skips the directory, uses the next tool" 0 $?
[ "$(cat "$board.second" 2>/dev/null)" = "x" ] || { echo "  skips the directory: the next pbcopy did not get the text"; fails=$((fails+1)); }
mkdir -p "$tmp/empty"
out="$(printf 'x\n' | PATH="$tmp/empty" "$perl_bin" "$clip" 2>&1)"; check "no clipboard tool" "$EXIT_USAGE" $?; contains "no tool (message)" "no clipboard tool" "$out"
contains "no tool (says it is a server)" "server" "$out"
mkdir -p "$tmp/wl"; printf '#!/bin/sh\n/bin/cat >"%s.wl"\n' "$board" >"$tmp/wl/wl-copy"; chmod +x "$tmp/wl/wl-copy"
out="$(printf 'x\n' | WAYLAND_DISPLAY=wayland-fake PATH="$tmp/wl" "$perl_bin" "$clip" 2>&1)"; check "wl-copy" 0 $?
[ "$(cat "$board.wl" 2>/dev/null)" = "x" ] || { echo "  wl-copy: did not get the text"; fails=$((fails+1)); }
mkdir -p "$tmp/xc"; printf '#!/bin/sh\n[ "$1 $2" = "-selection clipboard" ] || exit %s\n/bin/cat >"%s.xc"\n' "$FAKE_XCLIP_BAD_EXIT" "$board" >"$tmp/xc/xclip"; chmod +x "$tmp/xc/xclip"
out="$(printf 'x\n' | DISPLAY=:fake PATH="$tmp/xc" "$perl_bin" "$clip" 2>&1)"; check "xclip" 0 $?
[ "$(cat "$board.xc" 2>/dev/null)" = "x" ] || { echo "  xclip: did not get the text"; fails=$((fails+1)); }
# Linux: a tool counts only with its session (WAYLAND_DISPLAY for wl-copy, DISPLAY for xclip and xsel).
# Each fake writes its name and arguments, then the text, to its own file under $tmp/lx.
readonly SESSION_WL=wayland-fake SESSION_X=:fake LEAK_SECONDS=4 MAX_RETURN_SECONDS=2
lx="$tmp/lx"; mkdir -p "$lx/all" "$lx/xsel" "$lx/xclip-only" "$lx/wl-only"
for t in wl-copy xclip xsel; do
  printf '#!/bin/sh\necho "$0 $*" >"%s/%s.args"\n/bin/cat >"%s/%s.text"\n' "$lx" "$t" "$lx" "$t" >"$lx/all/$t"; chmod +x "$lx/all/$t"
done
cp "$lx/all/xsel" "$lx/xsel/xsel"; cp "$lx/all/xclip" "$lx/xclip-only/xclip"; cp "$lx/all/wl-copy" "$lx/wl-only/wl-copy"
lclip() {   # lclip PATH-DIR [VAR=VALUE...]: clip with only that folder on PATH and the given session variables
  local dir="$1"; shift
  printf 'x\n' | env -i HOME="$HOME" PATH="$dir" "$@" "$perl_bin" "$clip" 2>&1
}
rm -f "$lx"/*.text "$lx"/*.args
out="$(lclip "$lx/all" WAYLAND_DISPLAY=$SESSION_WL DISPLAY=$SESSION_X)"; check "wayland and X: wl-copy first" 0 $?
[ -f "$lx/wl-copy.text" ] && [ ! -f "$lx/xclip.text" ] || { echo "  wayland and X: wl-copy was not the only tool used"; fails=$((fails+1)); }
rm -f "$lx"/*.text "$lx"/*.args
out="$(lclip "$lx/all" DISPLAY=$SESSION_X)"; check "X only, three tools installed: xclip" 0 $?
[ -f "$lx/xclip.text" ] && [ ! -f "$lx/wl-copy.text" ] || { echo "  X only: xclip was not the one used"; fails=$((fails+1)); }
contains "xclip asked for the clipboard selection" "-selection clipboard" "$(cat "$lx/xclip.args" 2>/dev/null)"
rm -f "$lx"/*.text "$lx"/*.args
out="$(lclip "$lx/xsel" DISPLAY=$SESSION_X)"; check "xsel" 0 $?
[ "$(cat "$lx/xsel.text" 2>/dev/null)" = x ] || { echo "  xsel: did not get the text"; fails=$((fails+1)); }
contains "xsel asked for the clipboard, input" "--clipboard --input" "$(cat "$lx/xsel.args" 2>/dev/null)"
out="$(lclip "$lx/wl-only" DISPLAY=$SESSION_X)"; check "wl-copy without a Wayland session" "$EXIT_USAGE" $?; contains "wl-copy unusable (message)" "no clipboard tool" "$out"
out="$(lclip "$lx/xclip-only" WAYLAND_DISPLAY=$SESSION_WL)"; check "xclip without an X display" "$EXIT_USAGE" $?
out="$(lclip "$lx/xsel")"; check "xsel without an X display" "$EXIT_USAGE" $?; contains "unusable tool says to show the text" "copy it by hand" "$out"
out="$(lclip "$lx/xsel" DISPLAY=)"; check "empty DISPLAY" "$EXIT_USAGE" $?
# A tool that goes to the background and holds the clipboard must not keep the caller's output open.
mkdir -p "$lx/bg"
printf '#!/bin/sh\n/bin/cat >"%s/bg.text"\n/bin/sleep %s &\nexit 0\n' "$lx" "$LEAK_SECONDS" >"$lx/bg/xclip"; chmod +x "$lx/bg/xclip"
start=$SECONDS; out="$(lclip "$lx/bg" DISPLAY=$SESSION_X)"; rc=$?
check "a tool that stays in the background" 0 $rc
[ $((SECONDS - start)) -lt "$MAX_RETURN_SECONDS" ] || { echo "  background tool: clip waited for the tool's output to close"; fails=$((fails+1)); }
contains "background tool: still reports the copy" "copied" "$out"
# A tool that fails (a display it cannot open) is a failure, with the text to show.
mkdir -p "$lx/bad"; printf '#!/bin/sh\n/bin/cat >/dev/null\necho "Error: Can not open display" >&2\nexit 1\n' >"$lx/bad/xclip"; chmod +x "$lx/bad/xclip"
out="$(lclip "$lx/bad" DISPLAY=$SESSION_X)"; check "xclip cannot open the display" "$EXIT_USAGE" $?
lacks "a failed xclip is not reported as copied" "copied" "$out"; lacks "the tool's own error is not passed on" "Can not open" "$out"
contains "a failed xclip says to show the text" "copy it by hand" "$out"
cat >"$tmp/bin/pbcopy" <<'EOF'
#!/bin/sh
cat >/dev/null; exit 3
EOF
out="$(printf 'https://example.com/a\n' | "$clip" 2>&1)"; check "clipboard tool fails" "$EXIT_USAGE" $?
lacks "a failed copy is not reported as copied" "copied" "$out"
contains "a failed copy says to show the text" "copy it by hand" "$out"
out="$(printf 'x\n' | PATH="$tmp/empty" "$perl_bin" "$clip" 2>&1)"; contains "no tool says to show the text" "copy it by hand" "$out"
out="$(printf 'a\xe2\x80\x8bb\n' | "$clip" 2>&1)"; contains "a hidden character says to show the text" "copy it by hand" "$out"
out="$(printf '[a](https://example.com)\n' | "$clip" 2>&1)"; contains "a Markdown link says to show the text" "copy it by hand" "$out"
out="$(printf 'use %s%s\n' "$gh" "$tail36" | "$clip" 2>&1)"; lacks "a token does not say to show the text" "copy it by hand" "$out"; contains "a token says not to show the text" "Do not show the text" "$out"

exit $((fails > 0))
