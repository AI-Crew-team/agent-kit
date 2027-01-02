# shellcheck shell=bash
# Sourced: the suites read these names and set tmp and src; run_err keeps stderr alone on purpose.
# shellcheck disable=SC2034,SC2154,SC2069
# Fixtures for the branch cleanup suites: throwaway repositories, a stub code-host driver that answers `branch NAME` from
# files, and the baseline file. Sourced after lib.sh; needs $tmp. Repositories, branches and links are made up.
readonly T_OLD=1700000000      # before every controlled baseline
readonly T_BASE=1700000500     # the controlled baseline
readonly T_NEW=1700001000      # after the controlled baseline
readonly ISO_OLD=2023-11-14T22:13:20Z   # T_OLD
readonly ISO_NEW=2023-11-14T22:30:00Z   # T_NEW
readonly ISO_BASE=2023-11-14T22:21:40Z  # T_BASE
readonly ISO_FUTURE=2100-01-01T00:00:00Z   # after any first run
readonly NO_TIME=unknown               # a merge time the kit cannot read
readonly BASELINE_ANCIENT=1    # every merge a fixture makes is after it
readonly SHORT=7
readonly FUTURE_SECONDS=100
readonly HOST_FAILED=1 HOST_NO_COMMAND=2 HOST_NONE=3
# The words the interface fixes.
readonly SAY_DEL="deleted branch" SAY_DEL_REMOTE="deleted remote branch" SAY_WOULD="would delete branch"
readonly SAY_WOULD_REMOTE="would delete remote branch" SAY_WOULD_ANY="would delete" SAY_KEPT="kept branch"
readonly SAY_OLD="merged before this repository's first cleanup" SETTING_KEY=remove_merged_branches
readonly OPT_BRANCHES=--branches OPT_OLD=--old-branches OPT_JUST=--just-landed
readonly SAY_UNPROVEN="only git shows it merged" SAY_UNNAMED="no --just-landed names it" SAY_ALIAS="it is an alias"
readonly SAY_BACK="to bring it back:" SAY_BROUGHT_BACK="brought back" SAY_LOG="the deletion log cannot be read or written"
readonly SET_NONE='{"remove_merged_branches": "none"}' SET_ALL='{"remove_merged_branches": "all"}'
readonly SET_WORKTREES_NONE='{"remove_finished_worktrees": "none"}'

export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
export HOME="$tmp/home"; mkdir -p "$HOME/.config/agent-kit"
export AGENT_KIT_HELD="$tmp/held"
unset AGENT_KIT_SETTINGS AGENT_KIT_PROJECT
settings="$HOME/.config/agent-kit/settings.json"
sw="$src/kit/bin/landing/sweep"

repo=""
g() { git -C "$repo" "$@"; }
run() { ( cd "${DIR:-$repo}" && "$sw" "$@" 2>&1 ); }
run_err() { ( cd "${DIR:-$repo}" && "$sw" "$@" 2>&1 >/dev/null ); }
same() { [ "$2" = "$3" ] || { echo "  $1: want [$2], got [$3]"; fails=$((fails+1)); }; }
absent() { [ ! -e "$2" ] || { echo "  $1: $2 is still there"; fails=$((fails+1)); }; }
exists() { [ -e "$2" ] || { echo "  $1: $2 is gone"; fails=$((fails+1)); }; }
has_branch() { g show-ref --verify --quiet "refs/heads/$1"; }
branch_kept() { has_branch "$1" || { echo "  $2: branch $1 is gone"; fails=$((fails+1)); }; }
branch_gone() { ! has_branch "$1" || { echo "  $2: branch $1 is still there"; fails=$((fails+1)); }; }
sha_of() { g rev-parse "refs/heads/$1"; }
wt() { echo "$repo.worktrees/$1"; }
state_dir() { echo "$repo/.git/agent-kit"; }
log_file() { echo "$(state_dir)/deleted-branches.tsv"; }
since_file() { echo "$(state_dir)/branch-cleanup.since"; }
baseline() { mkdir -p "$(state_dir)"; echo "$1" >"$(since_file)"; }
snapshot_refs() { g for-each-ref --format='%(refname) %(objectname)'; }
remote_sha() { git -C "$bare" rev-parse --verify --quiet "refs/heads/$1" 2>/dev/null; }
at() { local t="$1"; shift; GIT_AUTHOR_DATE="$t +0000" GIT_COMMITTER_DATE="$t +0000" "$@"; }

