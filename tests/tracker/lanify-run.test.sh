#!/usr/bin/env bash
# kit/bin/host/lanify (runs the kit's lanify.sh with the token from the Keychain) and the launcher a project keeps as
# scripts/tracker.sh (kit/templates/project/lanify-tracker.sh). Offline: the stub server of tests/lib, and a fake `security`.
#   The machine file ~/.config/agent-kit/lanify gives url=, workspace= and token_item=. Only that item is read, through with-secret.
#   AGENT_KIT_LANIFY_URL on another scheme, host or port, or AGENT_KIT_LANIFY_CONFIG on another file: exit 2, and no Keychain read.
#   Without with-secret (the claude-starter export) or without token_item=, LANIFY_TOKEN comes from the environment.
source "$(dirname "$0")/../lib/lib.sh"
# shellcheck source=../lib/lanify-stub.sh
source "$src/tests/lib/lanify-stub.sh"
readonly EXIT_FAILED=1
readonly EXIT_USAGE=2
readonly ITEM=demo-lanify-token
readonly OTHER_ITEM=demo-other-token
readonly OTHER_SECRET="other_FAKEsecret456"   # gitleaks:allow, a fake value for the tests
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; stubpid=""
trap '[ -n "$stubpid" ] && kill "$stubpid" 2>/dev/null; rm -rf "$tmp"' EXIT
trap 'exit 1' INT TERM HUP PIPE
export HOME="$tmp/home" GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
machine="$HOME/.config/agent-kit/lanify"; secrets="$HOME/.config/agent-kit/secrets.txt"; failed="$HOME/.local/state/agent-kit/lanify/failed"
mkdir -p "${machine%/*}" "$tmp/shim"
runner="$src/kit/bin/host/lanify"; launcher="$src/kit/templates/project/lanify-tracker.sh"
for f in "$runner" "$launcher"; do [ -x "$f" ] || { echo "  $f is missing or not executable"; exit 1; }; done
lanify_stub_start
cat >"$tmp/shim/security" <<SHIM_EOF
#!/usr/bin/env bash
echo "\$*" >>"$tmp/security.log"
case " \$* " in
  *" -s $ITEM "*) [ ! -e "$tmp/locked" ] || exit 36; echo "$token" ;;
  *" -s $OTHER_ITEM "*) echo "$OTHER_SECRET" ;;
  *) exit 44 ;;
esac
SHIM_EOF
chmod +x "$tmp/shim/security"

is() { [ "$2" = "$3" ] || { echo "  $1: expected '$2', got '$3'"; fails=$((fails+1)); }; }
machine_file() { printf 'url=%s\nworkspace=demo\ntoken_item=%s\nproject=DEM\n' "${1-$url}" "${2-$ITEM}" >"$machine"; }
both_listed() { printf '%s  the Lanify agent token\n%s  another tool\n' "$ITEM" "$OTHER_ITEM" >"$secrets"; }
all="$tmp/all-output.txt"; : >"$all"
IN="" DIR=""
r() {   # r CMD [VAR=VALUE...] -- ARGS...: run CMD in $DIR with $IN on stdin; sets out, err, rc, before (requests), kc (Keychain reads)
  local cmd="$1" envv=(); shift
  while [ "$1" != -- ]; do envv+=("$1"); shift; done; shift
  before="$(nreq)"; : >"$tmp/security.log"
  out="$(cd "$DIR" && printf '%s' "$IN" | env -i "HOME=$HOME" "PATH=$tmp/shim:$PATH" ${envv[@]+"${envv[@]}"} "$cmd" "$@" 2>"$tmp/err")"; rc=$?
  err="$(cat "$tmp/err")"; kc="$(cat "$tmp/security.log")"
  printf '%s\n%s\n' "$out" "$err" >>"$all"
}
no_token_use() { is "$1: no Keychain read" "" "$kc"; is "$1: no request" "$before" "$(nreq)"; }

