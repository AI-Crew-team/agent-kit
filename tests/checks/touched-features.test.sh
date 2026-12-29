#!/usr/bin/env bash
# kit/bin/gates/touched-features: which features of a project's verify skill a change touches, from each feature file's
# `paths:` globs and the diff against the merge base. Fixture repo and feature files are made up.
source "$(dirname "$0")/../lib/lib.sh"
readonly EXIT_USAGE=2
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
unset AGENT_KIT_PROJECT
tf="$src/kit/bin/gates/touched-features"

repo="$tmp/repo"; fm="$repo/.claude/skills/verify-notes/features"
git init -q -b main "$repo"
git -C "$repo" config user.email t@example.com; git -C "$repo" config user.name t; git -C "$repo" config commit.gpgsign false
git -C "$repo" remote add origin "$tmp/origin.git"   # a remote named origin, so the default base stays origin/<branch> (the refs below fake its fetches)
mkdir -p "$repo/src/notes/ui" "$repo/src/search" "$repo/src/other" "$repo/src/legacy" "$fm"
for f in src/notes/ui/editor.ts src/search/index.ts src/other/x.ts src/legacy/old.ts; do echo "export {}" >"$repo/$f"; done
printf '# map\n' >"$fm/README.md"
printf -- '---\nchannel: browser\npaths:\n  - "src/notes/**"\n  - src/shared/editor.ts\n---\n# Create a note\n' >"$fm/create-note.md"
# The old channel name, still read as browser until projects move.
printf -- '---\nchannel: chrome\npaths:\n  - src/legacy/*\n---\n# Old tour\n' >"$fm/legacy-tour.md"
printf -- '---\nchannel: script\npaths:\n  - src/search/*\n---\n# Search\n' >"$fm/search.md"
printf -- '---\nchannel: script\n---\n# Export\n' >"$fm/export.md"
git -C "$repo" add -A; git -C "$repo" commit -q -m base
git -C "$repo" checkout -q -b feature

run() { (cd "$repo" && "$tf" --base main 2>"$tmp/err"); }

out="$(run)"; rc=$?; check "no change" 0 "$rc"
[ -z "$out" ] || { echo "  no change: expected no output, got: $out"; fails=$((fails+1)); }
contains "no paths warned" "export.md has no paths:" "$(cat "$tmp/err")"

echo "// edit" >>"$repo/src/notes/ui/editor.ts"   # uncommitted, nested under the glob
out="$(run)"; rc=$?; check "uncommitted edit" 0 "$rc"
contains "nested match" "browser .claude/skills/verify-notes/features/create-note.md" "$out"
lacks "search untouched" "search.md" "$out"

git -C "$repo" commit -qam edit
echo "// edit" >>"$repo/src/other/x.ts"; git -C "$repo" commit -qam other
out="$(run)"
contains "committed edit still counts" "create-note.md" "$out"
lacks "unrelated file touches nothing else" "search.md" "$out"

echo "more" >>"$fm/export.md"; git -C "$repo" commit -qam "map edit"
out="$(run)"
contains "edited feature file counts" "script .claude/skills/verify-notes/features/export.md" "$out"
lacks "README is not a feature" "README.md" "$out"

echo "// s" >>"$repo/src/search/index.ts"
out="$(run)"
contains "single-star glob" "script .claude/skills/verify-notes/features/search.md" "$out"

echo "// l" >>"$repo/src/legacy/old.ts"
out="$(run)"
contains "channel chrome is read as browser" "browser .claude/skills/verify-notes/features/legacy-tour.md" "$out"
lacks "channel chrome is never printed" "chrome .claude" "$out"
lacks "channel browser is never printed as chrome" "chrome " "$out"

out="$(cd "$tmp" && "$tf" 2>&1)"; rc=$?; check "outside git" "$EXIT_USAGE" "$rc"
out="$(cd "$repo" && "$tf" --base nope 2>&1)"; rc=$?; check "bad base" "$EXIT_USAGE" "$rc"
contains "bad base says why" "no merge base" "$out"

empty="$tmp/empty"; git init -q -b main "$empty"; git -C "$empty" -c user.email=t@example.com -c user.name=t commit -q --allow-empty -m e
out="$(cd "$empty" && "$tf" --base main 2>&1)"; rc=$?; check "no verify skill" 0 "$rc"
contains "no verify skill says so" "no .claude/skills/verify-*/features/" "$out"

