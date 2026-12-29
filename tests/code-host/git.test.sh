#!/usr/bin/env bash
# kit/templates/project/code-hosts/git.sh: the default code host, plain git and the owner. `open` and `revert` print the
# commands for the owner and change nothing; `merge` finds the production merge commit for the reviewed dev SHA.
# `open-item` and `create` print a none line. It never pushes. Fixture repos are made up.
source "$(dirname "$0")/../lib/lib.sh"
readonly EXIT_USAGE=2 RELEASE_NUMBER=2
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
unset AGENT_KIT_PROJECT
ch="$src/kit/templates/project/code-hosts/git.sh"
g() { git -C "$repo" -c user.email=t@example.com -c user.name=t "$@"; }
default_text=$'A made-up title\n\nWhat changes: one thing'
run() { ( cd "$repo" && printf '%s' "${TEXT-$default_text}" | bash "$ch" "$@" 2>&1 ); }

same() { [ "$2" = "$3" ] || { echo "  $1: want [$2], got [$3]"; fails=$((fails+1)); }; }

git init -q --bare "$tmp/origin.git"
repo="$tmp/repo"; git init -q -b main "$repo"
printf '{"environments":{"dev":{"branch":"develop"},"prod":{"branch":"main"}}}\n' >"$repo/agent-kit.json"
g add agent-kit.json; g commit -q -m first
g remote add origin "$tmp/origin.git"; g push -q origin main
g switch -q -c develop; echo feature >"$repo/f"; g add f; g commit -q -m feature; g push -q origin develop
reviewed_head="$(g rev-parse develop)"
refs_before="$(git -C "$tmp/origin.git" for-each-ref --format='%(refname) %(objectname)')"

# --- open-item: no change requests here, so it prints a none line and changes nothing -----------------------------------
g switch -q -c feature/7-x
out="$(run open-item)"; rc=$?; check "open-item" 0 "$rc"
contains "open-item prints a none line" "none (plain git" "$out"
contains "open-item names the branch" "feature/7-x" "$out"
contains "open-item says land makes one squash commit" "land lands it on develop as one squash commit" "$out"
lacks "open-item does not say merge" "merges it" "$out"
[ "$(git -C "$tmp/origin.git" for-each-ref --format='%(refname) %(objectname)')" = "$refs_before" ] ||
  { echo "  open-item changed the remote"; fails=$((fails+1)); }
g switch -q develop; g branch -q -D feature/7-x
g switch -q --detach develop
out="$(run open-item)"; rc=$?; check "open-item from a detached HEAD" "$EXIT_USAGE" "$rc"
g switch -q develop

# --- open prints the merge commands and changes nothing -----------------------------------------------------------------
out="$(run open)"; rc=$?; check "open" 0 "$rc"
contains "open pins the merge to the reviewed SHA" "git merge --no-ff $reviewed_head" "$out"
lacks "open omits the moving merge ref" "git merge --no-ff origin/develop" "$out"
contains "open names the push" "git push origin main" "$out"
contains "open prints the title" "A made-up title" "$out"
contains "open says the text was written" "text: written" "$out"
contains "open prints the description" "What changes: one thing" "$out"
out="$(TEXT='' run open)"; rc=$?; check "open without a title and a description" "$EXIT_USAGE" "$rc"
contains "open, no text: says what stdin needs" "title on the first line" "$out"
[ "$(git -C "$tmp/origin.git" for-each-ref --format='%(refname) %(objectname)')" = "$refs_before" ] ||
  { echo "  open changed the remote"; fails=$((fails+1)); }

# --- merge finds the release by its reviewed head even if dev and production both advance -------------------------------
readonly ABBREVIATED_SHA_LENGTH=12
out="$(run merge)"; rc=$?; check "merge requires a reviewed SHA" "$EXIT_USAGE" "$rc"
contains "merge documents the required argument" "merge --expected-head SHA" "$out"
out="$(run merge --expected-head "${reviewed_head:0:ABBREVIATED_SHA_LENGTH}")"; rc=$?; check "merge refuses an abbreviated SHA" "$EXIT_USAGE" "$rc"
out="$(run merge --expected-head "$reviewed_head")"; rc=$?; check "merge before the owner merged" 1 "$rc"
contains "merge names the missing reviewed head" "$reviewed_head" "$out"