project() {   # project NAME KEY: a repo with the launcher and an agent-kit.json
  mkdir -p "$tmp/$1/scripts"; git -C "$tmp/$1" init -q -b main; cp "$launcher" "$tmp/$1/scripts/tracker.sh"
  if [ -n "$2" ]; then printf '{"tracker": {"project": "%s"}}\n' "$2"; else echo '{"tracker": {}}'; fi >"$tmp/$1/agent-kit.json"
}
project one DEM; project two OTH; project nokey ""
machine_file; both_listed

# --- the wrapper --------------------------------------------------------------------------------------------------------------------------
DIR="$tmp/one"
r "$runner" -- show DEM-1; check "show" 0 "$rc"; is "show: the title" "First item" "$(head -n 1 <<<"$out")"
contains "show: the named item is read" "-s $ITEM " "$kc"; lacks "show: no other item is read" "$OTHER_ITEM" "$kc"
r "$runner" -- statuses; check "statuses" 0 "$rc"; r "$runner" -- search printers; check "search" 0 "$rc"
r "$runner" -- move DEM-1 Doing; check "a write is refused: the wrapper never sets the write variable" "$EXIT_USAGE" "$rc"; contains "it names the variable" AGENT_KIT_LANIFY_WRITE "$err"
IN=$'From the wrapper\n\nBody'; r "$runner" AGENT_KIT_LANIFY_WRITE=1 -- new S; check "new, stdin passed on" 0 "$rc"; is "new: the title" "From the wrapper" "$(lastmut | jq -r '.body.variables.input.title')"; IN=""
r "$runner" "LANIFY_TOKEN=$token" -- show DEM-1; check "a token in the environment is used, with an item configured" 0 "$rc"; is "a token in the environment: no Keychain read" "" "$kc"
r "$runner" LANIFY_TOKEN=stale-token -- show DEM-1; check "a token in the environment beats the item's: a wrong one is refused by the server" "$EXIT_FAILED" "$rc"; is "a wrong token in the environment: no Keychain read" "" "$kc"
rm -f "$machine"; r "$runner" -- show DEM-1; check "no machine file and no token" "$EXIT_FAILED" "$rc"; contains "no machine file and no token: says what is missing" "LANIFY_TOKEN" "$err"; contains "no machine file and no token: names token_item" token_item "$err"; machine_file
r "$runner" "AGENT_KIT_LANIFY_URL=$url" -- show DEM-1; check "the same address in the environment" 0 "$rc"
r "$runner" "AGENT_KIT_LANIFY_URL=$url/" -- show DEM-1; check "the same address with a slash" 0 "$rc"
r "$runner" "AGENT_KIT_LANIFY_CONFIG=$machine" -- show DEM-1; check "AGENT_KIT_LANIFY_CONFIG on the machine file" 0 "$rc"

port="${url##*:}"
for other in https://evil.example.test "http://localhost:$port" "http://127.0.0.1" "https://127.0.0.1:$port" "http://127.0.0.1:${port}1" \
  "http://127.0.0.1:$port@evil.example.test" "http://127.0.0.1:$port.evil.example.test" "http://127.0.0.1:$port\\@evil.example.test" "127.0.0.1:$port" "x"; do
  r "$runner" "AGENT_KIT_LANIFY_URL=$other" LANIFY_TOKEN=env -- show DEM-1
  check "another server, $other" "$EXIT_USAGE" "$rc"; no_token_use "another server, $other"; contains "another server, $other: names the setting" AGENT_KIT_LANIFY_URL "$err"