# --- the default base: origin/<environments.dev.branch> when the adapter sets it and nothing else names a base -----------
# The earlier edits (editor.ts, other/x.ts, search, legacy) are all committed, then origin/develop is set to that commit;
# only the commit after it is the change against the dev branch. origin/main does not exist in this repo.
git -C "$repo" add -A; git -C "$repo" commit -q -m "everything so far"
git -C "$repo" update-ref refs/remotes/origin/develop HEAD
echo "// again" >>"$repo/src/notes/ui/editor.ts"; git -C "$repo" commit -qam "after develop"
adapter="$tmp/adapter.json"; export AGENT_KIT_PROJECT="$adapter"
in_repo() { ( cd "$repo" && "$@" 2>"$tmp/err" ); }
jq -n '{environments: {dev: {branch: "develop"}}}' >"$adapter"
out="$(in_repo "$tf")"; rc=$?; check "dev branch default" 0 "$rc"
contains "dev branch default: the change since develop" "create-note.md" "$out"
lacks "dev branch default: earlier work is not the change" "search.md" "$out"
lacks "dev branch default: earlier work is not the change (legacy)" "legacy-tour.md" "$out"
jq -n '{base: "main", environments: {dev: {branch: "develop"}}}' >"$adapter"
out="$(in_repo "$tf")"; rc=$?; check "adapter base beats the dev branch" 0 "$rc"
contains "adapter base: whole change since main" "search.md" "$out"
jq -n '{environments: {dev: {branch: "develop"}}}' >"$adapter"
out="$(in_repo "$tf" --base main)"; rc=$?; check "--base beats the dev branch" 0 "$rc"
contains "--base main: whole change since main" "search.md" "$out"
jq -n '{environments: {dev: {branch: "nodev"}}}' >"$adapter"
out="$(cd "$repo" && "$tf" 2>&1)"; rc=$?; check "dev branch without a remote ref" "$EXIT_USAGE" "$rc"
contains "dev branch without a remote ref: names the ref" "origin/nodev" "$out"
unset AGENT_KIT_PROJECT

# --- no origin remote and no refs/remotes/origin/*: the default base is the local dev branch ----------------------------
# Removing the remote drops origin/develop. The local branch `develop` is the commit before "after develop".
git -C "$repo" remote remove origin
[ -z "$(git -C "$repo" for-each-ref refs/remotes)" ] || { echo "  fixture: remote refs are left"; fails=$((fails+1)); }
git -C "$repo" branch develop HEAD~1
adapter="$tmp/adapter.json"; export AGENT_KIT_PROJECT="$adapter"
jq -n '{check: "true"}' >"$adapter"
out="$(in_repo "$tf")"; rc=$?; check "no remote, no refs: base is the local main" 0 "$rc"
contains "no remote: the whole change since main" "search.md" "$out"
contains "no remote: the whole change since main (create-note)" "create-note.md" "$out"
jq -n '{environments: {dev: {branch: "develop"}}}' >"$adapter"
out="$(in_repo "$tf")"; rc=$?; check "no remote, dev branch set: base is the local develop" 0 "$rc"
contains "no remote: the change since the local develop" "create-note.md" "$out"
lacks "no remote: earlier work is not the change" "search.md" "$out"
jq -n '{base: "main", environments: {dev: {branch: "develop"}}}' >"$adapter"
out="$(in_repo "$tf")"; rc=$?; check "no remote: adapter base beats the dev branch" 0 "$rc"
contains "no remote: adapter base main: whole change" "search.md" "$out"
jq -n '{environments: {dev: {branch: "develop"}}}' >"$adapter"
out="$(in_repo "$tf" --base main)"; rc=$?; check "no remote: --base beats the dev branch" 0 "$rc"
contains "no remote: --base main: whole change" "search.md" "$out"
jq -n '{environments: {dev: {branch: "nodev"}}}' >"$adapter"
out="$(cd "$repo" && "$tf" 2>&1)"; rc=$?; check "no remote: a dev branch that does not exist" "$EXIT_USAGE" "$rc"
contains "no remote: names the missing branch" "nodev" "$out"
# with an origin remote (nothing fetched) the default stays origin/<branch>
git -C "$repo" remote add origin "$tmp/origin.git"
jq -n '{check: "true"}' >"$adapter"
out="$(cd "$repo" && "$tf" 2>&1)"; rc=$?; check "origin remote, nothing fetched: base stays origin/main" "$EXIT_USAGE" "$rc"
contains "origin remote: names origin/main" "origin/main" "$out"
jq -n '{environments: {dev: {branch: "develop"}}}' >"$adapter"
out="$(cd "$repo" && "$tf" 2>&1)"; rc=$?; check "origin remote, nothing fetched: base stays origin/develop" "$EXIT_USAGE" "$rc"
contains "origin remote: names origin/develop" "origin/develop" "$out"
unset AGENT_KIT_PROJECT

exit "$fails"
