#!/usr/bin/env bash
# kit/bin/host/lanify-sessions: whether a project's sessions show in Lanify, turning that on, a no, and the connect command.
# A temp HOME, a stand-in for the connector's program and for curl; the real ones and any server are never touched.
# Every case runs for a committed agent-kit.json and for private/agent-kit.json, and leaves `git status` clean.
source "$(dirname "$0")/../lib/lib.sh"
# shellcheck source=program-stub.sh
source "$src/tests/lanify/program-stub.sh"
readonly EXIT_NO=1 EXIT_USAGE=2
readonly HANG_LIMIT_MS=3000
readonly NAMED_ARGS=2   # the label and the folder
readonly KEY=LAN
readonly STATE_REL=".local/state/agent-kit/lanify-sessions/$KEY"
readonly ON_CALL="on $KEY" BARE_ON=on
readonly NOT_LINKED="NOT linked"
readonly PRESENT_KEY=NEW   # what the stand-in answers in the mode renamed
readonly PROGRAM_SAYS="Lanify is on for this folder."
readonly LAYOUTS="committed private"
readonly BAD_KEYS=("LAN; rm" "../x")
tmp="$(cd "$(mktemp -d)" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home" GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL="$tmp/gitconfig"
mkdir -p "$HOME"
git config --file "$tmp/gitconfig" user.email t@example.com; git config --file "$tmp/gitconfig" user.name t
unset AGENT_KIT_PROJECT AGENT_KIT_OS
script="$src/kit/bin/host/lanify-sessions"
lanify_program_start "$tmp/stub"

is() { [ "$2" = "$3" ] || { echo "  $1: expected '$2', got '$3'"; fails=$((fails+1)); }; }
adapter() { jq -nc --arg n "$1" --arg k "$2" '{tracker: {name: $n, project: $k}}'; }
# project DIR LAYOUT [ADAPTER]: a repository with its adapter committed, or in an ignored private/; no ADAPTER, no file
project() {
  local dir="$1" layout="$2" json="${3-}"
  git init -q -b main "$dir"; echo x >"$dir/file"; echo 'private/' >>"$dir/.git/info/exclude"
  if [ -n "$json" ]; then
    if [ "$layout" = private ]; then mkdir -p "$dir/private"; printf '%s\n' "$json" >"$dir/private/agent-kit.json"
    else printf '%s\n' "$json" >"$dir/agent-kit.json"; fi
  fi
  git -C "$dir" add -A; git -C "$dir" commit -qm first
}
# ses LABEL DIR ARGS...: the script run in DIR; sets out (stdout), err, all and rc, and checks that the repository stayed clean
ses() {
  local label="$1" dir="$2"; shift "$NAMED_ARGS"
  out="$(cd "$dir" && bash "$script" "$@" 2>"$tmp/err")"; rc=$?; err="$(cat "$tmp/err")"; all="$out"$'\n'"$err"
  if [ -d "$dir/.git" ] || [ -f "$dir/.git" ]; then is "$label: git status" "" "$(git -C "$dir" status --porcelain)"; fi
}
word() {   # word LABEL DIR WANT: `state` answers that one word and exits 0
  ses "$1" "$2" state
  check "$1" 0 "$rc"; is "$1" "$3" "$out"
}
reset() { rm -rf "$HOME/.local"; lanify_program_forget; rm -f "$lp_state/curl-fails"; }

# --- the stand-in itself, so that a failure below is the script's -------------------------------------------------------------
mkdir -p "$tmp/probe"
lanify_program_install links
is "stand-in: off before on" '{"on":false,"project":null}' "$(cd "$tmp/probe" && "$HOME/$LP_PROGRAM_REL" folder --json)"
(cd "$tmp/probe" && "$HOME/$LP_PROGRAM_REL" on "$KEY" >/dev/null); check "stand-in: on" 0 $?
contains "stand-in: linked after on" '"on":true' "$(cd "$tmp/probe" && "$HOME/$LP_PROGRAM_REL" folder --json)"
lanify_program_mode old
(cd "$tmp/probe" && "$HOME/$LP_PROGRAM_REL" folder --json >/dev/null 2>&1); check "stand-in: an old program and folder --json" "$EXIT_USAGE" $?
reset
curl -fsSL https://lanify.app/connect.sh | sh >/dev/null
[ -x "$HOME/$LP_PROGRAM_REL" ] || { echo "  stand-in: curl did not install the program"; fails=$((fails+1)); }

