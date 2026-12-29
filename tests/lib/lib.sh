# shellcheck shell=bash
# Shared helpers. A fixture repo gets copies of bin/ and a fake denylist with a made-up name.
set -uo pipefail   # no -e: tests check exit codes
# A git hook (pre-commit runs tests/run.sh) sets GIT_DIR, GIT_INDEX_FILE and friends. Left in place, every fixture
# git call would act on the real repo. Every suite sources this file, so clear them here, before any git call.
for v in $(env | sed -n 's/=.*//;/^GIT_/p'); do unset "$v"; done
src="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
# playtest-verdict asks for a `## Only you can check` section only when the Head commit is dated 1 January 2027 or later. Fixtures commit
# with today's clock, so the suites that do not test that rule pin the day to the far future; the one that does sets its own.
export AGENT_KIT_OWNER_SECTION_FROM=9999999999
# doctor reads the secrets list and asks the Keychain about each item. No suite may reach the real list or Keychain:
# point it at a file that does not exist (a suite that needs a list sets its own, with a fake `security` on PATH).
export AGENT_KIT_SECRETS="/nonexistent-agent-kit-secrets.txt"
# doctor reads the auto-land list file and asks launchd about the timer: no suite may see the owner's list.
export AGENT_KIT_AUTO_LAND_PROJECTS="/nonexistent-agent-kit-auto-land-projects.txt"
# kit-bin/models/model, kit-bin/models/tier, install and doctor read a machine-local list of unavailable models (~/.config/agent-kit/models-off).
# No suite may see the owner's list: point it at a file that does not exist (a suite that needs a list sets its own).
export AGENT_KIT_MODELS_OFF="/nonexistent-agent-kit-models-off.txt"
export AGENT_KIT_LOCAL_PROJECT_CHECKS="/nonexistent-agent-kit-local-project-checks"   # a suite never runs the owner's local checks
# kit-bin/models/tier and kit-bin/models/model turn a vendor family (sol, astra, ...) into an ID from the machine-local resolved-models file
# (~/.config/agent-kit/resolved-models.json). No suite may see the owner's file: point it at a fixed one (a suite that needs
# another sets its own). The fixture stays at its tracked path: a per-run copy would need an EXIT trap, and most suites set
# their own after sourcing this file (a copy would leak). A suite that runs resolve-models itself MUST set its own
# AGENT_KIT_RESOLVED, or the run rewrites the tracked file (tests/tier/resolve.test.sh does). The hook's weekly lookup is off, so no suite reads the owner's Codex model list.
export AGENT_KIT_RESOLVED="$src/tests/lib/resolved-models.json" AGENT_KIT_MODEL_REFRESH=off
# A suite started from a Codex or Grok session, or from the autoloop's own stage session, inherits CODEX_THREAD_ID,
# CODEX_SANDBOX, GROK_AGENT, GROK_SESSION_ID or AGENT_KIT_LOOP=1. The kit's landing tools (catch-up, auto-land, code-host merge, the land and code-host templates) refuse
# to land then ("the owner must land outside Codex and the headless loop"), so every landing a suite makes would fail. Each
# suite sees none of them (only this process and its children: the real profile's environment is untouched); a suite that
# tests the refusal sets one of them itself, around the one command, and the guard suite checks this clean state.
unset CODEX_THREAD_ID CODEX_SANDBOX GROK_AGENT GROK_SESSION_ID ANTIGRAVITY_CONVERSATION_ID AGENT_KIT_LOOP
# The same for Claude Code, which the landing tools recognise by CLAUDECODE and by the `claude` process above them: in a
# suite they see the owner's own terminal (tests/lib/terminal-bin/ps). A suite that tests a session sets both itself.
unset CLAUDECODE CLAUDE_CODE_SESSION_ID
export PATH="$src/tests/lib/terminal-bin:$PATH"
# install sets git's global init.templateDir and fills the template folder (kit-bin/checks/commit-hooks machine). No suite may
# touch the owner's real ~/.gitconfig: a suite that tests the machine step unsets this and points HOME at its own folder.
export AGENT_KIT_MACHINE_HOOKS=off
fails=0
if [ -z "${TESTLIB_DEFINED:-}" ]; then
  readonly TESTLIB_DEFINED=1
  readonly TESTLIB_BASH_MIN_MAJOR=4
  readonly TESTLIB_DEAD_PORT=9
  readonly TESTLIB_FLAG_GAP_MIN=2
  readonly TESTLIB_ARG_SEP=$'\037'
  readonly TESTLIB_ARGS_MIN=2
  readonly TESTLIB_RE_SHORT=2
  readonly TESTLIB_RE_LONG=3
  readonly TESTLIB_RE_VALUE=6