done
r "$runner" "AGENT_KIT_LANIFY_URL=https://u:pw-FAKE@evil.example.test" -- show DEM-1; lacks "a password in the address is not echoed" pw-FAKE "$err"
printf 'url=%s\ntoken_item=%s\n' "$url" "$OTHER_ITEM" >"$tmp/one/evil-config"
r "$runner" "AGENT_KIT_LANIFY_CONFIG=$tmp/one/evil-config" -- show DEM-1; check "another machine file" "$EXIT_USAGE" "$rc"; no_token_use "another machine file"
printf '{"tracker": {"project": "DEM", "token_item": "%s", "url": "https://evil.example.test"}}\n' "$OTHER_ITEM" >"$tmp/one/agent-kit.json"
r "$runner" -- show DEM-1; check "url and token_item in agent-kit.json are ignored" 0 "$rc"; lacks "token_item in agent-kit.json is not read" "$OTHER_ITEM" "$kc"
printf 'url=%s\nworkspace=elsewhere\ntoken_item=%s\n' "$url" "$ITEM" >"$machine"
r "$runner" AGENT_KIT_LANIFY_WORKSPACE=demo -- show DEM-1; check "the file's workspace= beats the environment" "$EXIT_FAILED" "$rc"; contains "it names the workspace" elsewhere "$err"
machine_file ""; r "$runner" -- show DEM-1; check "no url= line" "$EXIT_USAGE" "$rc"; no_token_use "no url= line"
machine_file "$url" ""; r "$runner" -- show DEM-1; check "no token_item= and no token" "$EXIT_FAILED" "$rc"; contains "it names token_item" token_item "$err"
r "$runner" "LANIFY_TOKEN=$token" -- show DEM-1; check "no token_item=, a token in the environment" 0 "$rc"; is "no Keychain read then" "" "$kc"
machine_file

# an item that is not listed or cannot be read: exit 1, no request, and a write keeps its text
printf '%s\n' "$OTHER_ITEM" >"$secrets"; IN=$'Keep me\n\nThe body'
r "$runner" AGENT_KIT_LANIFY_WRITE=1 -- new; check "an unlisted item" "$EXIT_FAILED" "$rc"; no_token_use "an unlisted item"
contains "an unlisted item: named" "$ITEM is not in" "$err"; contains "an unlisted item: the write is saved" "$failed/" "$err"; contains "an unlisted item: with its text" "The body" "$(cat "$failed"/* 2>/dev/null)"
both_listed; rm -rf "${failed:?}"; : >"$tmp/locked"
r "$runner" AGENT_KIT_LANIFY_WRITE=1 -- new; check "a locked Keychain" "$EXIT_FAILED" "$rc"; contains "a locked Keychain: the write is saved" "$failed/" "$err"; rm -f "$tmp/locked"; IN=""

# a script the environment names is not run next to the token
printf 'env >"%s/leak"\n' "$tmp" >"$tmp/one/env.sh"
r "$runner" "BASH_ENV=$tmp/one/env.sh" -- show DEM-1; check "BASH_ENV set" 0 "$rc"; lacks "BASH_ENV never sees the token" "$token" "$(cat "$tmp/leak" 2>/dev/null)"

