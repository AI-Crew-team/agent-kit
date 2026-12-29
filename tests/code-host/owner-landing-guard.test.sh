#!/usr/bin/env bash
# A merge is the owner's step. A session under Codex (CODEX_THREAD_ID or CODEX_SANDBOX non-empty), under Grok (GROK_AGENT=1 or
# GROK_SESSION_ID non-empty) or inside the autoloop
# (AGENT_KIT_LOOP=1) gets `owner must land` and exit 1 from every way into a merge, before any host is reached:
#   - the front door, `kit/bin/host/code-host merge`, in both forms (--record with a ready proof, --outside-workflow), and a bare `merge`;
#   - the built-in drivers called directly (kit/bin/host/code-host-github, -gitlab, -git), where the front door's gate is skipped;
#   - the shipped templates (code-hosts/git.sh, github.sh, gitlab.sh, template.sh, driver-template.sh), which are a project's own
#     drivers and release-merge commands.
# Only `merge` is refused: every other command keeps working. "Never reached" is proved by a fake `gh` and `glab` on PATH, a
# project driver and a bare origin, each logging every call. Hosts, links and heads are made up.
# (catch-up, auto-land and land.sh are in tests/delivery/owner-landing-guard.test.sh.)
source "$(dirname "$0")/../lib/lib.sh"
readonly EXIT_REFUSED=1
readonly EXIT_USAGE=2
readonly EXIT_NONE=3
readonly EXIT_DONE=0
readonly REFUSAL="owner must land"
readonly PR=5
readonly ARGS_AFTER_DRIVER=2   # direct GUARD DRIVER: the arguments of the driver follow the first two
GUARDS=("CODEX_THREAD_ID=thread-123" "CODEX_SANDBOX=seatbelt" "AGENT_KIT_LOOP=1" "CODEX_THREAD_ID=thread-123 CODEX_SANDBOX=seatbelt AGENT_KIT_LOOP=1" "GROK_AGENT=1" "GROK_SESSION_ID=session-123")
OPEN=("CODEX_THREAD_ID=" "CODEX_SANDBOX=" "AGENT_KIT_LOOP=0" "AGENT_KIT_LOOP=" "AGENT_KIT_LOOP=true" "GROK_AGENT=" "GROK_AGENT=reviewer" "GROK_SESSION_ID=")
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
unset AGENT_KIT_PROJECT CLAUDE_CONFIG_DIR AGENT_KIT_CATCH_UP GH_REPO
ch="$src/kit/bin/host/code-host"
drv_github="$src/kit/bin/host/code-host-github"; drv_gitlab="$src/kit/bin/host/code-host-gitlab"; drv_git="$src/kit/bin/host/code-host-git"
tpl="$src/kit/templates/project/code-hosts"
eq() { [ "$2" = "$3" ] || { echo "  $1: expected '$2', got '$3'"; fails=$((fails+1)); }; }
bad() { echo "  $*"; fails=$((fails+1)); }
for v in CODEX_THREAD_ID CODEX_SANDBOX GROK_AGENT GROK_SESSION_ID AGENT_KIT_LOOP; do
  [ -z "${!v+x}" ] || bad "tests/lib/lib.sh left $v set ('${!v}'): a suite run from Codex or from the loop could not land in its fixtures"
done
refused() { eq "$1: exit" "$EXIT_REFUSED" "$2"; contains "$1: says the owner must land" "$REFUSAL" "$3"; }
not_refused() { lacks "$1" "$REFUSAL" "$2"; }

# The hosts' command line tools: each call is one line in $tmp/tool-calls, and it fails (a merge that got this far did not succeed).
bindir="$tmp/bin"; mkdir -p "$bindir"
for t in gh glab; do
  printf '#!/bin/sh\necho "%s $*" >>"%s/tool-calls"\necho "fake %s: no host here" >&2\nexit 1\n' "$t" "$tmp" "$t" >"$bindir/$t"; chmod +x "$bindir/$t"
done
export PATH="$bindir:$PATH"
no_calls() { [ ! -s "$tmp/tool-calls" ] || bad "$1: gh or glab was called: $(tr '\n' '|' <"$tmp/tool-calls")"; }

# A project with a bare origin, a feature branch and a driver of its own (so no host is faked behind the front door).
bare="$tmp/origin.git"; git init -q --bare -b main "$bare"
R="$tmp/proj"; git init -q -b main "$R"; git -C "$R" config user.email t@example.com; git -C "$R" config user.name t
git -C "$R" config commit.gpgsign false; git -C "$R" remote add origin "$bare"
git -C "$R" commit -q --allow-empty -m base; git -C "$R" push -q origin main
git -C "$R" switch -q -c fast/p; git -C "$R" commit -q --allow-empty -m change
mkdir -p "$R/scripts"
cat >"$R/scripts/drv.sh" <<EOF
#!/bin/sh
echo "\$*" >>"$tmp/driver.log"
case "\$1" in
  snapshot) printf '{"head":"%s","base":"main","branch":"fast/p"}\\n' "\$(git rev-parse HEAD)" ;;
  merge) echo "merged m9" ;;
  info) echo '{"driver":"own"}' ;;
