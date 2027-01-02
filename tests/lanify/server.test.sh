#!/usr/bin/env bash
# tracker.server in agent-kit.json: the Lanify server the repo's task numbers belong to. It is compared with the computer's
# connection and never used as the address. Offline: the stub server of tests/lib and a fake `security`. The stub is the
# "development" server the computer is connected to; the "production" address is made up and never contacted.
source "$(dirname "$0")/../lib/lib.sh"
# shellcheck source=../lib/lanify-stub.sh
source "$src/tests/lib/lanify-stub.sh"
readonly EXIT_USAGE=2
readonly ITEM=demo-lanify-token
readonly PRODUCTION=https://api.example.test
readonly OTHER_PORT=1
readonly A_NUMBER=5   # JSON, but no text
readonly adapter="$src/kit/templates/project/trackers/lanify.sh" runner="$src/kit/bin/host/lanify"
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; stubpid=""
trap '[ -n "$stubpid" ] && kill "$stubpid" 2>/dev/null; rm -rf "$tmp"' EXIT
trap 'exit 1' INT TERM HUP PIPE
export HOME="$tmp/home" GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
conf="$HOME/.config/agent-kit"; machine="$conf/lanify"; repo="$tmp/repo"; failed="$HOME/.local/state/agent-kit/lanify/failed"
mkdir -p "$conf" "$tmp/shim" "$HOME/.config/lanify-connect"; git init -q -b main "$repo"
lanify_stub_start
cat >"$tmp/shim/security" <<SHIM_EOF
#!/usr/bin/env bash
echo "\$*" >>"$tmp/security.log"
echo "$token"
SHIM_EOF
chmod +x "$tmp/shim/security"
printf '%s\n%s\n' "$ITEM" lanify-connect@connect >"$conf/secrets.txt"
printf 'url=%s\ntoken_item=%s\n' "$url" "$ITEM" >"$machine"

