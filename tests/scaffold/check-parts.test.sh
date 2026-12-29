#!/usr/bin/env bash
# kit/templates/project/check-parts.sh. `check-parts.sh [--all] [--base REF]` runs the `check` of every part in agent-kit.json
# whose path has changed files: git diff names against REF (default the merge-base with develop, else HEAD~1), plus staged and
# unstaged files; `--all` runs every part; a changed file outside every part path runs all. It prints `parts to check: <names>`
# first, exits non-zero when a part check fails and names that part. The fixture parts have shell checks that log their name.
source "$(dirname "$0")/../lib/lib.sh"
readonly TPL="$src/kit/templates/project/check-parts.sh"
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"
trap 'rm -rf "$tmp"' EXIT
export GIT_CONFIG_GLOBAL="$tmp/gitconfig" GIT_CONFIG_NOSYSTEM=1
printf '[user]\n\tname = T\n\temail = t@example.com\n[commit]\n\tgpgsign = false\n[init]\n\tdefaultBranch = main\n' >"$tmp/gitconfig"
[ -f "$TPL" ] || { echo "  $TPL does not exist"; fails=$((fails+1)); }

# newrepo CASE: a repository with parts server, web (its check fails) and site, and one commit
newrepo() {
  R="$tmp/$1"; mkdir -p "$R/scripts" "$R/server" "$R/web" "$R/site"
  cp "$TPL" "$R/scripts/check-parts.sh" 2>/dev/null
  jq -n '{ parts: {
    server: {path: "server", check: "echo server >>\"$LOG\"", test_paths: ["server/test/**"], runtime_paths: ["server/**"]},
    web: {path: "web", check: "echo web >>\"$LOG\"; exit 1", test_paths: ["web/test/**"], runtime_paths: ["web/**"]},
    site: {path: "site", check: "echo site >>\"$LOG\"", test_paths: ["site/test/**"], runtime_paths: ["site/**"]} } }' >"$R/agent-kit.json"
  for p in server web site; do echo one >"$R/$p/a.txt"; done; echo readme >"$R/README.md"
  git -C "$R" init -q -b main; git -C "$R" add -A; git -C "$R" commit -q -m one
  LOGF="$tmp/$1.log"; : >"$LOGF"
}
touch_in() { echo "$RANDOM" >>"$R/$1"; }   # touch_in PATH: change a file
commit_all() { git -C "$R" add -A; git -C "$R" commit -q -m "${1:-change}"; }
run() {   # run ARGS...: sets out, rc and the names logged
  : >"$LOGF"
  out="$(cd "$R" && LOG="$LOGF" bash scripts/check-parts.sh "$@" 2>&1)"; rc=$?
  ran="$(sort "$LOGF" | tr '\n' ' ' | sed 's/ $//')"
}

# a change in server only: only server runs, the first line says so
newrepo a; touch_in server/a.txt; commit_all
run
is() { [ "$2" = "$3" ] || { echo "  $1: expected '$2', got '$3'"; fails=$((fails+1)); }; }
is "server change: exit" 0 "$rc"
is "server change: only server ran" "server" "$ran"
is "server change: first line" "parts to check: server" "$(head -1 <<<"$out")"

# the web check fails: non-zero, names web
newrepo b; touch_in web/a.txt; commit_all
run
[ "$rc" != 0 ] || { echo "  web change: a failing part check exited 0"; fails=$((fails+1)); }
contains "web change: the failure names web" "web" "$out"
is "web change: only web ran" "web" "$ran"
is "web change: first line" "parts to check: web" "$(head -1 <<<"$out")"

# two parts changed
newrepo c; touch_in server/a.txt; touch_in site/a.txt; commit_all
run
is "two parts: exit" 0 "$rc"
is "two parts: server and site ran" "server site" "$ran"
contains "two parts: first line names server" "server" "$(head -1 <<<"$out")"
contains "two parts: first line names site" "site" "$(head -1 <<<"$out")"
lacks "two parts: first line does not name web" "web" "$(head -1 <<<"$out")"

