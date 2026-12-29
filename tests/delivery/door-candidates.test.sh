#!/usr/bin/env bash
# kit/bin/gates/door-candidates: prints the paths of a change that match a glob of the adapter's `one_way_paths`, the
# paths a revert would not undo. `--base REF` reads merge-base(REF, HEAD)..HEAD plus uncommitted changes (the change
# set touched-features uses); `--commit SHA` reads one commit against its first parent. Exit 0 when it ran, 2 on bad
# input. No key: one line on stderr, nothing on stdout, exit 0. Fixture repo and paths are made up.
source "$(dirname "$0")/../lib/lib.sh"
readonly EXIT_USAGE=2
readonly MERGE_SECOND_PARENT=2
readonly BAD_ONE_WAY_PATHS=('"migrations/*"' '{"a": "migrations/*"}' '[1, 2]' '["migrations/*", 7]' '["migrations/*", null]' '[["migrations/*"]]' 'true' '5')
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
unset AGENT_KIT_PROJECT
dc="$src/kit/bin/gates/door-candidates"

[ -x "$dc" ] || { echo "  kit/bin/gates/door-candidates is missing or not executable"; fails=$((fails+1)); }

repo="$tmp/repo"
git init -q -b main "$repo"
git -C "$repo" config user.email t@example.com; git -C "$repo" config user.name t; git -C "$repo" config commit.gpgsign false
g() { git -C "$repo" "$@"; }
sha() { g rev-parse "$1"; }
put() { mkdir -p "$(dirname "$repo/$1")"; printf '%s\n' "$1" >"$repo/$1"; }   # put PATH: a file with some content
commit() { g add -A; g commit -q -m "$1"; }                                  # commit MESSAGE: everything in the worktree

# History:
#   main:    c0 - m1                      (m1 adds migrations/main_only.sql, after the branch point)
#   feature: c0 - F1 - F2 - F3 - M(+S1)   F1 adds a migration and a doc, F2 a plain file, F3 deletes db/old.sql
#   side:    c0 - S1                      (S1 adds api/contract/v1.json)
put app/a.txt; put db/schema.sql; put db/old.sql; put notes/readme.txt; commit c0; g tag c0
g checkout -q -b side c0;    put api/contract/v1.json; commit s1; g tag S1
g checkout -q -b feature c0
put migrations/2026/001_drop_column.sql; put "docs/my notes.txt"; commit f1; g tag F1
put src/safe.txt; commit f2; g tag F2
g rm -q db/old.sql; commit f3; g tag F3
g merge -q --no-ff --no-edit side >/dev/null 2>&1; g tag M
g checkout -q main; put migrations/main_only.sql; commit m1; g tag m1
g checkout -q feature
[ "$(g rev-parse M^1)" = "$(sha F3)" ] && [ "$(g rev-parse "M^$MERGE_SECOND_PARENT")" = "$(sha S1)" ] || { echo "  fixture: history is not as drawn"; fails=$((fails+1)); }

adapter="$tmp/adapter.json"; export AGENT_KIT_PROJECT="$adapter"
globs='["migrations/*", "*.sql", "api/*/*.json", "secrets/*"]'
printf '{"one_way_paths": %s}\n' "$globs" >"$adapter"
run() { ( cd "${DIR:-$repo}" && "$dc" "$@" 2>"$tmp/err" ); }       # stdout only; stderr lands in $tmp/err
errs() { /bin/cat "$tmp/err"; }
sorted() { printf '%s\n' "$1" | LC_ALL=C sort; }
same() {   # same LABEL EXPECTED ACTUAL: the same set of lines, order ignored (a path that is empty means no lines)
  [ "$(sorted "$2")" = "$(sorted "$3")" ] || { echo "  $1: expected [$(tr '\n' ' ' <<<"$2")], got [$(tr '\n' ' ' <<<"$3")]"; fails=$((fails+1)); }
}
silent() {   # silent LABEL: nothing on stderr
  [ ! -s "$tmp/err" ] || { echo "  $1: unexpected stderr: $(errs)"; fails=$((fails+1)); }
}
msg() {   # msg LABEL: a message on stderr
  [ -s "$tmp/err" ] || { echo "  $1: no message on stderr"; fails=$((fails+1)); }
}

