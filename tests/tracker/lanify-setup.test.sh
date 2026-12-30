#!/usr/bin/env bash
# kit/bin/host/lanify-setup: the one guided step that connects a computer to Lanify, on a Mac and on Linux, and the calls of
# kit/bin/host/lanify after it. The stub server of tests/lib, stand-ins for security, secret-tool and pass, a temp HOME, and a made
# terminal (python's pty) that types the answers. No real password store, no real server, no connector.
# reads: kit/bin/host kit/bin/with-secret kit/templates/project/trackers/lanify.sh
source "$(dirname "$0")/../lib/lib.sh"
# shellcheck source=../lib/lanify-stub.sh
source "$src/tests/lib/lanify-stub.sh"
readonly EXIT_FAILED=1 EXIT_USAGE=2 PRIVATE=600 PUBLIC=644 LOCKED=555 OPEN=755
readonly OWN=agent-kit-lanify SHARED=lanify-connect@connect SHARED_FILE=lanify-connect+connect
readonly BAD_TOKEN=wrong_FAKEtoken999
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; stubpid=""
trap '[ -n "$stubpid" ] && kill "$stubpid" 2>/dev/null; chmod -R u+rwx "$tmp" 2>/dev/null; rm -rf "$tmp"' EXIT
trap 'exit 1' INT TERM HUP PIPE
setup="$src/kit/bin/host/lanify-setup"; runner="$src/kit/bin/host/lanify"
[ -x "$setup" ] || { echo "  kit/bin/host/lanify-setup is missing"; exit 1; }
lanify_stub_start
fail() { echo "  $1"; fails=$((fails+1)); }
eq() { [ "$2" = "$3" ] || fail "$1: expected '$2', got '$3'"; }
mode() { stat -c %a "$1" 2>/dev/null || stat -f %Lp "$1"; }

# --- the programs of each system: a folder with only what the scripts need, so that a Mac's own Keychain is never on the path --------------
common="$tmp/common"; mkdir -p "$common"
for t in bash sh env awk sed grep cat mktemp mkdir dirname basename rm mv cp chmod ls curl jq git perl python3 stty tr head tail cut cmp readlink \
  sleep date id uname sort wc shasum find timeout true gitleaks; do
  p="$(type -P "$t")" && ln -s "$p" "$common/$t"
done
shim() { mkdir -p "$tmp/$1"; cat >"$tmp/$1/$2"; chmod +x "$tmp/$1/$2"; }   # shim FOLDER NAME: from stdin
# each stand-in notes its arguments, and keeps one file per item in $STORE
shim mac security <<'S'
#!/usr/bin/env bash
echo "security $*" >>"$ARGS"
[ ! -e "$STORE/locked" ] || exit 36
if [ "$1" = -i ]; then
  while IFS= read -r line; do
    s="$(sed -n 's/.* -s "\([^"]*\)".*/\1/p' <<<"$line")"; w="$(sed -n 's/.* -w "\([^"]*\)".*/\1/p' <<<"$line")"
    echo "write $s" >>"$ARGS"; printf '%s' "$w" >"$STORE/$s"
  done; exit 0
fi
gone=0; [ "$1" != delete-generic-password ] || gone=1
s="" a=""; while [ $# -gt 0 ]; do case "$1" in -s) s="$2"; shift ;; -a) a="$2"; shift ;; esac; shift; done
f="$STORE/$s"; [ -f "$f" ] || f="$STORE/$s+$a"
[ -f "$f" ] || exit 44
[ "$gone" -eq 0 ] || { rm "$f"; exit 0; }
cat "$f"; echo
S
shim linux secret-tool <<'S'
#!/usr/bin/env bash
echo "secret-tool $*" >>"$ARGS"
[ ! -e "$STORE/locked" ] || exit 1
case "$1" in store) cat >"$STORE/${*: -1}" ;; lookup) cat "$STORE/$3" 2>/dev/null ;; clear) rm "$STORE/$3" ;; esac
S
shim passonly pass <<'S'
#!/usr/bin/env bash
echo "pass $*" >>"$ARGS"
f="$HOME/.password-store/${*: -1}.gpg"
case "$1" in insert) mkdir -p "${f%/*}"; cat >"$f" ;; show) cat "$f" ;; rm) rm "$f" ;; esac
S
# the terminal: waits for each prompt (`: ` at the end), types the next answer
cat >"$tmp/term.py" <<'P'
import os, pty, select, sys, time
answers, command, seen, asked = sys.argv[1].split("|") if sys.argv[1] else [], sys.argv[2:], b"", 0
pid, fd = pty.fork()
if pid == 0:
    os.execvp(command[0], command)
