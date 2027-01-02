# shellcheck shell=bash
# shellcheck disable=SC2034,SC2154 # the suites read and set these
# What the task-files suites share: the item ids and ages, the fixture repository and the helpers that look into a task
# folder. Source it first; it makes the temporary HOME of the run.
# shellcheck source=tests/lib/lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/../lib/lib.sh"
readonly EXIT_USAGE=2 MAC_BASH_MAJOR=3
readonly DAY=86400 HOUR=3600 MINUTE=60
# Ages, in days before now. Landings and releases are committed oldest first.
readonly AGE_OLD_FILES=50 AGE_OLD_LANDING=45 AGE_OLD_RELEASE=40
readonly AGE_MID_FILES=35 AGE_MID_LANDING=30 AGE_MID_RELEASE=25
readonly AGE_NOVERDICT_FILES=22 AGE_NOVERDICT_LANDING=20
readonly AGE_REOPENED_OLD=10 AGE_FILES=8 AGE_LANDING=5 AGE_UNDO=4 AGE_NEWER=3 AGE_TWO=2
readonly HELD_KEEP_DAYS=30 SHA_LENGTH=12 LATER_SECONDS=120
readonly ALL_BUDGET=600 BIG_COUNT=200 BIG_LEFT=20 SHORT_BUDGET=1 BIG_FIRST=1000 BIG_MAX_SECONDS=20 BUDGET_ITEMS=3
# item ids
readonly I_OLD=30 I_OLD_NOTES=32 I_OLD_SPEC=33 I_OLD_RECORDED=34
readonly I_ARCH=40 I_XL_CHILD=41 I_ARCH_BARE=42 I_YOUNG_RECORD=43 I_XL_DONE=44 I_XL=20 I_XL_OPEN=21
readonly I_NOVERDICT_OLD=50 I_MD=51 I_MD_READY=52 I_SPACE=53
readonly I_OK=7 I_TWELVE=12 I_HUNDRED=123
readonly I_NOT_LANDED=70 I_REV_SHA=71 I_REV_TRAILER=72 I_REOPENED=73 I_TWO=74 I_LINK=75 I_TRACKED=76 I_WT=77 I_NEWER=78 I_KEPT_NEWER=79
readonly I_FRESH_FILE=80 I_FRESH_LANDING=81 I_YOUNG=82 I_NOT_READY=83 I_SIZE_XL=84 I_REMARKED=85
readonly I_KILL_A=1 I_KILL_B=2 I_KILL_C=3 I_KILL_D=4
readonly LATE_ROW=4
readonly I_PLAN_YOUNG=61 I_PLAN_OLD=62 I_UNREADY=63 I_DONE=64 I_BARE_OLD=65 I_BARE_TOUCHED=66 I_UNDO_BODY=67 I_UNDO_TRAILER=68
readonly I_LINE=86 I_MARK_FIRST=87 I_CHILD_OF=304 I_CHILD=304.1
readonly I_KILL_E=5 I_KILL_F=6 I_KILL_G=8
readonly I_RICH=90 I_PLAIN=91 I_AGAIN=92 I_NOW=93 I_NOTHING=99 I_PARENT=200 I_SLICE=201
readonly I_OPEN=94 I_UNLANDED=95 I_RETIRED=96 I_SPEC=97
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
unset AGENT_KIT_PROJECT
export AGENT_KIT_HELD="$tmp/held" AGENT_KIT_SETTINGS="$tmp/settings.json"
export AGENT_KIT_CHECK_LOG="$tmp/state/checks.jsonl" AGENT_KIT_OUTCOME_LOG="$tmp/state/outcomes.jsonl"
export AGENT_KIT_TASK_FILES_SECONDS="$ALL_BUDGET"
source "$src/tests/lib/held-lib.sh"
if [ -x /bin/bash ] && /bin/bash -c "[ \"\${BASH_VERSINFO[0]}\" = $MAC_BASH_MAJOR ]"; then
  mkdir -p "$tmp/bash3"; ln -s /bin/bash "$tmp/bash3/bash"; export PATH="$tmp/bash3:$PATH"
