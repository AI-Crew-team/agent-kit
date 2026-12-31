#!/usr/bin/env bash
# kit/bin/cleanup/leftovers, and the landing that it, task-files and `landed-refs --by-subject` read from a subject: a code
# host that squashes a request keeps `(ENG-42)` at the end of the title and drops the `Refs:` trailer.
# Fixture repos, ids, files and dates are made up; every run has its own HOME, holding folder and settings.
source "$(dirname "$0")/../lib/lib.sh"
readonly EXIT_USAGE=2 EXIT_LEFT=1
readonly DAY=86400 AGE_FILES=8 AGE_LANDING=5 AGE_RELEASE=3
readonly KEYED=ENG-42 MERGED=ENG-43 OPEN=ENG-44 UNRELEASED=ENG-45 REVERTED=ENG-46 NUMBER=12
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
unset AGENT_KIT_PROJECT
export AGENT_KIT_HELD="$tmp/held" AGENT_KIT_SETTINGS="$tmp/settings.json"
landing="$src/kit/bin/landing" check="$src/kit/bin/cleanup/leftovers"
NOW="$(date +%s)"
repo="$tmp/repo"
g() { git -C "$repo" "$@"; }
at() { local t="@$((NOW - $1 * DAY)) +0000"; shift; GIT_AUTHOR_DATE="$t" GIT_COMMITTER_DATE="$t" "$@"; }
in_repo() { ( cd "$repo" && "$@" 2>&1 ); }
change() { echo "$1" >>"$repo/$1.txt"; g add -A; }
folder() {   # folder ID: a finished task's folder, older than its landing
  local d="$repo/private/features/$1-thing"
  mkdir -p "$d/proof"; echo "Size: S" >"$d/item.md"; echo "Verdict: ready" >"$d/playtest.md"; echo shot >"$d/proof/a.txt"
  find "$d" -exec perl -e 'my $t = shift; utime $t, $t, @ARGV' "$((NOW - AGE_FILES * DAY))" {} +
}

git init -q -b main "$repo"
g config user.email t@example.com; g config user.name t; g config commit.gpgsign false
printf 'private/\n' >"$repo/.gitignore"
printf '{"environments": {"dev": {"branch": "develop"}, "prod": {"branch": "main"}}}\n' >"$repo/agent-kit.json"
g add -A; at "$AGE_FILES" g commit -q -m first; g checkout -q -b develop
change "$KEYED"; at "$AGE_LANDING" g commit -q -m "feat: a squash with no trailer ($KEYED)"
g checkout -q -b feat/x; change "$MERGED"; at "$AGE_LANDING" g commit -q -m "feat: a squash behind a merge ($MERGED)"
g checkout -q develop; at "$AGE_LANDING" g merge -q --no-ff -m "Merge branch 'feat/x' into 'develop'" feat/x
change "$OPEN"; at "$AGE_LANDING" g commit -q -m "feat: ($OPEN) is named, not landed"
change number; at "$AGE_LANDING" g commit -q -m "feat: a request number (#$NUMBER)"
change "$REVERTED"; at "$AGE_LANDING" g commit -q -m "feat: taken back ($REVERTED)"
g rm -q "$REVERTED.txt"; at "$AGE_LANDING" g commit -q -m "revert: take it back ($REVERTED)"
g checkout -q main; at "$AGE_RELEASE" g merge -q --no-ff -m Release develop; g checkout -q develop
change "$UNRELEASED"; at "$AGE_RELEASE" g commit -q -m "feat: not on production ($UNRELEASED)"

# landed-refs: unchanged without the option.
for id in "$KEYED" "$MERGED"; do
  in_repo "$landing/landed-refs" "$id" >/dev/null; check "$id without --by-subject" 1 $?
  in_repo "$landing/landed-refs" --by-subject "$id" >/dev/null; check "$id with --by-subject" 0 $?
done
in_repo "$landing/landed-refs" --by-subject "$OPEN" >/dev/null; check "an id in the middle of a subject" 1 $?
in_repo "$landing/landed-refs" --by-subject "$NUMBER" >/dev/null; check "a number at the end is a request number" 1 $?

for id in "$KEYED" "$MERGED" "$OPEN" "$UNRELEASED" "$REVERTED" "$NUMBER"; do folder "$id"; done
out="$(in_repo "$check")"; check "leftovers of released tasks" "$EXIT_LEFT" $?
for id in "$KEYED" "$MERGED"; do
  contains "names the folder of $id" "features/$id-thing" "$out"
  contains "names the command for $id" "handoff-archive --apply $id" "$out"
done
for id in "$OPEN" "$UNRELEASED" "$REVERTED" "$NUMBER"; do
  case "$out" in *"$id-thing"*) echo "  $id is not released, but is listed: $out"; fails=$((fails+1)) ;; esac
done

# From another folder, by path; a folder that is no project is skipped.
out="$(cd "$tmp" && "$check" "$repo" "$tmp" 2>&1)"; check "a repository given by path" "$EXIT_LEFT" $?
contains "by path" "features/$KEYED-thing" "$out"

# The switch that keeps task files is respected.
echo '{"clean_task_files": "none"}' >"$AGENT_KIT_SETTINGS"
in_repo "$check" >/dev/null 2>&1; check "task files stay by the machine setting" 0 $?
rm "$AGENT_KIT_SETTINGS"

# The hourly scan takes the two by itself, and then nothing is left.
in_repo "$landing/task-files" sweep >/dev/null; check "sweep" 0 $?
for id in "$KEYED" "$MERGED"; do
  [ -d "$repo/private/shipped/$id-thing" ] || { echo "  sweep did not archive $id"; fails=$((fails+1)); }
done
for id in "$OPEN" "$REVERTED" "$NUMBER"; do
  [ -f "$repo/private/features/$id-thing/proof/a.txt" ] || { echo "  sweep touched $id"; fails=$((fails+1)); }
done
out="$(in_repo "$check")"; check "nothing left after the sweep" 0 $?
[ -z "$out" ] || { echo "  want no output, got $out"; fails=$((fails+1)); }

# The temp folder.
mkdir -p "$tmp/scratch"
(cd "$tmp" && "$check" --scratch "$tmp/scratch" "$repo"); check "an empty temp folder" 0 $?
echo x >"$tmp/scratch/notes.txt"
out="$(cd "$tmp" && "$check" --scratch "$tmp/scratch" "$repo")"; check "a file in the temp folder" "$EXIT_LEFT" $?
contains "names scratch-clean" "scratch-clean $tmp/scratch" "$out"
"$check" --nope >/dev/null 2>&1; check "unknown option" "$EXIT_USAGE" $?

[ "$fails" = 0 ] && echo "leftovers: all tests pass"
exit "$fails"
