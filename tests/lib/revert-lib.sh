# shellcheck shell=bash
# shellcheck disable=SC2034  # LANDED, REL, out and rc are read by the suites that source this file
# Fixtures shared by the revert rate suites (outcome, revert, revert-audit, revert-rate, revert-rate-docs scripts). Source it; it is not a test.
# Everything lives under one temp dir. HOME and the outcome log point into it, so no suite reaches the real
# ~/.local/state/agent-kit/outcomes.jsonl. Repos, ids and paths are made up; no network.
# shellcheck source=lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
readonly TESTLIB_REVERT_MATCH_BYTES=300
readonly TESTLIB_REVERT_OUT_BYTES=200
readonly TESTLIB_REVERT_EXIT_USAGE=2
readonly TESTLIB_REVERT_DECIMAL_BASE=10
readonly TESTLIB_REVERT_MONTHS_PER_YEAR=12

tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
export TZ=UTC
unset AGENT_KIT_PROJECT
export AGENT_KIT_OUTCOME_LOG="$tmp/state/deeper/outcomes.jsonl"   # its folder does not exist yet
log="$AGENT_KIT_OUTCOME_LOG"
outcome="$src/kit/bin/outcomes/outcome"
revert="$src/kit/bin/outcomes/revert"
audit="$src/kit/bin/outcomes/revert-audit"
rate="$src/kit/bin/outcomes/revert-rate"

# need SCRIPT: a missing or non-executable script is one failure of its own (every other check then fails too).
need() { [ -x "$1" ] || { echo "  ${1#"$src"/} is missing or not executable"; fails=$((fails+1)); }; }

eq() { [ "$2" = "$3" ] || { echo "  $1: want '$2', got '$3'"; fails=$((fails+1)); }; }   # eq LABEL WANT GOT
matches() { grep -Eq -- "$2" <<<"$3" || { echo "  $1: no match for /$2/ in: $(head -c "$TESTLIB_REVERT_MATCH_BYTES" <<<"$3")"; fails=$((fails+1)); }; }   # matches LABEL ERE TEXT
refused() {   # refused LABEL: the last run stopped on purpose (exit 1 or 2), not by a missing script (127) or a success
  case "$rc" in 1|"$TESTLIB_REVERT_EXIT_USAGE") ;; *) echo "  $1: expected a refusal (exit 1 or $TESTLIB_REVERT_EXIT_USAGE), got $rc: $(head -c "$TESTLIB_REVERT_OUT_BYTES" <<<"$out")"; fails=$((fails+1)) ;; esac
}
run() { local d="$1"; shift; out="$( cd "$d" && "$@" 2>&1 )"; rc=$?; }       # run DIR CMD...: out is stdout and stderr
runo() { local d="$1"; shift; out="$( cd "$d" && "$@" 2>/dev/null )"; rc=$?; }   # stdout only
norm() { tr -s ' \t' ' ' | sed 's/^ //; s/ $//'; }                                # one space between words

# today's month, and the month N months before it, as YYYY-MM
thismonth() { date +%Y-%m; }
monthago() {   # monthago N
  local y m mm; y="$(date +%Y)"; mm="$(date +%m)"; m="$(( ${TESTLIB_REVERT_DECIMAL_BASE}#${mm} ))"
  m=$((m - $1)); while [ "$m" -lt 1 ]; do m=$((m + TESTLIB_REVERT_MONTHS_PER_YEAR)); y=$((y - 1)); done
  printf '%04d-%02d\n' "$y" "$m"
}