# --- --base: the committed change against the merge base -------------------------------------------------------------------------------
out="$(run --base main)"; rc=$?; check "DC1 --base main: ran" 0 "$rc"
same "DC1 committed matches, the main-only migration left out" "$(printf '%s\n' migrations/2026/001_drop_column.sql db/old.sql api/contract/v1.json)" "$out"
silent "DC1 a run with matches is silent on stderr"

out="$(run --base c0)"; rc=$?; check "DC1 --base as a tag" 0 "$rc"
same "DC1 --base as a tag" "$(printf '%s\n' migrations/2026/001_drop_column.sql db/old.sql api/contract/v1.json)" "$out"
out="$(run --base "$(sha c0)")"; rc=$?; check "DC1 --base as a full sha" 0 "$rc"
same "DC1 --base as a full sha" "$(printf '%s\n' migrations/2026/001_drop_column.sql db/old.sql api/contract/v1.json)" "$out"

# a path that two globs match (migrations/*, *.sql) is printed once
n="$(run --base main | grep -cFx 'migrations/2026/001_drop_column.sql')"
[ "$n" = 1 ] || { echo "  DC2 a path matched by two globs: printed $n times, want once"; fails=$((fails+1)); }

# stdout is only paths: one per line, no prefix, no blank line
out="$(run --base main)"
while IFS= read -r line; do
  [ -f "$repo/$line" ] || [ "$line" = db/old.sql ] || { echo "  DC2 stdout line is not a changed path: '$line'"; fails=$((fails+1)); }
done <<<"$out"
[ -n "$out" ] || { echo "  DC2 stdout is empty with matches in the change"; fails=$((fails+1)); }

# a deleted file counts: dropping a migration or a data file is a change a revert may not undo
contains "DC3 a deleted path that matches" "db/old.sql" "$out"
# the merge base, not the tip of the base: m1 came after the branch point
lacks "DC3 a change that only the base made" "main_only" "$out"
# non-matching paths stay out
lacks "DC3 a plain file" "src/safe.txt" "$out"
lacks "DC3 a doc" "my notes" "$out"
lacks "DC3 an unchanged file that matches a glob" "db/schema.sql" "$out"

# --- the glob rules: `*` crosses folders, the whole path must match -----------------------------------------------------------------------
printf '{"one_way_paths": ["migrations/*"]}\n' >"$adapter"
out="$(run --base main)"; rc=$?; check "DC4 migrations/* matches a nested file" 0 "$rc"
same "DC4 * crosses folders" "migrations/2026/001_drop_column.sql" "$out"
printf '{"one_way_paths": ["*.sql"]}\n' >"$adapter"
out="$(run --base main)"; rc=$?; check "DC4 *.sql" 0 "$rc"
same "DC4 *.sql matches in any folder" "$(printf '%s\n' migrations/2026/001_drop_column.sql db/old.sql)" "$out"
printf '{"one_way_paths": ["001_drop_column.sql"]}\n' >"$adapter"
out="$(run --base main)"; rc=$?; check "DC4 a bare file name" 0 "$rc"
same "DC4 the pattern is matched against the whole path, not a basename or a suffix" "" "$out"
printf '{"one_way_paths": ["2026/*"]}\n' >"$adapter"
out="$(run --base main)"; rc=$?; check "DC4 a glob that matches only a middle of the path" 0 "$rc"
same "DC4 not anchored in the middle" "" "$out"
printf '{"one_way_paths": ["migrations/**"]}\n' >"$adapter"
out="$(run --base main)"; rc=$?; check "DC4 ** is accepted too" 0 "$rc"
same "DC4 migrations/**" "migrations/2026/001_drop_column.sql" "$out"
printf '{"one_way_paths": ["secrets/*", "nothing/here/*"]}\n' >"$adapter"
out="$(run --base main)"; rc=$?; check "DC4 globs that match no changed path" 0 "$rc"
same "DC4 no match prints nothing" "" "$out"
silent "DC4 no match is silent on stderr (the key exists)"
printf '{"one_way_paths": []}\n' >"$adapter"
out="$(run --base main)"; rc=$?; check "DC4 an empty array" 0 "$rc"
same "DC4 an empty array matches nothing" "" "$out"
silent "DC4 an empty array is a key that is there: no warning"
printf '{"one_way_paths": ["docs/*"]}\n' >"$adapter"
out="$(run --base main)"; rc=$?; check "DC4 a path with a space" 0 "$rc"
same "DC4 a path with a space is printed whole, unquoted" "docs/my notes.txt" "$out"
printf '{"one_way_paths": %s}\n' "$globs" >"$adapter"