# mkrepo NAME [ADAPTER-JSON]: main folder on develop, the dev branch; prod is main. The default adapter has no code host
# driver, so the plain-git driver (no origin) is used and git proof alone decides.
readonly ADAPTER_PLAIN='{"environments": {"dev": {"branch": "develop"}, "prod": {"branch": "main"}}}'
mkrepo() {
  repo="$tmp/$1"; git init -q -b main "$repo"
  g config user.email t@example.com; g config user.name t; g config commit.gpgsign false
  echo base >"$repo/base.txt"; echo private/ >"$repo/.gitignore"
  printf '%s\n' "${2:-$ADAPTER_PLAIN}" >"$repo/agent-kit.json"
  g add -A; at "$T_OLD" g commit -q -m C0; g branch develop; g checkout -q develop
}
# work NAME [WHEN]: a branch NAME from develop with one commit of its own, and no worktree left.
work() {
  local scratch="$tmp/scratch" f="${1//\//_}"
  g worktree add -q -b "$1" "$scratch" develop
  echo "$1" >"$scratch/$f.txt"; git -C "$scratch" add -A
  at "${2:-$T_NEW}" git -C "$scratch" commit -q -m "work on $1"
  g worktree remove "$scratch"
}
# merge NAME [WHEN]: a merge commit on develop, as a host writes it (no Refs trailer).
merge() { at "${2:-$T_NEW}" g merge -q --no-ff -m "Merge branch '$1'" "$1"; }
merged() { work "$1"; merge "$1"; }
# squash NAME [WHEN] [REFS]: the branch lands as one commit on develop.
squash() {
  g merge -q --squash "$1" >/dev/null
  if [ -n "${3:-}" ]; then at "${2:-$T_NEW}" g commit -q -m "feat: $1" -m "Refs: $3"
  else at "${2:-$T_NEW}" g commit -q -m "feat: $1"; fi
}
# again NAME: one more commit on an existing branch.
again() {
  local scratch="$tmp/scratch"
  g worktree add -q "$scratch" "$1"; echo more >>"$scratch/more.txt"; git -C "$scratch" add -A
  at "${2:-$T_NEW}" git -C "$scratch" commit -q -m "more on $1"; g worktree remove "$scratch"
}
with_origin() {   # sets bare, whose default branch is main; pushes main, develop and every given branch
  bare="$repo.git"; git init -q --bare -b main "$bare"; g remote add origin "$bare"
  g push -q origin main develop "$@"
}