# --- repos ---------------------------------------------------------------------------------------------------
# mkrepo DIR [REVERT-CMD]: a repo on develop (dev branch), main (production branch) one commit behind. agent-kit.json is
# committed; private/ is ignored. REVERT-CMD becomes code_host.revert.
mkrepo() {
  local d="$1" cmd="${2:-}"
  git init -q -b main "$d"
  git -C "$d" config user.email t@example.com; git -C "$d" config user.name t; git -C "$d" config commit.gpgsign false
  printf 'private/\n' >"$d/.gitignore"
  jq -n --arg c "$cmd" '{environments: {dev: {branch: "develop"}, prod: {branch: "main"}}} + (if $c == "" then {} else {code_host: {revert: $c}} end)' >"$d/agent-kit.json"
  echo base >"$d/base.txt"; git -C "$d" add -A; git -C "$d" commit -q -m "First commit"
  git -C "$d" checkout -q -b develop
}
# at DATE CMD...: run CMD with author and committer date DATE (YYYY-MM-DD, noon UTC)
at() { local d="$1"; shift; GIT_AUTHOR_DATE="${d}T12:00:00+0000" GIT_COMMITTER_DATE="${d}T12:00:00+0000" "$@"; }
# land REPO ID [merge|squash]: item ID lands on develop with a `Refs: #ID` trailer, as a merge commit (default) or a
# one-parent squash commit. Sets LANDED to the landing commit's full sha. File file-ID is the item's work.
land() {
  local r="$1" id="$2" style="${3:-merge}"
  git -C "$r" checkout -q develop
  if [ "$style" = squash ]; then
    echo "$id" >"$r/file-$id"; git -C "$r" add -A; git -C "$r" commit -q -m "Item $id" -m "Refs: #$id"
  else
    git -C "$r" checkout -q -b "feature/$id" develop
    echo "$id" >"$r/file-$id"; git -C "$r" add -A; git -C "$r" commit -q -m "Work on $id"
    git -C "$r" checkout -q develop
    git -C "$r" merge -q --no-ff -m "Merge feature/$id into develop" -m "Refs: #$id" "feature/$id"
  fi
  LANDED="$(git -C "$r" rev-parse HEAD)"
}
# release REPO: merge develop into main with a merge commit and leave develop checked out. Sets REL to its full sha.
release() {
  git -C "$1" checkout -q main; git -C "$1" merge -q --no-ff -m "Release" develop
  REL="$(git -C "$1" rev-parse HEAD)"; git -C "$1" checkout -q develop
}
# release_squash REPO: the same release as one commit with one parent (a squash-merged release)
release_squash() {
  git -C "$1" checkout -q main; git -C "$1" merge -q --squash develop >/dev/null 2>&1; git -C "$1" commit -q -m "Release (squashed)"
  REL="$(git -C "$1" rev-parse HEAD)"; git -C "$1" checkout -q develop
}
head_of() { git -C "$1" rev-parse HEAD; }   # head_of REPO: full sha of HEAD

# --- the log -------------------------------------------------------------------------------------------------
# seed PROJECT ITEM EVENT DATE COMMIT [EXTRA-JSON]: one event line, as the kit's scripts write it
seed() {
  local extra="${6:-}"; [ -n "$extra" ] || extra='{}'
  mkdir -p "$(dirname "$log")"
  jq -nc --arg p "$1" --arg i "$2" --arg e "$3" --arg d "$4" --arg c "$5" --argjson x "$extra" \
    '{project: $p, item: $i, event: $e, date: $d, commit: $c, via: "test"} + $x' >>"$log"
}
# nevents FILTER: how many log lines satisfy the jq boolean FILTER (all lines when empty)
nevents() { [ -f "$log" ] || { echo 0; return; }; jq -c "select(${1:-true})" "$log" 2>/dev/null | wc -l | tr -d ' '; }
# events FILTER: the matching log lines, compact
events() { [ -f "$log" ] || return 0; jq -c "select(${1:-true})" "$log" 2>/dev/null; }
sha40() { printf '%040d' "$1"; }   # sha40 N: a made-up 40-digit "sha" for an event whose commit does not matter
row() { grep -E "^$1[[:space:]]" <<<"$out" | head -n 1 | norm; }   # row MONTH: that month's line of the last run's table, one space between words