# --- uncommitted changes count -----------------------------------------------------------------------------------------------------------
echo "// edit" >>"$repo/db/schema.sql"                        # tracked, unstaged
out="$(run --base main)"; rc=$?; check "DC5 an unstaged edit" 0 "$rc"
contains "DC5 an unstaged edit of a tracked file that matches" "db/schema.sql" "$out"
contains "DC5 the committed matches are still there" "api/contract/v1.json" "$out"
put secrets/rotate.txt; g add secrets/rotate.txt             # new and staged
out="$(run --base main)"; rc=$?; check "DC5 a staged new file" 0 "$rc"
contains "DC5 a staged new file that matches" "secrets/rotate.txt" "$out"
echo "// plain" >>"$repo/app/a.txt"                          # uncommitted, no match
out="$(run --base main)"
lacks "DC5 an uncommitted edit that matches no glob" "app/a.txt" "$out"
# --commit reads one commit and ignores the worktree
out="$(run --commit "$(sha F2)")"; rc=$?; check "DC5 --commit ignores uncommitted changes" 0 "$rc"
same "DC5 F2 changed one plain file" "" "$out"
g checkout -q -- db/schema.sql app/a.txt; g reset -q secrets/rotate.txt; rm -f "$repo/secrets/rotate.txt"
[ -z "$(g status --porcelain)" ] || { echo "  fixture: worktree is not clean again"; fails=$((fails+1)); }

# --- run from a subfolder: paths are relative to the repo root ----------------------------------------------------------------------------
DIR="$repo/src"
out="$(run --base main)"; rc=$?; check "DC6 run from a subfolder" 0 "$rc"
contains "DC6 paths are relative to the repo root" "migrations/2026/001_drop_column.sql" "$out"
unset DIR

# --- --commit: one commit against its first parent -----------------------------------------------------------------------------------------
out="$(run --commit "$(sha F1)")"; rc=$?; check "DC7 --commit F1" 0 "$rc"
same "DC7 a commit's matching paths only" "migrations/2026/001_drop_column.sql" "$out"
out="$(run --commit "$(sha F2)")"; rc=$?; check "DC7 --commit F2, no match" 0 "$rc"
same "DC7 a commit with no match prints nothing" "" "$out"
silent "DC7 no match is silent on stderr"
out="$(run --commit "$(sha F3)")"; rc=$?; check "DC7 --commit F3, a deletion" 0 "$rc"
same "DC7 a commit that deletes a matching file" "db/old.sql" "$out"
out="$(run --commit M)"; rc=$?; check "DC7 --commit of a merge commit" 0 "$rc"
same "DC7 a merge commit is read against its first parent: what the merge brought in" "api/contract/v1.json" "$out"
lacks "DC7 the first parent's own commits are not the merge's change" "migrations/2026" "$out"
out="$(run --commit "$(sha M | cut -c1-9)")"; rc=$?; check "DC7 --commit as an abbreviated sha" 0 "$rc"
same "DC7 an abbreviated sha" "api/contract/v1.json" "$out"
g checkout -q F1 2>/dev/null
out="$(run --commit HEAD)"; rc=$?; check "DC7 --commit HEAD" 0 "$rc"
same "DC7 HEAD as the commit" "migrations/2026/001_drop_column.sql" "$out"
g checkout -q feature
out="$(run --commit main)"; rc=$?; check "DC7 --commit a branch name" 0 "$rc"
same "DC7 main is m1, which adds a migration" "migrations/main_only.sql" "$out"