fi
check() {   # check "label" expected_exit actual_exit
  if [ "$2" = "$3" ]; then :; else echo "  $1: expected exit $2, got $3"; fails=$((fails+1)); fi
}
contains() { grep -qF -- "$2" <<<"$3" || { echo "  $1: output lacks '$2'"; fails=$((fails+1)); }; }
lacks()    { ! grep -qF -- "$2" <<<"$3" || { echo "  $1: output has '$2'"; fails=$((fails+1)); }; }
fixture() {
  tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
  repo="$tmp/repo"; mkdir -p "$repo/bin"; cp -R "$src"/bin/* "$repo/bin/"
  printf '# test list\nZorblax Quint\n' >"$tmp/denylist"
  export AGENT_KIT_DENYLIST="$tmp/denylist"
  printf '# brain test list\nPlumbus Kettle\n' >"$tmp/private-denylist"
  printf '# denylists for brain/\n%s\n' "$tmp/private-denylist" >"$tmp/brain-denylists"
  export AGENT_KIT_BRAIN_DENYLISTS="$tmp/brain-denylists"
  git -C "$repo" init -q -b main
  git -C "$repo" config user.email t@example.com; git -C "$repo" config user.name t
}
skill() {   # skill name share-value
  mkdir -p "$repo/kit/skills/$1"
  printf -- '---\nname: %s\ndescription: test\nmetadata:\n  origin: own\n  licence: MIT\n  share: %s\n---\nBody.\n' "$1" "$2" >"$repo/kit/skills/$1/SKILL.md"
}
# nojq_bin DIR: fill DIR with symlinks to the tools the gate scripts call (git, shells, text tools), and never jq.
# Run a script with PATH="$DIR" to test its missing-jq exit. A short list, so this takes milliseconds; the old way,
# linking every executable on PATH, took 10 s or more. Add a tool here when a script starts calling one.
nojq_bin() {
  local dir="$1" t p
  mkdir -p "$dir"
  for t in git sh bash env dirname basename sed awk grep head tail cat tr wc cut sort uniq mktemp mkdir rm ls readlink cp mv uname expr; do
    p="$(command -v "$t" 2>/dev/null)" || continue
    case "$p" in /*) ln -sf "$p" "$dir/$t" ;; esac
  done
}

# install_fake_gh BINDIR: write a fake `gh` to BINDIR/gh. Put BINDIR first on PATH; set FAKE_GH_DIR to a folder the fake may fill.
# Each call is one line in $FAKE_GH_DIR/calls, the arguments joined by (and ending with) 0x1f. $FAKE_GH_DIR/gh-repo gets one line
# per call: the GH_REPO gh was started with. FAKE_GH_FAIL=1 makes every call fail. A body sent with `--body-file -` (or a file)
# is saved to $FAKE_GH_DIR/stdin. Canned answers come from $FAKE_GH_DIR/*.json (issue-view[-N], issue-list[-LABEL], pr-list);
# `--jq EXPR` is applied. `pr view` answers with the first listed request; `pr merge` fails like gh does when none is listed.
# State, for the commands that create things:
#   labels      $FAKE_GH_DIR/labels, one name per line, is the repository's label set. Absent: the sixteen labels of the tracker
#               adapter. An empty file: a repository where `setup-labels` never ran. `label create` adds to it (it is created
#               full first), `label list` prints it, `issue create --label X` fails when X is not in it, creating nothing.
#   issues      `issue create` records issue 99 in $FAKE_GH_DIR/issue-99.json (title, body, state, url, labels) and a line in
#               $FAKE_GH_DIR/created, and prints its URL. `issue view 99` answers from that file, `issue edit 99 --add-label X
#               --remove-label Y` changes its labels.
#   repos       `repo create [OWNER/]NAME --private|--public|--internal [--source DIR] [--remote R] [--push]` fails without a name
#               or a visibility (gh would prompt). It makes a bare repository $FAKE_GH_DIR/remotes/OWNER/NAME.git (OWNER is
#               `fakeuser`, the signed-in account, when the argument has none), appends `OWNER/NAME VISIBILITY` to
#               $FAKE_GH_DIR/repos-created, prints its file:// URL, and with --source adds that URL as remote R (default
#               origin) in DIR, as gh does. It never pushes: a bare repository with refs means someone pushed.
#   `api user` answers {"login":"fakeuser"}.
install_fake_gh() {
  mkdir -p "$1"
  cat >"$1/gh" <<'FAKE_GH_EOF'
#!/usr/bin/env bash
d="$FAKE_GH_DIR"
{ printf '%s\037' "$@"; printf '\n'; } >>"$d/calls"
[ -z "${FAKE_GH_ALL:-}" ] || { printf '%s\037' "$@"; printf '\n'; } >>"$FAKE_GH_ALL"   # every call of the suite, for real_gh_check
printf '%s\n' "${GH_REPO:-}" >>"$d/gh-repo"   # one line per call: the GH_REPO gh was started with
[ -z "${FAKE_GH_FAIL:-}" ] || { echo "gh: boom" >&2; exit 1; }
args=("$@"); expr=""; force=""
for ((i = 0; i < ${#args[@]}; i++)); do
  case "${args[i]}" in
    --body-file) f="${args[i+1]:-}"; if [ "$f" = - ]; then cat >"$d/stdin"; else cp "$f" "$d/stdin"; fi ;;
    --jq|-q) expr="${args[i+1]:-}" ;;
    --force|-f) force=1 ;;
  esac
done
answer() { if [ -n "$expr" ]; then jq -r "$expr" <"$1"; else cat "$1"; fi; }
empty() { [ "$(jq 'length' <"$d/pr-list.json")" = 0 ]; }
labels_now() {
  if [ -f "$d/labels" ]; then cat "$d/labels"; else
    printf '%s\n' size:XS size:S size:M size:L size:XL status:backlog status:to-do status:planning status:in-progress status:review \
      status:dev-testing status:ready-for-release status:done severity:bug severity:critical slice
  fi
}
case "${1:-}-${2:-}" in
  issue-view) f="$d/issue-${3:-}.json"; [ -f "$f" ] || f="$d/issue-view-${3:-}.json"; [ -f "$f" ] || f="$d/issue-view.json"; answer "$f" ;;
  issue-list)
    lab=""; for ((i = 0; i < ${#args[@]}; i++)); do [ "${args[i]}" = --label ] && lab="${args[i+1]:-}"; done
    f="$d/issue-list-$lab.json"; [ -f "$f" ] || f="$d/issue-list.json"; answer "$f" ;;
  issue-create)
    labs=(); title=""
    for ((i = 0; i < ${#args[@]}; i++)); do
      case "${args[i]}" in --label|-l) labs+=("${args[i+1]:-}") ;; --title|-t) title="${args[i+1]:-}" ;; esac
    done
    for l in ${labs[@]+"${labs[@]}"}; do
      labels_now | grep -qxF -- "$l" || { echo "could not add label: '$l' not found" >&2; exit 1; }
    done
    body=""; [ -f "$d/stdin" ] && body="$(cat "$d/stdin")"
    jq -n --arg title "$title" --arg body "$body" '{number: 99, title: $title, body: $body, state: "OPEN", url: "https://github.com/o/r/issues/99",
      labels: ($ARGS.positional | map({name: .}))}' --args ${labs[@]+"${labs[@]}"} >"$d/issue-99.json"
    echo 99 >>"$d/created"
    echo "https://github.com/o/r/issues/99" ;;
  issue-edit)
    f="$d/issue-${3:-}.json"
    if [ -f "$f" ]; then
      for ((i = 0; i < ${#args[@]}; i++)); do
        case "${args[i]}" in
          --add-label) jq --arg l "${args[i+1]:-}" '.labels += [{name: $l}]' "$f" >"$f.tmp" && mv "$f.tmp" "$f" ;;
          --remove-label) jq --arg l "${args[i+1]:-}" '.labels |= map(select(.name != $l))' "$f" >"$f.tmp" && mv "$f.tmp" "$f" ;;
        esac
      done
    fi ;;
  label-create)
    if [ -n "${FAKE_GH_LABELS_EXIST:-}" ] && [ -z "$force" ]; then echo "label already exists" >&2; exit 1; fi
    [ -f "$d/labels" ] || labels_now >"$d/labels"
    labels_now | grep -qxF -- "${3:-}" || echo "${3:-}" >>"$d/labels" ;;
  label-list)
    if [ -n "$expr" ]; then labels_now | jq -R . | jq -s 'map({name: .})' | jq -r "$expr"; else labels_now; fi ;;
  api-user) echo '{"login":"fakeuser"}' >"$d/api-user.json"; answer "$d/api-user.json" ;;
  repo-create)
    spec=""; vis=""; srcdir=""; remote=""
    for ((i = TESTLIB_ARGS_MIN; i < ${#args[@]}; i++)); do
      a="${args[i]}"
      case "$a" in
        --private|--public|--internal) vis="${a#--}" ;;
        --source=*) srcdir="${a#*=}" ;;
        --source) srcdir="${args[i+1]:-}"; i=$((i + 1)) ;;
        --remote=*) remote="${a#*=}" ;;
        --remote) remote="${args[i+1]:-}"; i=$((i + 1)) ;;
        --description|-d|--homepage|-h|--team|-t|--template|-p|--license|-l|--gitignore|-g) i=$((i + 1)) ;;
        -*) ;;
        *) spec="$a" ;;
      esac
    done
    [ -n "$spec" ] || { echo "gh: a repository name is required" >&2; exit 1; }
    [ -n "$vis" ] || { echo "gh: specify --public, --private or --internal" >&2; exit 1; }
    case "$spec" in */*) owner="${spec%%/*}"; name="${spec#*/}" ;; *) owner=fakeuser; name="$spec" ;; esac
    bare="$d/remotes/$owner/$name.git"; mkdir -p "$bare"; git init -q --bare "$bare"
    echo "$owner/$name $vis" >>"$d/repos-created"
    if [ -n "$srcdir" ]; then git -C "$srcdir" remote add "${remote:-origin}" "file://$bare" || exit 1; fi
    echo "file://$bare" ;;
  pr-list)   answer "$d/pr-list.json" ;;
  pr-view)   if empty; then echo "no pull requests found" >&2; exit 1; fi; jq '.[0]' <"$d/pr-list.json" >"$d/one.json"; answer "$d/one.json" ;;
  pr-create) echo "https://github.com/o/r/pull/5" ;;
  pr-merge)  if empty; then echo "no pull requests found" >&2; exit 1; fi ;;