end = time.time() + 40
while time.time() < end:
    if not select.select([fd], [], [], 0.5)[0]:
        continue
    try:
        part = os.read(fd, 4096)
    except OSError:
        break
    if not part:
        break
    seen += part
    if seen.endswith(b": ") and len(seen) != asked and answers:
        os.write(fd, answers.pop(0).encode() + b"\n")
        asked = len(seen)
sys.stdout.write(seen.decode().replace("\r", ""))
sys.exit(os.waitstatus_to_exitcode(os.waitpid(pid, 0)[1]))
P

system="" all="$tmp/all.txt"; : >"$all"
fresh() {   # fresh NAME SYSTEM: an empty home and store
  system="$2"; export HOME="$tmp/home-$1" STORE="$tmp/store-$1" ARGS="$tmp/args-$1"
  mkdir -p "$HOME" "$STORE"; : >"$ARGS"; rm -f "${state:?}/access"; setmode ok
  machine="$HOME/.config/agent-kit/lanify"; secrets="$HOME/.config/agent-kit/secrets.txt"; shared="$HOME/.config/lanify-connect"
}
package="$tmp/no-package"
clean() { env -i "HOME=$HOME" "STORE=$STORE" "ARGS=$ARGS" "PATH=$tmp/$system:$common" "AGENT_KIT_PACKAGE_LIB=$package" "$@"; }
in_terminal() { out="$(clean python3 -I "$tmp/term.py" "$1" "$setup" 2>&1)"; rc=$?; printf '%s\n' "$out" >>"$all"; }   # in_terminal ANSWERS
bare() { out="$(clean python3 -I -c 'import os,sys; os.setsid(); os.execv(sys.argv[1], sys.argv[1:])' "$setup" "$@" 2>&1 </dev/null)"; rc=$?; printf '%s\n' "$out" >>"$all"; }   # no terminal at all
call() { out="$(cd "$tmp" && clean AGENT_KIT_LANIFY_PROJECT=DEM "$runner" "$@" 2>&1 </dev/null)"; rc=$?; printf '%s\n' "$out" >>"$all"; }
connector() {   # connector TOKEN SERVER: what the connector's own setup leaves
  mkdir -p "$shared"; echo '{"/a": {"written": "0"}}' >"$shared/setup.json"; jq -n --arg s "$2" '{server: $s, other: "kept"}' >"$shared/config.json"
  if [ "$system" = mac ]; then printf '%s' "$1" >"$STORE/$SHARED_FILE"; else printf '%s\n' "$1" >"$shared/token"; chmod "$PRIVATE" "$shared/token"; fi
}
nothing_saved() {
  [ ! -s "$machine" ] || fail "$1: the machine file was written"; [ ! -s "$secrets" ] || fail "$1: the secrets list was written"
  [ -z "$(find "$STORE" -type f ! -name locked)" ] || fail "$1: the store holds something"
}

# --- a token of the kit's own, on each kind of store ----------------------------------------------------------------------------------------
for system_store in mac linux passonly; do
  fresh "own-$system_store" "$system_store"; in_terminal "$url|$token"
  check "$system, own token" 0 "$rc"; contains "$system: says where it is connected" "Connected to Demo Team." "$out"
  eq "$system: the machine file" "url=$url"$'\n'"token_item=$OWN"$'\n'"workspace=demo" "$(cat "$machine")"
  eq "$system: its mode" "$PRIVATE" "$(mode "$machine")"; eq "$system: the list names the item" "$OWN" "$(awk '{print $1}' "$secrets")"
  lacks "$system: the token is in no argument" "$token" "$(cat "$ARGS")"; lacks "$system: nor in a file of the kit" "$token" "$(cat "$HOME"/.config/agent-kit/*)"
  call statuses; check "$system: statuses work after it" 0 "$rc"; contains "$system: statuses" Doing "$out"
  : >"$ARGS"; before="$(cat "$machine" "$secrets")"; in_terminal "|"; check "$system: again, keeping both" 0 "$rc"
  eq "$system: again changes nothing" "$before" "$(cat "$machine" "$secrets")"; lacks "$system: again writes no token" "write " "$(cat "$ARGS")"; lacks "$system: again stores nothing" " store" "$(cat "$ARGS")"