# --- the base when --base is not given: adapter base, else origin/<dev branch>, else origin/main -------------------------------------------------
printf '{"base": "main", "one_way_paths": %s}\n' "$globs" >"$adapter"
out="$(run)"; rc=$?; check "DC8 no --base, adapter base: main" 0 "$rc"
same "DC8 the adapter's base is used" "$(printf '%s\n' migrations/2026/001_drop_column.sql db/old.sql api/contract/v1.json)" "$out"
printf '{"base": "F3", "one_way_paths": ["*.sql"]}\n' >"$adapter"
out="$(run)"; rc=$?; check "DC8 adapter base F3 (only the merge of api/contract/v1.json came after it)" 0 "$rc"
same "DC8 no *.sql changed since F3" "" "$out"
out="$(run --base main)"; rc=$?; check "DC8 --base beats the adapter's base" 0 "$rc"
same "DC8 --base main, not the adapter's F3" "$(printf '%s\n' migrations/2026/001_drop_column.sql db/old.sql)" "$out"
printf '{"base": "no-such-ref", "one_way_paths": %s}\n' "$globs" >"$adapter"
out="$(run --base main)"; rc=$?; check "DC8 a broken adapter base does not matter when --base is given" 0 "$rc"
printf '{"one_way_paths": %s}\n' "$globs" >"$adapter"
g update-ref refs/remotes/origin/main "$(sha c0)"
out="$(run)"; rc=$?; check "DC8 no --base, no adapter base: origin/main" 0 "$rc"
same "DC8 origin/main is the default" "$(printf '%s\n' migrations/2026/001_drop_column.sql db/old.sql api/contract/v1.json)" "$out"
g update-ref refs/remotes/origin/dev "$(sha F1)"
printf '{"environments": {"dev": {"branch": "dev"}}, "one_way_paths": %s}\n' "$globs" >"$adapter"
out="$(run)"; rc=$?; check "DC8 no --base, environments.dev.branch: origin/dev" 0 "$rc"
same "DC8 origin/dev (at F1) is the base, so F1's migration is not in the change" "$(printf '%s\n' db/old.sql api/contract/v1.json)" "$out"
g update-ref -d refs/remotes/origin/dev; g update-ref -d refs/remotes/origin/main
printf '{"one_way_paths": %s}\n' "$globs" >"$adapter"

# --- no one_way_paths key: a warning, not a stop ---------------------------------------------------------------------------------------------
want='door-candidates: no one_way_paths in agent-kit.json; the door is judged without a path list'
printf '{"check": "true"}\n' >"$adapter"
out="$(run --base main)"; rc=$?; check "DC9 no one_way_paths key" 0 "$rc"
same "DC9 no key: nothing on stdout" "" "$out"
contains "DC9 the warning, word for word" "$want" "$(errs)"
[ "$(errs | wc -l | tr -d ' ')" = 1 ] || { echo "  DC9 the warning is not one line: $(errs)"; fails=$((fails+1)); }
out="$(run --commit "$(sha F1)")"; rc=$?; check "DC9 no key with --commit" 0 "$rc"
same "DC9 no key with --commit: nothing on stdout" "" "$out"
contains "DC9 the warning with --commit" "$want" "$(errs)"
export AGENT_KIT_PROJECT="$tmp/no-such-adapter.json"
out="$(run --base main)"; rc=$?; check "DC9 no adapter file at all" 0 "$rc"
same "DC9 no adapter: nothing on stdout" "" "$out"
contains "DC9 no adapter: the same warning" "$want" "$(errs)"
export AGENT_KIT_PROJECT="$adapter"