# The stub code host. $HOST_DIR/<branch, / as %>.json is the answer to `branch NAME`; without a file the branch is not
# protected, has no open request and no merged one. $HOST_DIR/info, when there, is the whole answer to `info`. $HOST_DIR/mode: exit code `branch` ends with, or "garbage".
# $HOST_DIR/hook, when executable, runs before the answer of `branch` (with the name) and of `guards` (with ""). $HOST_DIR/default is the default branch.
# `merged BASE SINCE` lists every merged request into BASE from those files, whatever SINCE. $HOST_DIR/merged-mode (else
# mode) is its exit code, "garbage", or "cut": half of the answer, then exit 0.
# `guards` is a command a driver may lack: without $HOST_DIR/guards it ends with 3. With it, the file's word is `ok` (the
# open and protected branches of the answer files), `garbage`, or an exit code.
readonly ADAPTER_HOST='{"environments": {"dev": {"branch": "develop"}, "prod": {"branch": "main"}}, "code_host": {"driver": "bash \"$HOST_STUB\""}}'
export HOST_STUB="$tmp/host.sh"
cat >"$HOST_STUB" <<'STUB'
#!/usr/bin/env bash
cmd="${1:-}"; name="${2:-}"
echo "$*" >>"$HOST_DIR/calls"
case "$cmd" in
  info) if [ -f "$HOST_DIR/info" ]; then cat "$HOST_DIR/info"
    else jq -nc --arg d "$(cat "$HOST_DIR/default" 2>/dev/null || echo main)" '{driver: "stub", change_requests: true, viewer: "me", default_branch: $d, merge_methods: ["merge"], closes: null}'; fi ;;
  branch)
    [ ! -x "$HOST_DIR/hook" ] || "$HOST_DIR/hook" "$name" >/dev/null 2>&1
    mode="$(cat "$HOST_DIR/mode" 2>/dev/null)"
    case "$mode" in
      garbage) echo 'not json {'; exit 0 ;;
      ?*) echo "stub host: cannot answer" >&2; exit "$mode" ;;
    esac
    f="$HOST_DIR/${name//\//%}.json"
    if [ -f "$f" ]; then cat "$f"; else echo '{"protected":false,"open":false,"merged":[]}'; fi ;;
  merged)
    mode="$(cat "$HOST_DIR/merged-mode" 2>/dev/null || cat "$HOST_DIR/mode" 2>/dev/null)"
    case "$mode" in
      garbage) echo 'not json {'; exit 0 ;;
      cut|'') ;;
      *) echo "stub host: cannot answer" >&2; exit "$mode" ;;
    esac
    out="$(for f in "$HOST_DIR"/*.json; do
      [ -e "$f" ] || continue
      n="${f##*/}"; n="$(tr '%' '/' <<<"${n%.json}")"
      jq -c --arg b "$name" --arg n "$n" '.merged[] | select(.base == $b) | {branch: $n, head, merged_at, url}' "$f"
    done | jq -cs '{merged: .}')"
    if [ "$mode" = cut ]; then printf '%s' "${out:0:${#out}/2}"; else printf '%s\n' "$out"; fi ;;
  guards)
    [ ! -x "$HOST_DIR/hook" ] || "$HOST_DIR/hook" "" >/dev/null 2>&1
    mode="$(cat "$HOST_DIR/guards" 2>/dev/null)"
    case "$mode" in
      ok) ;;
      garbage) echo '{"open": "none"}'; exit 0 ;;
      ?*) echo "stub host: cannot answer" >&2; exit "$mode" ;;
      *) exit 3 ;;
    esac
    for f in "$HOST_DIR"/*.json; do
      [ -e "$f" ] || continue
      n="${f##*/}"; n="$(tr '%' '/' <<<"${n%.json}")"
      jq -c --arg n "$n" '{n: $n, open, protected}' "$f"
    done | jq -cs '{open: [.[] | select(.open) | .n], protected: [.[] | select(.protected) | .n]}' ;;
  *) exit 3 ;;
esac
STUB
# jq 1.6 ends with 0 under -e when the input holds nothing; newer ones end with 4. old_jq writes a stand-in for it into
# $tmp/jq16, to put first on PATH.
old_jq() {
  export REAL_JQ; REAL_JQ="$(command -v jq)"; mkdir -p "$tmp/jq16"
  cat >"$tmp/jq16/jq" <<'SHIM'
#!/usr/bin/env bash
status=0 other=0
for a in "$@"; do
  case "$a" in
    --exit-status) status=1 ;;
    --slurp|--null-input) other=1 ;;
    --*) ;;
    -*) [[ $a != -*e* ]] || status=1; [[ $a != -*[ns]* ]] || other=1 ;;
  esac
done
[ "$status" -eq 1 ] && [ "$other" -eq 0 ] || exec "$REAL_JQ" "$@"
input="$(cat)"
[ -n "${input//[[:space:]]/}" ] || exit 0
exec "$REAL_JQ" "$@" <<<"$input"
SHIM
  chmod +x "$tmp/jq16/jq"
}
hosted() {   # hosted NAME [ADAPTER-JSON]: mkrepo with the stub host; sets HOST_DIR
  export HOST_DIR="$tmp/$1.host"; mkdir -p "$HOST_DIR"; : >"$HOST_DIR/calls"
  mkrepo "$1" "${2:-$ADAPTER_HOST}"
}
# answer NAME PROTECTED OPEN [HEAD BASE MERGED_AT]
answer() {
  local m='[]'
  [ -z "${4:-}" ] || m="$(jq -nc --arg h "$4" --arg b "${5:-develop}" --arg t "${6:-$ISO_NEW}" '[{head: $h, base: $b, merged_at: $t, url: "https://host.example/cr/1"}]')"
  jq -nc --argjson p "$2" --argjson o "$3" --argjson m "$m" '{protected: $p, open: $o, merged: $m}' >"$HOST_DIR/${1//\//%}.json"
}
host_says_merged() { answer "$1" false false "${2:-$(sha_of "$1")}" "${3:-develop}" "${4:-$ISO_NEW}"; }