esac
EOF
printf '{"code_host": {"driver": "sh scripts/drv.sh"}}\n' >"$R/agent-kit.json"
git -C "$R" add -A; git -C "$R" commit -q -m driver
HEAD_SHA="$(git -C "$R" rev-parse HEAD)"
ORIGIN_REFS="$(git --git-dir="$bare" for-each-ref --format='%(refname) %(objectname)')"
# A request that is ready, with no word from the owner: a playtest.md that says ready, and the item's plan beside it.
RECORD="$tmp/proof/playtest.md"; mkdir -p "$tmp/proof"
printf 'Title: t\n\n## Done when\n1. The line.\n   Proof: late | desktop only | the entry shows\n' >"$tmp/proof/item.md"
printf '# Playtest\n\n## Proof\n- 1 | late | release | the release tester\nOpen findings: none\n\nHead: %s\nVerdict: ready\n' "$HEAD_SHA" >"$RECORD"

# --- the front door ---------------------------------------------------------------------------------------------------------------
door() { local g="$1"; shift; : >"$tmp/driver.log"; out="$(cd "$R" && env $g "$ch" "$@" 2>&1)"; rc=$?; }   # door "ENV=1" ARGS...
driver_silent() { eq "$1: the driver was never called" "" "$(cat "$tmp/driver.log")"; }
for guard in "${GUARDS[@]}"; do
  door "$guard" merge "$PR" --method merge --outside-workflow --expected-head "$HEAD_SHA"
  refused "front door [$guard] --outside-workflow" "$rc" "$out"; driver_silent "front door [$guard] --outside-workflow"
  door "$guard" merge "$PR" --method merge --message "Refs: #1" --record "$RECORD"
  refused "front door [$guard] --record (ready, no owner approval)" "$rc" "$out"; driver_silent "front door [$guard] --record"
  [ -f "$RECORD" ] || bad "front door [$guard] --record: the proof record was removed by a refused merge"
  door "$guard" merge "$PR" --method squash --outside-workflow --record "$RECORD"
  refused "front door [$guard] both forms" "$rc" "$out"; driver_silent "front door [$guard] both forms"
  door "$guard" merge; refused "front door [$guard] a bare merge" "$rc" "$out"; driver_silent "front door [$guard] a bare merge"
  # every other command goes through
  door "$guard" snapshot "$PR"; eq "front door [$guard] snapshot: exit" "$EXIT_DONE" "$rc"; not_refused "front door [$guard] snapshot" "$out"
  contains "front door [$guard] snapshot: the driver answered" "$HEAD_SHA" "$out"
  door "$guard" info; eq "front door [$guard] info: exit" "$EXIT_DONE" "$rc"; not_refused "front door [$guard] info" "$out"
  door "$guard" driver; eq "front door [$guard] driver: exit" "$EXIT_DONE" "$rc"; contains "front door [$guard] driver" "driver:" "$out"
done
# not a guard: the merge reaches the driver (an empty value, 0, any word but 1; GROK_AGENT also names Grok's default agent)
for open in "${OPEN[@]}"; do
  door "$open" merge "$PR" --method merge --outside-workflow --expected-head "$HEAD_SHA"
  eq "front door [$open] --outside-workflow: exit" "$EXIT_DONE" "$rc"; not_refused "front door [$open]" "$out"
  contains "front door [$open]: merged" "merged m9" "$out"
  contains "front door [$open]: the driver got the merge" "merge $PR --method merge" "$(cat "$tmp/driver.log")"
done
door "PATH=$PATH" merge "$PR" --method merge --outside-workflow --expected-head "$HEAD_SHA"
eq "front door with no guard variable: exit" "$EXIT_DONE" "$rc"; contains "front door with no guard variable: merged" "merged m9" "$out"

# --- the built-in drivers, called directly ----------------------------------------------------------------------------------------
# direct "ENV=1" DRIVER ARGS...: the driver run in the project, with the fake gh and glab on PATH
# A repository whose origin is on a GitHub or GitLab host (never contacted: gh and glab are the fakes) makes each driver reach its tool.
for host in github=git@github.com:o/r.git gitlab=git@gitlab.example.com:g/p.git; do
  H="$tmp/proj-${host%%=*}"; git init -q -b main "$H"; git -C "$H" config user.email t@example.com; git -C "$H" config user.name t
  git -C "$H" remote add origin "${host#*=}"; git -C "$H" commit -q --allow-empty -m base
done
direct() { local g="$1" d="$2" dir="$R"; shift "$ARGS_AFTER_DRIVER"
  case "$d" in *code-host-github|*/github.sh) dir="$tmp/proj-github" ;; *code-host-gitlab|*/gitlab.sh) dir="$tmp/proj-gitlab" ;; esac
  local -a cmd=("$d"); case "$d" in *.sh) cmd=(bash "$d") ;; esac   # a template is run with bash, a kit driver by itself
  rm -f "$tmp/tool-calls"; out="$(cd "$dir" && env $g "${cmd[@]}" "$@" 2>&1)"; rc=$?; }