done

# lines of a person stay, and an item with another name is kept with its token
fresh theirs mac; mkdir -p "${machine%/*}"; printf '# mine\nurl=%s\nproject=DEM\ntoken_item=hand-made\n' "$url" >"$machine"; chmod "$PUBLIC" "$machine"
printf 'other  for x\nhand-made  by hand\n' >"$secrets"; printf '%s' "$token" >"$STORE/hand-made"
in_terminal "|"; check "a connection made by hand" 0 "$rc"; eq "a connection made by hand: its lines" "# mine"$'\n'"project=DEM"$'\n'"url=$url"$'\n'"token_item=hand-made"$'\n'"workspace=demo" "$(cat "$machine")"
eq "a connection made by hand: mode" "$PRIVATE" "$(mode "$machine")"; contains "the list keeps its lines" "other  for x" "$(cat "$secrets")"
# another address: the saved token is not offered, so it cannot go to another server
in_terminal "http://127.0.0.1:1|"; check "another address, no token typed" "$EXIT_FAILED" "$rc"; lacks "another address: the old token is not offered" "keep the one" "$out"; contains "another address: the file stays" "url=$url" "$(cat "$machine")"

# --- what goes wrong changes nothing ---------------------------------------------------------------------------------------------------------
fresh wrong mac; in_terminal "$url|$BAD_TOKEN"; check "a refused token" "$EXIT_FAILED" "$rc"; contains "a refused token: says so" "Lanify refused the token" "$out"; nothing_saved "a refused token"
in_terminal "$url|"; check "no token" "$EXIT_FAILED" "$rc"; nothing_saved "no token"
in_terminal "$url|two words here"; check "not a token" "$EXIT_FAILED" "$rc"; nothing_saved "not a token"
in_terminal "http://evil.example.test|$url|$token"; check "a plain http address is asked again" 0 "$rc"; contains "a plain http address: why" "starts with https://" "$out"
fresh down mac; in_terminal "http://127.0.0.1:1|$token"; check "no server there" "$EXIT_FAILED" "$rc"; contains "no server there: names the address" "http://127.0.0.1:1 did not answer" "$out"; nothing_saved "no server there"
fresh locked mac; : >"$STORE/locked"; in_terminal "$url|$token"; check "a locked store" "$EXIT_FAILED" "$rc"; contains "a locked store: says so" "did not take the token" "$out"; nothing_saved "a locked store"
fresh folder mac; mkdir -p "${machine%/*}"; chmod "$LOCKED" "${machine%/*}"; in_terminal "$url|$token"; check "a locked folder" "$EXIT_FAILED" "$rc"; chmod "$OPEN" "${machine%/*}"; nothing_saved "a locked folder"; lacks "a locked folder: asks no token first" "Token" "$out"
fresh nostore none; mkdir -p "$tmp/none"; in_terminal ""; check "no password store" "$EXIT_USAGE" "$rc"; contains "no password store: what to install" "secret-tool" "$out"
fresh agent mac; bare; check "no terminal" "$EXIT_USAGE" "$rc"; contains "no terminal: says who runs it" "a person has to run it in a terminal" "$out"; nothing_saved "no terminal"
bare --token x; check "an argument" "$EXIT_USAGE" "$rc"
fresh reader mac; echo READ >"$state/access"; in_terminal "$url|$token"; check "a token that may only read" "$EXIT_FAILED" "$rc"; contains "a token that may only read: says so" "may only read (READ)" "$out"; nothing_saved "a token that may only read"
rm "$state/access"; in_terminal "$url|$token"; check "the same token with write access" 0 "$rc"
setmode forbidden; out="$(printf 'T\n' | (cd "$tmp" && clean AGENT_KIT_LANIFY_PROJECT=DEM AGENT_KIT_LANIFY_WRITE=1 "$runner" new 2>&1))"; rc=$?; check "a write with it" "$EXIT_FAILED" "$rc"; contains "a write with it: names the fix" "read and write access" "$out"