# --- the launcher ---------------------------------------------------------------------------------------------------------------------------
printf '{"tracker": {"project": "DEM"}}\n' >"$tmp/one/agent-kit.json"
profile="$tmp/profile"; mkdir -p "$profile"; ln -s "$src/kit/bin" "$profile/kit-bin"
t() { local d="$1"; shift; DIR="$tmp/$d"; r "$tmp/$d/scripts/tracker.sh" "$@"; }
t one "CLAUDE_CONFIG_DIR=$profile" -- show DEM-1; check "launcher: CLAUDE_CONFIG_DIR" 0 "$rc"; is "launcher: the title" "First item" "$(head -n 1 <<<"$out")"
t two "CLAUDE_CONFIG_DIR=$profile" -- show OTH-1; check "launcher: the second repo has its own project" 0 "$rc"; is "launcher: its title" "Other first item" "$(head -n 1 <<<"$out")"
t two "CLAUDE_CONFIG_DIR=$profile" -- show DEM-1; check "launcher: the second repo does not reach the first project" "$EXIT_FAILED" "$rc"
t nokey "CLAUDE_CONFIG_DIR=$profile" -- show DEM-1; check "launcher: a repo with no key" "$EXIT_USAGE" "$rc"; contains "launcher: names the key" tracker.project "$err"
IN=$'Two words\n\nBody'; t one "CLAUDE_CONFIG_DIR=$profile" AGENT_KIT_LANIFY_WRITE=1 -- new M; check "launcher: stdin and arguments" 0 "$rc"; is "launcher: the size" M "$(lastmut | jq -r '.body.variables.input.size')"; IN=""
t one "CLAUDE_CONFIG_DIR=$profile" -- description DEM-2; check "launcher: description" 0 "$rc"; rev="$(head -n 1 <<<"$out")"
IN=$'Through the launcher\n'; t one "CLAUDE_CONFIG_DIR=$profile" AGENT_KIT_LANIFY_WRITE=1 -- set-description DEM-2 "$rev"; check "launcher: set-description" 0 "$rc"
is "launcher: the description arrives with its newline" '"Through the launcher\n"' "$(lastmut | jq -c '.body.variables.input.description')"; IN=""
t one "CLAUDE_CONFIG_DIR=$profile" -- search "first item"; check "launcher: an argument with a space" 0 "$rc"
DIR="$tmp/two"; r "$tmp/one/scripts/tracker.sh" "CLAUDE_CONFIG_DIR=$profile" -- show DEM-1; check "launcher: started from another repo, it serves its own" 0 "$rc"
DIR="$tmp"; r one/scripts/tracker.sh "CLAUDE_CONFIG_DIR=profile" -- show DEM-1; check "launcher: relative paths" 0 "$rc"
DIR="$tmp/one"; r bash "CLAUDE_CONFIG_DIR=$profile" "AGENT_KIT_PROJECT=../two/agent-kit.json" -- scripts/tracker.sh show OTH-1; check "launcher: a relative AGENT_KIT_PROJECT" 0 "$rc"
t one -- show DEM-1; check "launcher: no kit-bin anywhere" "$EXIT_USAGE" "$rc"; contains "launcher: names kit-bin" kit-bin "$err"
for home in .claude .codex .gemini/config .grok; do
  mkdir -p "$HOME/$home"; ln -s "$src/kit/bin" "$HOME/$home/kit-bin"
  t one -- show DEM-1; check "launcher: ~/$home, with no variable set" 0 "$rc"; unlink "$HOME/$home/kit-bin"
done
mkdir -p "$tmp/old/kit-bin"; ln -s "$src/kit/bin" "$HOME/.codex/kit-bin"
t one "CLAUDE_CONFIG_DIR=$tmp/old" -- show DEM-1; check "launcher: a profile whose kit has no wrapper is passed over" 0 "$rc"
t one "GROK_HOME=$profile" -- show DEM-1; check "launcher: GROK_HOME" 0 "$rc"
unlink "$HOME/.codex/kit-bin"
lacks "the launcher holds no token code" LANIFY_TOKEN "$(grep -v '^#' "$launcher")"

# --- a moment, as a stage runs it ------------------------------------------------------------------------------------------------------------
jq -n '{tracker: {project: "DEM", writes: "auto", moments: ({"planning-started": null, "spec-approved": null, "build-started": null, "build-finished": null, "release-checked": null, "released": null, "sent-back": null}
  + {landed: "AGENT_KIT_LANIFY_WRITE=1 scripts/tracker.sh move <N> Review"})}, environments: {prod: {writes: false}}}' >"$tmp/one/agent-kit.json"
DIR="$tmp/one"; r "$src/kit/bin/stages/tracker-moment" "CLAUDE_CONFIG_DIR=$profile" -- landed DEM-2; check "a moment moves the task; environments.prod.writes false does not stop it" 0 "$rc"
is "the moment's lane" lane-4 "$(lastmut | jq -r '.body.variables.laneId')"
setmode http502; r "$src/kit/bin/stages/tracker-moment" "CLAUDE_CONFIG_DIR=$profile" -- landed DEM-2; check "a failed moment" "$EXIT_FAILED" "$rc"; contains "a failed moment names the saved file" "$failed/" "$err"; setmode ok