# --- one_way_paths that is not an array of strings: exit 2 ---------------------------------------------------------------------------------------
for bad in "${BAD_ONE_WAY_PATHS[@]}"; do
  printf '{"one_way_paths": %s}\n' "$bad" >"$adapter"
  out="$(run --base main)"; rc=$?; check "DC10 one_way_paths: $bad" "$EXIT_USAGE" "$rc"
  msg "DC10 one_way_paths: $bad"
  same "DC10 one_way_paths: $bad prints no path" "" "$out"
done
printf '{"one_way_paths": %s}\n' "$globs" >"$adapter"

# --- usage and git errors: exit 2 with a message ----------------------------------------------------------------------------------------------------
out="$(run --base main --commit "$(sha F1)")"; rc=$?; check "DC11 --base and --commit together" "$EXIT_USAGE" "$rc"; msg "DC11 --base and --commit"
same "DC11 --base and --commit print nothing" "" "$out"
out="$(run --commit "$(sha F1)" --base main)"; rc=$?; check "DC11 --commit and --base together, the other way round" "$EXIT_USAGE" "$rc"
out="$(run --nope)"; rc=$?; check "DC11 unknown flag" "$EXIT_USAGE" "$rc"; msg "DC11 unknown flag"
out="$(run stray)"; rc=$?; check "DC11 a stray argument" "$EXIT_USAGE" "$rc"
out="$(run --base)"; rc=$?; check "DC11 --base without a ref" "$EXIT_USAGE" "$rc"; msg "DC11 --base without a ref"
out="$(run --commit)"; rc=$?; check "DC11 --commit without a sha" "$EXIT_USAGE" "$rc"; msg "DC11 --commit without a sha"
out="$(run --base no-such-ref)"; rc=$?; check "DC11 --base a ref that does not exist" "$EXIT_USAGE" "$rc"; msg "DC11 bad --base"
out="$(run --base "$(g rev-parse 'F1^{tree}')")"; rc=$?; check "DC11 --base a tree, not a commit" "$EXIT_USAGE" "$rc"
out="$(run --commit no-such-ref)"; rc=$?; check "DC11 --commit a ref that does not exist" "$EXIT_USAGE" "$rc"; msg "DC11 bad --commit"
out="$(run --commit "$(g rev-parse 'F1^{tree}')")"; rc=$?; check "DC11 --commit a tree, not a commit" "$EXIT_USAGE" "$rc"
out="$(run --commit "$(sha F1):migrations/2026/001_drop_column.sql")"; rc=$?; check "DC11 --commit a blob, not a commit" "$EXIT_USAGE" "$rc"
U="$(g commit-tree "$(g hash-object -t tree -w /dev/null)" -m unrelated-root)"   # a root commit that shares no history with HEAD
out="$(run --base "$U")"; rc=$?; check "DC11 --base with no merge base" "$EXIT_USAGE" "$rc"; msg "DC11 no merge base"
out="$(cd "$tmp" && "$dc" --base main 2>&1)"; rc=$?; check "DC11 outside a git worktree" "$EXIT_USAGE" "$rc"
[ -n "$out" ] || { echo "  DC11 outside git: no message"; fails=$((fails+1)); }
nojq="$tmp/nojq"; nojq_bin "$nojq"
out="$(cd "$repo" && PATH="$nojq" "$dc" --base main 2>&1)"; rc=$?; check "DC11 jq missing" "$EXIT_USAGE" "$rc"
contains "DC11 jq missing says jq" "jq" "$out"
out="$(run --base main)"; rc=$?; check "DC11 control: the same call runs again after the errors" 0 "$rc"
contains "DC11 control: still finds the migration" "migrations/2026/001_drop_column.sql" "$out"

# --- --help -------------------------------------------------------------------------------------------------------------------------------------
out="$("$dc" --help 2>&1)"; rc=$?; check "DC12 --help" 0 "$rc"
contains "DC12 --help names the tool" "door-candidates" "$out"
contains "DC12 --help names --base" "--base" "$out"
contains "DC12 --help names --commit" "--commit" "$out"
contains "DC12 --help names the adapter key" "one_way_paths" "$out"
out="$("$dc" -h 2>&1)"; rc=$?; check "DC12 -h" 0 "$rc"

exit "$fails"