origin_unmoved() { eq "$1: origin was not pushed to" "$ORIGIN_REFS" "$(git --git-dir="$bare" for-each-ref --format='%(refname) %(objectname)')"; }
for d in "$drv_github" "$drv_gitlab" "$drv_git"; do
  name="${d##*/}"
  for guard in "${GUARDS[@]}"; do
    direct "$guard" "$d" merge "$PR" --method squash --message "Refs: #1" --expected-head "$HEAD_SHA"
    refused "$name [$guard] merge" "$rc" "$out"; no_calls "$name [$guard] merge"; origin_unmoved "$name [$guard] merge"
    direct "$guard" "$d" merge; refused "$name [$guard] a bare merge" "$rc" "$out"; no_calls "$name [$guard] a bare merge"
    direct "$guard" "$d" merge "$PR" --method merge --expected-head "bad"; refused "$name [$guard] merge with a bad head" "$rc" "$out"; no_calls "$name [$guard] bad head"
  done
  # not a guard: the driver goes on (to the fake host, which fails; the git driver has no change requests: exit 3)
  for open in "${OPEN[@]}"; do
    direct "$open" "$d" merge "$PR" --method squash --expected-head "$HEAD_SHA"; not_refused "$name [$open] merge" "$out"
  done
done
# the host tools are reached by a merge that is not guarded, so the "never called" checks above prove something
direct "AGENT_KIT_LOOP=0" "$drv_github" merge "$PR" --method squash --expected-head "$HEAD_SHA"
[ -s "$tmp/tool-calls" ] || bad "code-host-github [AGENT_KIT_LOOP=0] merge: gh was never called, so \"gh was not called\" under the guard proves nothing"
direct "AGENT_KIT_LOOP=0" "$drv_gitlab" merge "$PR" --method squash --expected-head "$HEAD_SHA"
[ -s "$tmp/tool-calls" ] || bad "code-host-gitlab [AGENT_KIT_LOOP=0] merge: glab was never called, so \"glab was not called\" under the guard proves nothing"
direct "AGENT_KIT_LOOP=0" "$drv_git" merge "$PR"; eq "code-host-git [AGENT_KIT_LOOP=0] merge: exit (no change requests)" "$EXIT_NONE" "$rc"
# only merge is guarded: other commands still reach the host, in a guarded session
for guard in "${GUARDS[@]}"; do
  direct "$guard" "$drv_github" label "$PR" add x; not_refused "code-host-github [$guard] label" "$out"
  [ -s "$tmp/tool-calls" ] || bad "code-host-github [$guard] label: gh was not called"
  direct "$guard" "$drv_gitlab" label "$PR" add x; not_refused "code-host-gitlab [$guard] label" "$out"
  [ -s "$tmp/tool-calls" ] || bad "code-host-gitlab [$guard] label: glab was not called"
  direct "$guard" "$drv_git" info; eq "code-host-git [$guard] info: exit" "$EXIT_DONE" "$rc"; contains "code-host-git [$guard] info" '"change_requests":false' "$out"
  direct "$guard" "$drv_git" label "$PR" add x; eq "code-host-git [$guard] label: exit" "$EXIT_NONE" "$rc"; not_refused "code-host-git [$guard] label" "$out"
done

# --- the shipped templates --------------------------------------------------------------------------------------------------------
# Each is run with bash from the project, the way the adapter's code_host.merge runs it.
TEMPLATES=(git.sh github.sh gitlab.sh template.sh driver-template.sh)
args_for() {   # the arguments a merge of this template takes
  case "$1" in
    git.sh) echo "merge --expected-head $HEAD_SHA" ;;
    driver-template.sh) echo "merge $PR --method merge" ;;
    *) echo "merge $PR --expected-head $HEAD_SHA" ;;
  esac
}
for t in "${TEMPLATES[@]}"; do
  f="$tpl/$t"
  [ -f "$f" ] || { bad "$t: $f does not exist"; continue; }
  for guard in "${GUARDS[@]}"; do
    # shellcheck disable=SC2046
    direct "$guard" "$f" $(args_for "$t"); refused "$t [$guard] merge" "$rc" "$out"; no_calls "$t [$guard] merge"; origin_unmoved "$t [$guard] merge"
    direct "$guard" "$f" merge; refused "$t [$guard] a bare merge" "$rc" "$out"; no_calls "$t [$guard] a bare merge"
    # the refusal only looks at `merge`: another command is answered as without the guard
    direct "$guard" "$f" no-such-command; not_refused "$t [$guard] another command" "$out"
    eq "$t [$guard] another command: exit (a usage error)" "$EXIT_USAGE" "$rc"
  done
  for open in "${OPEN[@]}"; do
    # shellcheck disable=SC2046
    direct "$open" "$f" $(args_for "$t"); not_refused "$t [$open] merge" "$out"
  done
  eq "$t: the guard is on merge only (no guard variable, an unknown command is a usage error)" "$EXIT_USAGE" "$(direct "PATH=$PATH" "$f" no-such-command; echo "$rc")"
done
[ "$fails" = 0 ] && echo "owner-landing-guard (code-host): all tests pass"
exit "$fails"