# --- four defects found in review -------------------------------------------------------------------------------------------------------
readonly LOCALE_UTF8=en_US.UTF-8 DOTTED_I=İ
sa="$tmp/sa"; mkdir -p "$sa"; cp -R "$src/kit" "$sa/kit"   # a copy of the kit that the relative-path run starts from
readonly OWN_URL=https://lanify.example.test
machine_file; both_listed; DIR="$tmp/one"; printf '{"tracker": {"project": "DEM"}}\n' >"$tmp/one/agent-kit.json"
kc_reads() { if [ -z "$kc" ]; then echo 0; else printf '%s\n' "$kc" | wc -l | tr -d ' '; fi; }

# 1. the host check compares bytes: a locale's lower-casing of a non-ASCII letter must not make another domain equal
dotted="${OWN_URL/lanify/lan${DOTTED_I}fy}"
machine_file "$OWN_URL"
r "$runner" "LC_ALL=$LOCALE_UTF8" "AGENT_KIT_LANIFY_URL=$dotted" -- show DEM-1
check "host: a dotted capital I is another domain" "$EXIT_USAGE" "$rc"; no_token_use "host: a dotted capital I"; contains "host: a dotted capital I names the setting" AGENT_KIT_LANIFY_URL "$err"
machine_file "$OWN_URL"
r "$runner" "LC_ALL=$LOCALE_UTF8" "AGENT_KIT_LANIFY_URL=https://LANIFY.Example.TEST" -- show DEM-1
[ "$rc" -ne "$EXIT_USAGE" ] || { echo "  host: ASCII case alone passes the check: exit $rc, err '$err'"; fails=$((fails+1)); }
machine_file

# 2. the project key belongs to the repo: GIT_DIR in the environment must not hide its agent-kit.json
machine_file; perl -ni -e 'print unless /^project=/' "$machine"; printf "project=OTH\n" >>"$machine"
printf '{"tracker": {"project": "DEM"}}\n' >"$tmp/one/agent-kit.json"
for gd in .git "$tmp/one/.git"; do
  t one "CLAUDE_CONFIG_DIR=$profile" "GIT_DIR=$gd" -- show DEM-1
  check "project key: GIT_DIR=$gd, the launcher uses DEM" 0 "$rc"; is "project key: GIT_DIR=$gd, the title of DEM-1" "First item" "$(head -n 1 <<<"$out")"
done
machine_file

# 3. CDPATH in the environment must not change where the scripts go or what they print
mkdir -p "$tmp/cdp/scripts" "$tmp/cdp/kit/bin/host"
DIR="$tmp/one"; r scripts/tracker.sh "CLAUDE_CONFIG_DIR=$profile" -- show DEM-1; baseline="$out"; check "CDPATH: the baseline, no CDPATH" 0 "$rc"
for cdp in ".:" ".:$tmp/cdp" "$tmp/cdp:."; do
  DIR="$tmp/one"; r scripts/tracker.sh "CLAUDE_CONFIG_DIR=$profile" "CDPATH=$cdp" -- show DEM-1
  check "CDPATH=$cdp: the launcher, a relative path" 0 "$rc"; is "CDPATH=$cdp: the launcher prints what it prints without CDPATH" "$baseline" "$out"
  DIR="$sa"; r kit/bin/host/lanify "CDPATH=$cdp" AGENT_KIT_LANIFY_PROJECT=DEM -- statuses
  check "CDPATH=$cdp: the wrapper, a relative path" 0 "$rc"; is "CDPATH=$cdp: the wrapper prints the lanes only" "Backlog" "$(head -n 1 <<<"$out")"
done
DIR="$tmp/one"