# --- a step after the first save that fails or is stopped puts everything back ----------------------------------------------------------------
# The kit's own call is made to fail or to wait by a copy of the kit whose `lanify` does that.
copy="$tmp/copy"; mkdir -p "$copy/kit/bin" "$copy/kit/templates/project"; cp -R "$src/kit/bin/host" "$src/kit/bin/lib.sh" "$src/kit/bin/with-secret" "$copy/kit/bin/"; cp -R "$src/kit/templates/project/trackers" "$copy/kit/templates/project/"
last_call() { printf '#!/usr/bin/env bash\n%s\n' "$1" >"$copy/kit/bin/host/lanify"; }   # last_call BODY
kept() { grep -rhF -- "$1" "$STORE" "$HOME/.password-store" 2>/dev/null | head -n 1; }
readonly OLD_TOKEN=lnf_FAKEoldtoken4321   # the server takes only $token, so that is the new one here
real_setup="$setup"
for kind in mac linux passonly; do
  fresh "back-$kind" "$kind"; in_terminal "$url|$token"; check "$kind, first connection" 0 "$rc"; before="$(cat "$machine" "$secrets")"; 
  held="$STORE/$OWN"; [ "$kind" != passonly ] || held="$HOME/.password-store/$OWN.gpg"; printf '%s' "$OLD_TOKEN" >"$held"
  setup="$copy/kit/bin/host/lanify-setup"; last_call 'echo "lanify: down" >&2; exit 1'
  in_terminal "$url/|$token"; check "$kind, the last call fails" "$EXIT_FAILED" "$rc"; contains "$kind, the last call fails: says so" "The earlier settings are back" "$out"
  eq "$kind, the last call fails: the files" "$before" "$(cat "$machine" "$secrets")"; eq "$kind, the last call fails: the token" "$OLD_TOKEN" "$(cat "$held")"; eq "$kind, the last call fails: the new token is gone" "" "$(kept "$token")"
  last_call "kill -TERM \$(ps -o ppid= -p \$PPID) \$PPID; sleep 5"
  in_terminal "$url|$token"; [ "$rc" -ne 0 ] || fail "$kind, stopped: exit 0"
  eq "$kind, stopped: the files" "$before" "$(cat "$machine" "$secrets")"; eq "$kind, stopped: the token" "$OLD_TOKEN" "$(cat "$held")"
  fresh "none-$kind" "$kind"; last_call 'exit 1'; in_terminal "$url|$token"; check "$kind, nothing before" "$EXIT_FAILED" "$rc"
  [ ! -e "$machine" ] && [ ! -e "$secrets" ] && [ -z "$(kept "$token")" ] || fail "$kind, nothing before: something was left"
  setup="$real_setup"
done

# --- the connector's connection --------------------------------------------------------------------------------------------------------------
for kind in mac linux; do
  fresh "shared-$kind" "$kind"; connector "$token" "$url"; before="$(cat "$shared"/*)"; bare
  check "$kind, shared" 0 "$rc"; contains "$kind, shared: connected" "Connected to Demo Team." "$out"; eq "$kind, shared: the machine file copies nothing" "connection=connector" "$(cat "$machine")"
  eq "$kind, shared: the connector's files stay" "$before" "$(cat "$shared"/*)"; lacks "$kind, shared: its token is only read" "write " "$(cat "$ARGS")"
  if [ "$kind" = mac ]; then eq "mac, shared: listed" "$SHARED" "$(awk '{print $1}' "$secrets")"; else [ ! -e "$secrets" ] || fail "linux, shared: a list was made for no item"; fi
  call statuses; check "$kind, shared: statuses" 0 "$rc"
  rm -f "${shared:?}/setup.json"; bare; check "$kind, shared: a token and no setup.json" 0 "$rc"; contains "$kind, shared: a token and no setup.json, whose" "connection of the Lanify connector" "$out"; echo '{"/a": {"written": "0"}}' >"$shared/setup.json"
  # the connector moves to another server: the token does not go to the old one
  jq '.server = "http://127.0.0.1:1"' "$shared/config.json" >"$tmp/c" && cp "$tmp/c" "$shared/config.json"; n="$(nreq)"; call statuses
  check "$kind, shared: another server" "$EXIT_FAILED" "$rc"; eq "$kind, shared: nothing went to the old server" "$n" "$(nreq)"
  out="$(cd "$tmp" && clean "AGENT_KIT_LANIFY_URL=$url" AGENT_KIT_LANIFY_PROJECT=DEM "$runner" statuses 2>&1)"; rc=$?; check "$kind, shared: an address from outside" "$EXIT_USAGE" "$rc"
  jq --arg s "$url" '.server = $s' "$shared/config.json" >"$tmp/c" && cp "$tmp/c" "$shared/config.json"
  # a renewed token counts at once; after the connector's uninstall the kit says what to do
  connector "$BAD_TOKEN" "$url"; call statuses; check "$kind, shared: read for each call" "$EXIT_FAILED" "$rc"
  rm -f "${STORE:?}/${SHARED_FILE:?}" "${shared:?}/token" "${shared:?}/setup.json"
  call statuses; check "$kind, shared: gone" "$EXIT_FAILED" "$rc"; contains "$kind, shared: gone, what to do" "No Lanify token. Run the connect command from Lanify" "$out"