esac
exit 0
FAKE_GH_EOF
  chmod +x "$1/gh"
}

# real_gh_check FILE: check every call the fake gh recorded in FILE (one call per line, arguments joined by 0x1f, as
# FAKE_GH_ALL writes them) against the real gh: the subcommand exists, each flag is in `gh GROUP VERB --help`, and each
# --json field is one gh accepts. A fake takes any argument, so without this a wrong flag or field passes every test.
# Offline: gh validates flags and --json fields before any request, a dummy token and a dead proxy keep anything from
# leaving, and GH_CONFIG_DIR keeps the real account out of reach. A missing gh is a failure.
real_gh_check() {
  [ "${BASH_VERSINFO[0]}" -ge "$TESTLIB_BASH_MIN_MAJOR" ] || { echo "  real gh check: needs bash $TESTLIB_BASH_MIN_MAJOR or later (associative arrays), got $BASH_VERSION"; fails=$((fails+1)); return; }
  local file="$1" line g v key help usage tok name next i fields f flagre bad=0
  command -v gh >/dev/null 2>&1 || { echo "  real gh check: needs gh on PATH"; fails=$((fails+1)); return; }
  [ -s "$file" ] || { echo "  real gh check: no gh calls were recorded in $file"; fails=$((fails+1)); return; }
  local cfg; cfg="$(mktemp -d)"
  rgh() { GH_CONFIG_DIR="$cfg" GH_TOKEN=dummy-token GH_HOST=github.com HTTPS_PROXY="http://127.0.0.1:$TESTLIB_DEAD_PORT" HTTP_PROXY="http://127.0.0.1:$TESTLIB_DEAD_PORT" \
          NO_PROXY='' GH_PROMPT_DISABLED=1 command gh "$@" 2>&1 </dev/null; }
  declare -A helps=() jsonf=() seen=()
  flagre='^[[:space:]]+(-([a-zA-Z]), )?--([a-z0-9-]+)(\[=[^]]*\])?( ([a-zA-Z]+))?[[:space:]]{'"$TESTLIB_FLAG_GAP_MIN"',}'
  while IFS= read -r line; do
    [ -n "${seen[$line]:-}" ] && continue; seen[$line]=1
    local -a gh_args=(); IFS=$TESTLIB_ARG_SEP read -r -a gh_args <<<"$line"
    [ "${#gh_args[@]}" -ge "$TESTLIB_ARGS_MIN" ] || continue
    g="${gh_args[0]}"; v="${gh_args[1]}"; key="$g $v"
    [ "$g" = api ] && continue   # `gh api` takes an endpoint, not flags to check here
    if [ -z "${helps[$key]+x}" ]; then
      help="$(rgh "$g" "$v" --help)"
      usage="$(awk 'f { print; exit } /^USAGE/ { f = 1 }' <<<"$help")"
      case "$usage" in *"gh $g $v"*) ;; *) echo "  real gh: 'gh $key' is not a gh command"; bad=1; helps[$key]=""; continue ;; esac
      helps[$key]="$(while IFS= read -r h; do
        [[ "$h" =~ $flagre ]] && printf '%s %s %s\n' "${BASH_REMATCH[TESTLIB_RE_LONG]}" "${BASH_REMATCH[TESTLIB_RE_SHORT]:--}" "${BASH_REMATCH[TESTLIB_RE_VALUE]:+value}"
      done <<<"$help")"
    fi
    help="${helps[$key]}"; [ -n "$help" ] || continue
    for ((i = TESTLIB_ARGS_MIN; i < ${#gh_args[@]}; i++)); do
      tok="${gh_args[$i]}"; next=""
      [ "$tok" = -- ] && break
      case "$tok" in
        --*) name="${tok#--}"; name="${name%%=*}"
             if ! grep -qE "^$name " <<<"$help"; then echo "  real gh: 'gh $key' has no flag --$name"; bad=1; continue; fi
             if grep -qE "^$name .* value$" <<<"$help"; then
               if [[ "$tok" == *=* ]]; then next="${tok#*=}"; else i=$((i+1)); next="${gh_args[$i]:-}"; fi
             fi ;;
        -?)  name="${tok#-}"
             if ! grep -qE "^[a-z0-9-]+ $name( |$)" <<<"$help"; then echo "  real gh: 'gh $key' has no flag -$name"; bad=1; continue; fi
             if grep -qE "^[a-z0-9-]+ $name value$" <<<"$help"; then i=$((i+1)); next="${gh_args[$i]:-}"; fi
             name="$(grep -E "^[a-z0-9-]+ $name( |$)" <<<"$help" | cut -d' ' -f1)" ;;
        *) continue ;;
      esac
      [ "$name" = json ] || continue
      if [ -z "${jsonf[$key]+x}" ]; then
        fields="$(rgh "$g" "$v" --json zz-no-such-field)"
        case "$fields" in *"Available fields"*) ;; *) fields="$(rgh "$g" "$v" 1 --json zz-no-such-field)" ;; esac
        jsonf[$key]="$(sed -n '/^Available fields:/,$p' <<<"$fields" | sed '1d;s/^[[:space:]]*//')"
      fi
      [ -n "${jsonf[$key]}" ] || { echo "  real gh: could not read the --json fields of 'gh $key'"; bad=1; continue; }
      IFS=, read -r -a fl <<<"$next"
      for f in "${fl[@]}"; do grep -qxF -- "$f" <<<"${jsonf[$key]}" || { echo "  real gh: 'gh $key' has no --json field '$f'"; bad=1; }; done
    done
  done <"$file"
  rm -rf "$cfg"
  [ "$bad" -eq 0 ] || fails=$((fails+1))
}