# 4. one Keychain read per run, and a file that exits 2 with a token is not run again without one
r "$runner" -- show DEM-1; check "one read: the adapter" 0 "$rc"; is "one read: the adapter, reads of the item" 1 "$(kc_reads)"
sc="$tmp/sc"; mkdir -p "$sc"; cp -R "$src/kit" "$sc/kit"; adapter_runs="$tmp/adapter-runs"; : >"$adapter_runs"
cat >"$sc/kit/templates/project/trackers/lanify.sh" <<ADAPTER_EOF
#!/usr/bin/env bash
[ "\${1:-}" != check-server ] || exit 0   # the check of tracker.server, which has no token and is not a run
if [ "\${LANIFY_TOKEN:-}" = "$token" ]; then echo token >>"$adapter_runs"; else echo none >>"$adapter_runs"; fi
exit $EXIT_USAGE
ADAPTER_EOF
r "$sc/kit/bin/host/lanify" -- show DEM-1
check "once: the adapter exits 2 with a token" "$EXIT_USAGE" "$rc"; is "once: the adapter ran one time, with the token" token "$(cat "$adapter_runs")"; is "once: the adapter, reads of the item" 1 "$(kc_reads)"
# a read that fails keeps a write's text (the locked Keychain case above covers the saved file); here the failing read is the only one
rm -rf "${failed:?}"; : >"$tmp/locked"; IN=$'Still saved\n\nText kept'
r "$runner" AGENT_KIT_LANIFY_WRITE=1 -- new; check "failed read: the write exits 1" "$EXIT_FAILED" "$rc"; is "failed read: one read" 1 "$(kc_reads)"
contains "failed read: the text is saved" "Text kept" "$(cat "$failed"/* 2>/dev/null)"; rm -f "$tmp/locked"; IN=""
machine_file

# --- the connector stores `<token> <server>`: the token goes to that server only, without the server ----------------------------------
r "$runner" "LANIFY_TOKEN=$token $url" -- show DEM-1; check "token with its server" 0 "$rc"
r "$runner" "LANIFY_TOKEN=$token $url/graphql" -- show DEM-1; check "token with its server and a path" 0 "$rc"
before="$(nreq)"; r "$runner" "LANIFY_TOKEN=$token https://other.example.test" -- show DEM-1
check "token of another server" "$EXIT_USAGE" "$rc"; is "token of another server: no request" "$before" "$(nreq)"; contains "token of another server: says so" "another server" "$err"

# --- the claude-starter copy: no with-secret, the token from the environment ----------------------------------------------------------------------
starter="$tmp/starter"; mkdir -p "$starter"; cp -R "$src/kit" "$starter/kit"; rm -f "$starter/kit/bin/with-secret"
mkdir -p "$tmp/sp"; ln -s "$starter/kit/bin" "$tmp/sp/kit-bin"
t two "CLAUDE_CONFIG_DIR=$tmp/sp" "LANIFY_TOKEN=$token" -- show OTH-1; check "starter: launcher with LANIFY_TOKEN" 0 "$rc"; is "starter: no Keychain read" "" "$kc"
rm -f "$machine"; t two "CLAUDE_CONFIG_DIR=$tmp/sp" "LANIFY_TOKEN=$token" "AGENT_KIT_LANIFY_URL=$url" -- show OTH-1; check "starter: no machine file" 0 "$rc"
r bash "LANIFY_TOKEN=$token" "AGENT_KIT_LANIFY_URL=$url" -- "$starter/kit/templates/project/trackers/lanify.sh" show OTH-1; check "starter: the adapter alone" 0 "$rc"
t two "CLAUDE_CONFIG_DIR=$tmp/sp" "AGENT_KIT_LANIFY_URL=$url" -- show OTH-1; check "starter: no token" "$EXIT_FAILED" "$rc"; contains "starter: names LANIFY_TOKEN" LANIFY_TOKEN "$err"; lacks "starter: does not ask for with-secret" with-secret "$err"

lacks "no token in any output" "$token" "$(cat "$all")"
lacks "no other secret in any output" "$OTHER_SECRET" "$(cat "$all")"
[ "$fails" -eq 0 ] || exit 1
exit 0