for layout in $LAYOUTS; do
  reset
  p="$tmp/$layout/proj"; mkdir -p "$tmp/$layout"; project "$p" "$layout" "$(adapter lanify "$KEY")"

  # --- state ------------------------------------------------------------------------------------------------------------------
  word "$layout: state, no program" "$p" missing
  lanify_program_install off; chmod -x "$HOME/$LP_PROGRAM_REL"
  word "$layout: state, a program that cannot run" "$p" missing
  for pair in off:off links:off other:on noproject:on unreadable:unknown garbage:unknown old:old; do
    lanify_program_install "${pair%%:*}"
    word "$layout: state, ${pair%%:*}" "$p" "${pair#*:}"
  done
  lanify_program_install hang
  started="$(lanify_program_ms)"; word "$layout: state, a program that hangs" "$p" unknown
  took=$(($(lanify_program_ms) - started))
  [ "$took" -lt "$HANG_LIMIT_MS" ] || { echo "  $layout: state with a hanging program took $took ms"; fails=$((fails+1)); }

  # --- on ---------------------------------------------------------------------------------------------------------------------
  reset; lanify_program_install links
  ses "$layout: on" "$p" on
  check "$layout: on" 0 "$rc"; contains "$layout: on says linked" "linked" "$all"; lacks "$layout: on" "$NOT_LINKED" "$all"
  is "$layout: on makes one call, with the key" "$ON_CALL" "$(lanify_program_ons)"
  is "$layout: on runs in the project" "$p" "$(awk -F '\t' -v a="$ON_CALL" '$2 == a { print $1 }' "$lp_state/calls")"
  success="$(grep -vF "$PROGRAM_SAYS" <<<"$out" | grep -i linked | tail -n 1)"
  word "$layout: state after on" "$p" on

  reset; lanify_program_install off
  ses "$layout: on that stays off" "$p" on
  check "$layout: on that stays off" "$EXIT_NO" "$rc"
  contains "$layout: on that stays off says so" "$NOT_LINKED" "$all"
  contains "$layout: on that stays off shows the program's answer" "no token yet" "$all"
  [ -z "$success" ] || lacks "$layout: on that stays off claims no success" "$success" "$all"
  is "$layout: on that stays off, one call" "$ON_CALL" "$(lanify_program_ons)"

  reset; lanify_program_install other
  ses "$layout: on, linked to another project" "$p" on
  check "$layout: on, linked to another project" "$EXIT_NO" "$rc"
  contains "$layout: on, linked to another project says so" "$NOT_LINKED" "$all"
  contains "$layout: on, linked to another project names it" "OTH" "$all"

  # a folder turned on by an older connector has no project, and a refused key leaves it so
  reset; lanify_program_install noproject
  ses "$layout: on, still no project" "$p" on
  check "$layout: on, still no project" "$EXIT_NO" "$rc"
  contains "$layout: on, still no project says so" "$NOT_LINKED" "$all"
  [ -z "$success" ] || lacks "$layout: on, still no project claims no success" "$success" "$all"

  # Lanify takes a project's former key and then names the present one
  reset; lanify_program_install renamed
  ses "$layout: on, a renamed key" "$p" on
  check "$layout: on, a renamed key" 0 "$rc"
  lacks "$layout: on, a renamed key" "$NOT_LINKED" "$all"
  contains "$layout: on, a renamed key names the present one" "$PRESENT_KEY" "$all"

  reset; lanify_program_install old
  ses "$layout: on, old connector" "$p" on
  check "$layout: on, old connector: the program's own exit code" 0 "$rc"
  # `on KEY` may not be tried first: the old program answers it with its usage
  is "$layout: on, old connector gets no key" "$BARE_ON" "$(lanify_program_ons)"
  contains "$layout: on, old connector shows its answer" "$PROGRAM_SAYS" "$all"
  contains "$layout: on, old connector cannot tell" "cannot tell" "$all"
  [ -z "$success" ] || lacks "$layout: on, old connector claims no link" "$success" "$all"

  reset
  ses "$layout: on, no program" "$p" on
  check "$layout: on, no program" "$EXIT_NO" "$rc"; contains "$layout: on, no program names it" "lanify" "$all"
  is "$layout: on, no program runs no curl" 0 "$(lanify_program_curls)"

  # --- no ---------------------------------------------------------------------------------------------------------------------
  reset
  ses "$layout: no, without the program" "$p" no
  check "$layout: no, without the program" 0 "$rc"
  [ -f "$HOME/$STATE_REL/declined" ] || { echo "  $layout: no left no record under $STATE_REL"; fails=$((fails+1)); }
  word "$layout: state after no, no program" "$p" declined
  lanify_program_install off
  word "$layout: state after no, program there" "$p" declined
  git -C "$p" worktree add -q "$tmp/$layout/second" -b second
  word "$layout: a no holds in a second worktree" "$tmp/$layout/second" declined
  reset
  ses "$layout: no, in a second worktree" "$tmp/$layout/second" no
  check "$layout: no, in a second worktree" 0 "$rc"
  word "$layout: that no holds in the project" "$p" declined

  lanify_program_install links
  ses "$layout: on after a no" "$p" on
  check "$layout: on after a no" 0 "$rc"
  [ ! -e "$HOME/$STATE_REL/declined" ] || { echo "  $layout: on left the no in place"; fails=$((fails+1)); }
  word "$layout: state after on after a no" "$p" on
  is "$layout: state, on and no never run curl" 0 "$(lanify_program_curls)"

  # --- connect ----------------------------------------------------------------------------------------------------------------
  reset; lanify_program_mode off
  ses "$layout: connect" "$p" connect
  check "$layout: connect" 0 "$rc"
  is "$layout: connect runs the public command once" "$LP_CONNECT_ARGS" "$(cat "$lp_state/curl.log")"
  contains "$layout: connect passes the output on" "$LP_CURL_SAYS" "$all"
  [ -x "$HOME/$LP_PROGRAM_REL" ] || { echo "  $layout: connect left no program"; fails=$((fails+1)); }
  is "$layout: connect turns no folder on" "" "$(lanify_program_ons)"

  reset; : >"$lp_state/curl-fails"
  ses "$layout: connect that fails" "$p" connect
  check "$layout: connect that fails" "$EXIT_NO" "$rc"; contains "$layout: connect that fails says so" "not connected" "$all"
  is "$layout: connect that fails runs curl once" 1 "$(lanify_program_curls)"