fi
tf="$src/kit/bin/landing/task-files"
[ -x "$tf" ] || { echo "  kit/bin/landing/task-files is missing or not executable"; fails=$((fails+1)); }
NOW="$(date +%s)"

repo="" feat="" shipped=""
g() { git -C "$repo" "$@"; }
days() { echo $(( NOW - $1 * DAY )); }   # days N: the epoch N days ago
same() { [ "$2" = "$3" ] || { echo "  $1: want [$2], got [$3]"; fails=$((fails+1)); }; }
exists() { [ -e "$2" ] || [ -L "$2" ] || { echo "  $1: $2 is gone"; fails=$((fails+1)); }; }
absent() { { [ ! -e "$2" ] && [ ! -L "$2" ]; } || { echo "  $1: $2 is still there"; fails=$((fails+1)); }; }
# run [ARGS...]: task-files in $repo (or $DIR); sets out (stdout), err (stderr), rc.
run() { ( cd "${DIR:-$repo}" && "$tf" "$@" ) >"$tmp/out" 2>"$tmp/err"; rc=$?; out="$(cat "$tmp/out")"; err="$(cat "$tmp/err")"; }
files() { ( cd "$1" 2>/dev/null && find . \( -type f -o -type l \) | LC_ALL=C sort | tr '\n' ' ' ) || echo absent; }
# snap DIR: every file below DIR with a checksum of its content.
snap() { ( [ -n "$1" ] && cd "$1" 2>/dev/null && find . \( -type f -o -type l \) | LC_ALL=C sort | while IFS= read -r f; do printf '%s %s\n' "$f" "$(cksum <"$f" 2>/dev/null)"; done ) || echo absent; }
state() { head -n 1 "$1/cleanup.md" 2>/dev/null; }
stamp() {   # stamp EPOCH PATH: every file and folder at or below PATH gets that time
  find "$2" -exec perl -e 'my $t = shift; utime $t, $t, @ARGV' "$1" {} +
}
ident() { git -C "$1" config user.email t@example.com; git -C "$1" config user.name t; git -C "$1" config commit.gpgsign false; }
# mkrepo NAME [ADAPTER-JSON]: develop and main with the adapter committed, private/ ignored, checked out on develop.
mkrepo() {
  local json="${2:-}" t; t="$(days "$AGE_OLD_FILES")"
  [ -n "$json" ] || json='{"environments": {"dev": {"branch": "develop"}, "prod": {"branch": "main"}}}'
  repo="$tmp/$1"; feat="$repo/private/features"; shipped="$repo/private/shipped"
  git init -q -b main "$repo"; ident "$repo"
  printf 'private/\nhandoffs/\n' >"$repo/.gitignore"; printf '%s\n' "$json" >"$repo/agent-kit.json"
  g add -A; at "$t" g commit -q -m first; g checkout -q -b develop
  mkdir -p "$feat"
}
at() { local t="$1"; shift; GIT_AUTHOR_DATE="@$t +0000" GIT_COMMITTER_DATE="@$t +0000" "$@"; }
commit_file() {   # commit_file EPOCH PATH MESSAGE [TRAILER]
  mkdir -p "$(dirname "$repo/$2")"; echo "$2 $1" >>"$repo/$2"; g add -- "$2"
  if [ -n "${4:-}" ]; then at "$1" g commit -q -m "$3" -m "$4"; else at "$1" g commit -q -m "$3"; fi
}
land() { commit_file "$2" "src/$1.txt" "feat: item $1" "Refs: #$1"; }     # land ID EPOCH: a squash landing on the dev branch
release() { g checkout -q main; at "$1" g merge -q --no-ff -m Release develop; g checkout -q develop; }   # release EPOCH
landing_sha() { g log --all --format=%H --grep="^feat: item $1\$" -n 1 | cut -c1-"$SHA_LENGTH"; }
# mk DIR EPOCH [VERDICT]: a task folder with the usual files, all of that time. VERDICT `none` leaves playtest.md out.
mk() {
  local d="$1" verdict="${3:-ready}"
  mkdir -p "$d/proof"
  printf 'Title: %s\nSize: S\n' "${d##*/}" >"$d/item.md"
  [ "$verdict" = none ] || printf '# Playtest\n\nVerdict: %s\n' "$verdict" >"$d/playtest.md"
  echo "brief of ${d##*/}" >"$d/brief.md"; echo review >"$d/review-1.md"; echo shot >"$d/proof/shot.png"
  stamp "$2" "$d"
}
cleaned() {   # cleaned LABEL DIR: only the kept files of a usual folder, and the state file
  local want="./cleanup.md ./item.md ./playtest.md "
  [ -n "${3:-}" ] && want="$3"
  same "$1: what stays" "$want" "$(files "$2")"
  grep -Eq "^State: landed [0-9a-f]{$SHA_LENGTH} [0-9]+\$" <<<"$(state "$2")" || { echo "  $1: state line is [$(state "$2")]"; fails=$((fails+1)); }
}
dry_line() {   # dry_line LABEL VERB REL: the dry run in $dry has `VERB <path ending in REL>`, and one line for that folder
  local n; n="$(grep -cE "^(would clean|would archive|would retire|kept) (.*/)?$3/?(: .*)?\$" <<<"$dry")"
  [ "$n" = 1 ] || { echo "  $1: $n dry-run lines for $3, want 1"; fails=$((fails+1)); }
  grep -qE "^$2 (.*/)?$3/?(: .+)?\$" <<<"$dry" || { echo "  $1: no '$2' line for $3"; fails=$((fails+1)); }
}
kept() { dry_line "$1" kept "$2"; }
rich() {   # rich DIR EPOCH: every file that decision 2 can keep, next to files that always go
  local d="$1" sha; sha="$(printf '%040d' 1)"
  mkdir -p "$d/S1" "$d/proof" "$d/manual-check"
  printf 'Title: Rich item\nSize: M\n' >"$d/item.md"
  printf '# Playtest\n\n## Proof\n\n- %s | pass | run | %s | proof/1.png | seen\n- %s | late | release | the desktop build\n- %s | pass | look | %s | manual-check/4.png | seen\n\nHead: %s\nVerdict: ready\n' 1 "$sha" "$LATE_ROW" "$LATE_ROW" "$sha" "$sha" >"$d/playtest.md"
  printf '# Manual check\n- web: pass\n' >"$d/manual-check.md"
  printf 'Head: x\nSlices: #%s\n' "$I_SLICE" >"$d/playtest-handoff.md"
  printf 'Spec: approved\nParent: %s\nSpec: `private/features/%s/spec.md`\n' "$I_PARENT" "${d##*/}" >"$d/planning-handoff.md"
  echo "a decision with no ADR" >"$d/unrecorded.md"
  echo spec >"$d/spec.md"; echo brief >"$d/S1/brief.md"; echo review >"$d/S1/review-1.md"; echo status >"$d/status.md"
  echo one >"$d/proof/1.png"; echo four >"$d/manual-check/4.png"
  stamp "$2" "$d"
}
held_days() {   # held_days ORIGINAL: the .keep-days of the entry that came from exactly ORIGINAL
  local e
  for e in "$AGENT_KIT_HELD"/*/; do
    [ -f "${e}$HELD_FROM_FILE" ] && [ "$(cat "${e}$HELD_FROM_FILE")" = "$1" ] && { cat "${e}.keep-days" 2>/dev/null; return 0; }
  done
}
refused() {   # refused LABEL ID: exit 1, one line on stderr, nothing changed
  local all count; all="$(snap "$repo/private")"; count="$(held_count)"
  run landed "$2"; check "landed refuses $1" 1 "$rc"; same "$1: nothing on stdout" "" "$out"
  same "$1: one line on stderr" 1 "$(grep -c . <<<"$err")"
  same "$1: nothing changed" "$all" "$(snap "$repo/private")"; same "$1: nothing held" "$count" "$(held_count)"
}