is() { [ "$2" = "$3" ] || { echo "  $1: expected '$2', got '$3'"; fails=$((fails+1)); }; }
names() {   # names SERVER-VALUE-AS-JSON: the repo's agent-kit.json; no argument: no server key
  if [ $# -eq 0 ]; then echo '{"tracker":{"project":"DEM"}}'; else printf '{"tracker":{"project":"DEM","server":%s}}\n' "$1"; fi >"$repo/agent-kit.json"
}
IN=""
r() {   # r CMD [VAR=VALUE...] -- ARGS...: in the repo, with $IN on stdin; sets out, err, rc, before (requests), kc (Keychain reads)
  local cmd="$1" envv=(); shift
  while [ "$1" != -- ]; do envv+=("$1"); shift; done; shift
  before="$(nreq)"; : >"$tmp/security.log"
  out="$(cd "$repo" && printf '%s' "$IN" | env -i "HOME=$HOME" "PATH=$tmp/shim:$PATH" AGENT_KIT_LANIFY_WRITE=1 ${envv[@]+"${envv[@]}"} bash "$cmd" "$@" 2>"$tmp/err")"; rc=$?
  err="$(cat "$tmp/err")"; kc="$(cat "$tmp/security.log")"
}
own() { r "$adapter" "LANIFY_TOKEN=$token" "AGENT_KIT_LANIFY_URL=$url" -- "$@"; }   # the adapter on its own
kit() { r "$runner" -- "$@"; }                                                     # through host/lanify
ok() { check "$1" 0 "$rc"; }
refused() {   # refused LABEL: exit 2, before the token is read, nothing sent or saved
  check "$1: exit 2" "$EXIT_USAGE" "$rc"; is "$1: no request" "$before" "$(nreq)"; is "$1: the token is not read" "" "$kc"
  is "$1: nothing on stdout" "" "$out"; [ ! -e "$failed" ] || { echo "  $1: the refused write was saved"; fails=$((fails+1)); rm -rf "$failed"; }
}
both_named() {   # both_named LABEL: the message names the repo's server and the computer's, and how to change the connection
  contains "$1: names the repo's server" "$PRODUCTION" "$err"; contains "$1: names the connection's server" "$url" "$err"
  contains "$1: names the key" "tracker.server" "$err"; contains "$1: says how to change the connection" "lanify-setup" "$err"
}

# --- no key: nothing changes ----------------------------------------------------------------------------------------------------------------
names; own show DEM-1; ok "no key, the adapter"; kit show DEM-1; ok "no key, host/lanify"
names null; kit show DEM-1; ok "a null key is no key"

# --- the server the computer is connected to ----------------------------------------------------------------------------------------------
names "\"$url\""; own show DEM-1; ok "the same server, the adapter"; kit show DEM-1; ok "the same server, host/lanify"
names "\"$url/\""; kit show DEM-1; ok "the same server with a slash"
names "\"${url/127.0.0.1/LOCALHOST}\""; kit show DEM-1; check "another host name for this computer is another server" "$EXIT_USAGE" "$rc"

# --- another server: every command stops, reads too ---------------------------------------------------------------------------------------
names "\"$PRODUCTION\""
for call in "show DEM-1" "size DEM-1" "statuses" "search printers" "children DEM-1" "description DEM-1" "check-spec-link DEM-1 $PRODUCTION/x" \
  "move DEM-1 Doing" "set-spec-link DEM-1 $PRODUCTION/x" "set-description DEM-1 0" "new" "file-bug Bug" "create-slice DEM-1"; do
  read -ra words <<<"$call"; IN="A title"
  own "${words[@]}"; refused "the adapter, ${words[0]}"; both_named "the adapter, ${words[0]}"
  kit "${words[@]}"; refused "host/lanify, ${words[0]}"; both_named "host/lanify, ${words[0]}"
done
IN=""
for other in "http://127.0.0.1:$OTHER_PORT" "https://${url#http://}" "https://127.0.0.1"; do
  names "\"$other\""; kit show DEM-1; refused "another scheme, host or port: $other"
done

# an address with a password is not named, whichever way it came
names "\"$PRODUCTION\""
r "$adapter" "LANIFY_TOKEN=$token" "AGENT_KIT_LANIFY_URL=https://bob:pw-FAKE@dev.example.test" -- show DEM-1
refused "a password in the connection, the adapter"; lacks "a password in the connection is not echoed" pw-FAKE "$err"
printf 'url=https://bob:pw-FAKE@dev.example.test\ntoken_item=%s\n' "$ITEM" >"$machine"
kit show DEM-1; refused "a password in url="; lacks "a password in url= is not echoed" pw-FAKE "$err"
printf 'url=%s\ntoken_item=%s\n' "$url" "$ITEM" >"$machine"

# the key is only compared: the connection stays the address, also when the repo names a server that answers
names "\"$PRODUCTION\""; r "$runner" "AGENT_KIT_LANIFY_URL=$PRODUCTION" -- show DEM-1
check "the environment cannot point the token at the repo's server" "$EXIT_USAGE" "$rc"; is "the token is not read for it" "" "$kc"

# the connector's connection is compared the same way
printf 'connection=connector\n' >"$machine"; printf '{"server":"%s"}\n' "$url" >"$HOME/.config/lanify-connect/config.json"
names "\"$PRODUCTION\""; kit show DEM-1; refused "the connector's server"; both_named "the connector's server"
names "\"$url\""; kit show DEM-1; ok "the connector's server, the same"
printf 'url=%s\ntoken_item=%s\n' "$url" "$ITEM" >"$machine"

# `workspace` names no task: it is how a connection is checked, in any folder
names "\"$PRODUCTION\""; kit workspace; ok "workspace, through host/lanify"; own workspace; ok "workspace, the adapter"

# --- a value that is no address -----------------------------------------------------------------------------------------------------------
for bad in '""' '"api.example.test"' '"ftp://api.example.test"' '"https://"' '"https://api.example.test/a b"' '"https://user:pw-FAKE@api.example.test"' "$A_NUMBER" '["https://api.example.test"]' false; do
  names "$bad"; own show DEM-1; refused "a bad value $bad, the adapter"; contains "a bad value $bad: names the key" "tracker.server" "$err"
  lacks "a bad value $bad: a password is not echoed" pw-FAKE "$err"
  kit show DEM-1; refused "a bad value $bad, host/lanify"
done
echo 'not json' >"$repo/agent-kit.json"; own show DEM-1; check "an unreadable agent-kit.json" "$EXIT_USAGE" "$rc"

[ "$fails" -eq 0 ] || exit 1
exit 0