done

# --- which projects count ----------------------------------------------------------------------------------------------------
reset; lanify_program_install off
project "$tmp/upper" committed "$(adapter Lanify "$KEY")"
word "a tracker name in another letter case" "$tmp/upper" off
ses "DIR names the folder" "$tmp/probe" state "$tmp/upper"
is "DIR names the folder" off "$out"
AGENT_KIT_OS=windows word "Windows" "$tmp/upper" other
project "$tmp/filetracker" committed "$(adapter "file" "$KEY")"
project "$tmp/noadapter" committed
others=("$tmp/filetracker" "$tmp/noadapter")
n=0
for bad in "${BAD_KEYS[@]}"; do
  n=$((n+1)); project "$tmp/bad$n" committed "$(adapter lanify "$bad")"; others+=("$tmp/bad$n")
done
for p in "${others[@]}"; do
  label="${p##*/}"; lanify_program_forget
  word "$label: state" "$p" other
  ses "$label: on" "$p" on; check "$label: on" "$EXIT_USAGE" "$rc"
  is "$label: on turns nothing on" "" "$(lanify_program_ons)"
  ses "$label: no" "$p" no; check "$label: no" "$EXIT_USAGE" "$rc"
  is "$label: no curl" 0 "$(lanify_program_curls)"
done
[ ! -e "$HOME/.local/state/agent-kit/x" ] || { echo "  a key with .. reached a path"; fails=$((fails+1)); }
reset
ses "connect needs no Lanify project" "$tmp/filetracker" connect
check "connect needs no Lanify project" 0 "$rc"; is "connect in a file tracker project runs curl once" 1 "$(lanify_program_curls)"
ses "a wrong call" "$tmp/upper" nonsense; check "a wrong call" "$EXIT_USAGE" "$rc"
exit "$((fails > 0))"