# --all runs every part
run --all
[ "$rc" != 0 ] || { echo "  --all: web fails, so the exit must not be 0"; fails=$((fails+1)); }
is "--all: every part ran" "server site web" "$ran"
contains "--all: the failure names web" "web" "$out"
contains "--all: first line" "parts to check:" "$(head -1 <<<"$out")"

# a change outside every part path runs all
newrepo d; touch_in README.md; commit_all
run
is "root file change: every part ran" "server site web" "$ran"

# unstaged and staged changes count, on top of the commit diff
newrepo e; touch_in site/a.txt; commit_all
touch_in server/a.txt
run
is "unstaged change: server and site ran" "server site" "$ran"
git -C "$R" add -A
run
is "staged change: server and site ran" "server site" "$ran"

# --base REF
newrepo f; git -C "$R" tag base
touch_in server/a.txt; commit_all two; touch_in site/a.txt; commit_all three
run --base base
is "--base: both commits count" "server site" "$ran"
run
is "default (HEAD~1): only the last commit counts" "site" "$ran"

# the default is the merge-base with develop when develop exists
newrepo g; git -C "$R" branch develop
touch_in server/a.txt; commit_all two; touch_in site/a.txt; commit_all three
run
is "develop merge-base: both commits of the branch count" "server site" "$ran"

# nothing changed against the base: nothing runs and it passes
newrepo h
run --base HEAD
is "no change: exit" 0 "$rc"
is "no change: nothing ran" "" "$ran"
# on develop itself, the merge-base with develop is HEAD: fall back to HEAD~1 and still check the last commit's part
newrepo i; git -C "$R" branch -m develop
touch_in server/a.txt; commit_all two; touch_in site/a.txt; commit_all three
run
is "on develop: exit" 0 "$rc"
is "on develop: the last commit's part ran" "site" "$ran"
contains "on develop: first line" "parts to check: site" "$(head -1 <<<"$out")"

# a one-commit repo on develop still falls back to the empty tree: every file counts as changed
newrepo j; git -C "$R" branch -m develop
run
is "one commit on develop: every part ran" "server site web" "$ran"

# pipeline.sh never checks nothing: its check step runs every part, even when the last commit touched no part file
readonly PIPELINE_TPL="$src/kit/templates/project/pipeline.sh"
newrepo k; git -C "$R" branch -m develop
cp "$PIPELINE_TPL" "$R/scripts/pipeline.sh" 2>/dev/null
jq '.check = "bash scripts/check-parts.sh"' "$R/agent-kit.json" >"$R/agent-kit.json.new" && mv "$R/agent-kit.json.new" "$R/agent-kit.json"
git -C "$R" add -A; git -C "$R" commit -q -m wire
git -C "$R" commit -q --allow-empty -m "empty change"
: >"$LOGF"
(cd "$R" && LOG="$LOGF" bash scripts/pipeline.sh check >"$tmp/k.out" 2>&1)
ran="$(sort "$LOGF" | tr '\n' ' ' | sed 's/ $//')"
is "pipeline check on develop: every part ran" "server site web" "$ran"
newrepo invalid_base
run --base missing-base
[ "$rc" != 0 ] || { echo "  invalid base: expected failure, got exit 0"; fails=$((fails+1)); }
contains "invalid base: names the bad ref" "missing-base" "$out"

for definition in 'del(.parts.server.check)' '.parts.server.check = ""' '.parts.server.check = "   "'; do
  newrepo "empty_check-$RANDOM"
  jq "$definition" "$R/agent-kit.json" >"$R/adapter.new" && mv "$R/adapter.new" "$R/agent-kit.json"
  commit_all "change part definition"
  touch_in server/a.txt; commit_all
  run
  [ "$rc" != 0 ] || { echo "  $definition: selected part has no check but exited 0"; fails=$((fails+1)); }
  contains "$definition: names the invalid part" "server" "$out"
done

exit "$fails"