g commit -q --allow-empty -m "Unreviewed development"
new_dev_head="$(g rev-parse HEAD)"
g push -q origin develop
g switch -q main
g merge -q --no-ff -m "Release" "$reviewed_head"
sha="$(g rev-parse HEAD)"
g push -q origin main
out="$(run merge --expected-head "$reviewed_head")"; rc=$?; check "merge after the owner merged" 0 "$rc"
same "merge returns the release commit" "merged $sha" "$out"
g commit -q --allow-empty -m "Unrelated production work"
g push -q origin main
g switch -q develop
out="$(run merge --expected-head "$reviewed_head")"; rc=$?; check "merge after unrelated production work" 0 "$rc"
same "merge still returns the reviewed release commit" "merged $sha" "$out"
out="$(run merge --expected-head "$new_dev_head")"; rc=$?; check "merge refuses a head with no matching release" 1 "$rc"

# --- revert prints the commands and refuses a commit that is not on production ------------------------------------------
refs_before="$(git -C "$tmp/origin.git" for-each-ref --format='%(refname) %(objectname)')"
out="$(run revert "$sha")"; rc=$?; check "revert" 0 "$rc"
contains "revert names git revert -m 1" "git revert -m 1 $sha" "$out"
[ "$(git -C "$tmp/origin.git" for-each-ref --format='%(refname) %(objectname)')" = "$refs_before" ] ||
  { echo "  revert changed the remote"; fails=$((fails+1)); }
g commit -q --allow-empty -m "only on develop"
out="$(run revert "$(g rev-parse HEAD)")"; rc=$?; check "revert of a commit not on production" "$EXIT_USAGE" "$rc"
check "revert of a non-hex sha" "$EXIT_USAGE" "$(run revert 'x;y' >/dev/null; echo $?)"
check "revert without a sha" "$EXIT_USAGE" "$(run revert >/dev/null; echo $?)"

# --- create: plain git has no remote to make ---------------------------------------------------------------------------------
refs_before="$(git -C "$tmp/origin.git" for-each-ref --format='%(refname) %(objectname)')"
conf_before="$(cat "$repo/.git/config")"
for c in "demo me private" "demo acme public"; do
  # shellcheck disable=SC2086
  out="$(run create $c)"; rc=$?; check "create $c" 0 "$rc"
  same "create $c: prints the none line, and only that" "none (plain git: no remote)" "$out"
done
same "create leaves the git config as it was" "$conf_before" "$(cat "$repo/.git/config")"
same "create pushes nothing" "$refs_before" "$(git -C "$tmp/origin.git" for-each-ref --format='%(refname) %(objectname)')"

# --- refusals and a repo with no remote ---------------------------------------------------------------------------------
check "no command" "$EXIT_USAGE" "$(run >/dev/null; echo $?)"
check "unknown command" "$EXIT_USAGE" "$(run push >/dev/null; echo $?)"
printf '{"environments":{"dev":{"branch":"develop"}}}\n' >"$repo/agent-kit.json"
out="$(run open)"; rc=$?; check "a missing prod branch key" "$EXIT_USAGE" "$rc"
contains "names the missing key" "environments.prod.branch" "$out"
printf '{"environments":{"dev":{"branch":"develop"},"prod":{"branch":"main"}}}\n' >"$repo/agent-kit.json"
g remote remove origin
out="$(run create demo me private)"; rc=$?; check "create without a remote" 0 "$rc"
same "create without a remote: the none line" "none (plain git: no remote)" "$out"
same "create adds no remote" "" "$(g remote)"
local_head="$(g rev-parse develop)"
out="$(run open)"; rc=$?; check "open without a remote" 0 "$rc"
contains "open without a remote pins the local branch SHA" "git merge --no-ff $local_head" "$out"
lacks "open without a remote pushes nothing" "git push" "$out"
out="$(run merge --expected-head "$local_head")"; rc=$?; check "merge without a remote while develop has a new commit" 1 "$rc"
g switch -q main; g merge -q --no-ff -m "Release $RELEASE_NUMBER" develop; g switch -q develop
out="$(run merge --expected-head "$local_head")"; rc=$?; check "merge without a remote after the local merge" 0 "$rc"

[ "$fails" -eq 0 ] || exit 1
exit 0