# --- a terminal for the list picker -----------------------------------------------------------------------------------
readonly PICK_WAIT_TENTHS=300 KEY_PAUSE=0.5 PICK_ENDED=PICK-EXIT=
PICK_END_TENTHS=$PICK_WAIT_TENTHS   # a suite raises it when the command has a lot to do after its last key

# script(1) gives the command a terminal. The two flavours take different arguments.
pty() {   # pty SCRIPT-FILE
  if script --version 2>/dev/null | grep -q util-linux; then script -qec "bash '$1'" /dev/null
  else script -q /dev/null bash "$1"; fi
}
has_pty() {
  command -v script >/dev/null 2>&1 || return 1
  printf 'if { : </dev/tty; } 2>/dev/null; then echo PTY-OK; fi\n' >"$tmp/probe.sh"
  pty "$tmp/probe.sh" </dev/null 2>/dev/null | grep -q PTY-OK
}
# pick_open COMMAND...: starts it on a terminal, in $tmp/proj. Then pick_wait, pick_keys and pick_close.
pick_open() {
  { printf 'cd %q\n' "$tmp/proj"; printf '%q ' "$@"; printf '\necho %s$?\n' "$PICK_ENDED"; } >"$tmp/pick.sh"
  rm -f "$tmp/keys"; mkfifo "$tmp/keys"; : >"$tmp/pick.out"
  pty "$tmp/pick.sh" <"$tmp/keys" >"$tmp/pick.out" 2>&1 &
  pick_pid=$!
  exec 3>"$tmp/keys"
}
# pick_wait TEXT: until TEXT shows, or the command has ended.
pick_wait() {
  local i
  for ((i = 0; i < PICK_WAIT_TENTHS; i++)); do
    ! grep -q -e "$1" -e "$PICK_ENDED" "$tmp/pick.out" || break
    sleep 0.1
  done
  sleep "$KEY_PAUSE"   # the list is drawn before the terminal is in key mode on a slow machine
}
# Nothing is sent to a command that has ended: the closed pipe would kill the suite.
pick_keys() { grep -q "$PICK_ENDED" "$tmp/pick.out" || printf '%b' "$1" >&3 2>/dev/null; }
# Sets picked to everything the terminal showed.
pick_close() {
  local i
  for ((i = 0; i < PICK_END_TENTHS; i++)); do
    ! grep -q "$PICK_ENDED" "$tmp/pick.out" || break
    sleep 0.1
  done
  grep -q "$PICK_ENDED" "$tmp/pick.out" || { fail "the command on the terminal did not end"; kill "$pick_pid" 2>/dev/null; }
  exec 3>&-
  wait "$pick_pid" 2>/dev/null
  # shellcheck disable=SC2034  # the suites read it
  picked="$(tr -d '\r' <"$tmp/pick.out")"
}
# pick_with WAIT-TEXT KEYS ARGS...: starts agent-kit from $source_dir, sends KEYS once WAIT-TEXT shows. Sets picked.
pick_with() {
  local wait_for="$1" keys="$2"; shift 2
  pick_open bash "${source_dir:?}/agent-kit" "$@"
  pick_wait "$wait_for"
  pick_keys "$keys"
  pick_close
}