done
# --- the connector keeps the token and its server in one value: "TOKEN SERVER" ---------------------------------------------------------------
readonly FOR_ANOTHER="the token is for another server"
for kind in mac linux; do
  fresh "bound-$kind" "$kind"; connector "$token $url" "$url"; before="$(cat "$shared"/*)"; bare
  check "$kind, bound" 0 "$rc"; contains "$kind, bound: connected" "Connected to Demo Team." "$out"; eq "$kind, bound: the machine file" "connection=connector" "$(cat "$machine")"
  eq "$kind, bound: the connector's files stay" "$before" "$(cat "$shared"/*)"; call statuses; check "$kind, bound: statuses" 0 "$rc"; contains "$kind, bound: statuses" Doing "$out"
  connector "$token $url/" "$url"; call statuses; check "$kind, bound: a slash after the address" 0 "$rc"
  # a token bound to another server is never sent
  n="$(nreq)"; connector "$token https://other.example" "$url"; call statuses
  check "$kind, bound elsewhere: statuses" "$EXIT_USAGE" "$rc"; contains "$kind, bound elsewhere: says so" "$FOR_ANOTHER" "$out"; eq "$kind, bound elsewhere: nothing was sent" "$n" "$(nreq)"
  fresh "elsewhere-$kind" "$kind"; connector "$token https://other.example" "$url"; n="$(nreq)"; bare
  check "$kind, bound elsewhere: setup" "$EXIT_FAILED" "$rc"; contains "$kind, bound elsewhere: setup says so" "$FOR_ANOTHER" "$out"; eq "$kind, bound elsewhere: setup sends nothing" "$n" "$(nreq)"; [ ! -s "$machine" ] || fail "$kind, bound elsewhere: the machine file was written"
done
fresh open linux; connector "$token" "$url"; chmod "$PUBLIC" "$shared/token"; bare; check "a token file others can read" "$EXIT_FAILED" "$rc"; contains "a token file others can read: says so" "only you can read" "$out"; nothing_saved "a token file others can read"
mv "$shared/token" "$shared/real"; chmod "$PRIVATE" "$shared/real"; ln -s real "$shared/token"; bare; check "a token file that is a link" "$EXIT_FAILED" "$rc"
fresh broken linux; connector "$token" "$url"; echo '{' >"$shared/config.json"; bare; check "a broken config.json" "$EXIT_FAILED" "$rc"; nothing_saved "a broken config.json"
# a connection of the kit's own gives way to the connector's
fresh change mac; in_terminal "$url|$token"; connector "$token" "$url"; echo 'project=DEM' >>"$machine"; bare; check "own, then shared" 0 "$rc"; eq "own, then shared: the machine file" "project=DEM"$'\n'"connection=connector" "$(cat "$machine")"

# --- the last hint: gitleaks is asked for only when the kit finds none, packaged or on PATH ----------------------------------------------------
readonly GITLEAKS_HINT="Install gitleaks"
rm "$common/gitleaks"
fresh no-gitleaks mac; connector "$token" "$url"; bare; check "no gitleaks" 0 "$rc"; contains "no gitleaks: the hint" "$GITLEAKS_HINT" "$out"
mkdir -p "$tmp/package/bin"; printf '#!/bin/sh\nexit 0\n' >"$tmp/package/bin/gitleaks"; chmod +x "$tmp/package/bin/gitleaks"
package="$tmp/package"
fresh packaged-gitleaks mac; connector "$token" "$url"; bare; check "a packaged gitleaks" 0 "$rc"; lacks "a packaged gitleaks: no hint" "$GITLEAKS_HINT" "$out"

lacks "no token in any output" "$token" "$(cat "$all")"; lacks "nor the earlier one" "$OLD_TOKEN" "$(cat "$all")"; lacks "no refused token either" "$BAD_TOKEN" "$(cat "$all")"
exit "$fails"
